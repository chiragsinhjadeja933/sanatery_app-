import getpass

from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

from apps.accounts.audit_service import record_audit_log
from apps.accounts.firebase_service import (
    FirebaseNotConfiguredError,
    FirebaseServiceError,
    create_firebase_user,
    get_firebase_user,
    get_firebase_user_by_email,
)
from apps.accounts.models import AuditLog, User
from apps.accounts.serializers import _generate_unique_username
from apps.accounts.validators import (
    normalize_email,
    normalize_full_name,
    normalize_phone_e164,
    split_full_name,
)


class Command(BaseCommand):
    help = (
        'Securely creates the initial ADMIN account in Firebase Authentication and PostgreSQL, '
        'links them via Firebase UID, verifies both records, prevents duplicate admins, and '
        'writes an immutable audit log. Passwords are NEVER hardcoded, accepted via CLI flags, or logged.'
    )

    def add_arguments(self, parser):
        parser.add_argument('--full-name', default='', help='Admin full name.')
        parser.add_argument('--email', default='', help='Admin email address.')
        parser.add_argument('--phone', default='', help='Admin phone number (E.164, defaults to +91).')
        parser.add_argument(
            '--firebase-uid',
            default='',
            help='Optional: link an existing Firebase Auth UID instead of creating a new Firebase user.',
        )
        parser.add_argument(
            '--allow-additional-admin',
            action='store_true',
            help='Explicitly permit creating an additional Admin when an Admin already exists.',
        )
        parser.add_argument(
            '--recover',
            action='store_true',
            help='Recover a partial failure by linking an existing Firebase user with the same email.',
        )

    def _prompt_if_empty(self, value: str, prompt_text: str) -> str:
        if value and value.strip():
            return value.strip()
        return input(prompt_text).strip()

    def _prompt_password(self) -> str:
        while True:
            password = getpass.getpass('Enter initial Admin password (min 8 chars, mixed case, digit, symbol): ')
            confirm = getpass.getpass('Confirm Admin password: ')
            if password != confirm:
                self.stderr.write(self.style.ERROR('Passwords do not match. Please try again.'))
                continue
            if len(password) < 8:
                self.stderr.write(self.style.ERROR('Password must be at least 8 characters long.'))
                continue
            has_upper = any(c.isupper() for c in password)
            has_lower = any(c.islower() for c in password)
            has_digit = any(c.isdigit() for c in password)
            has_symbol = any(not c.isalnum() for c in password)
            if not (has_upper and has_lower and has_digit and has_symbol):
                self.stderr.write(
                    self.style.ERROR('Password must include uppercase, lowercase, number, and symbol.')
                )
                continue
            return password

    def handle(self, *args, **options):
        full_name_raw = self._prompt_if_empty(options['full_name'], 'Admin full name: ')
        email_raw = self._prompt_if_empty(options['email'], 'Admin email address: ')
        phone_raw = self._prompt_if_empty(options['phone'], 'Admin phone number (+91...): ')

        try:
            full_name = normalize_full_name(full_name_raw)
            email = normalize_email(email_raw)
            phone = normalize_phone_e164(phone_raw, default_country_code='+91')
        except ValidationError as exc:
            raise CommandError(str(exc.messages[0] if hasattr(exc, 'messages') else exc))

        allow_additional = bool(options['allow_additional_admin'])
        recover = bool(options['recover'])
        provided_uid = (options['firebase_uid'] or '').strip()

        # Prevent accidental duplicate Admin creation
        existing_db_admin = User.objects.filter(email=email).first()
        if existing_db_admin is not None:
            if existing_db_admin.role == User.Role.ADMIN and existing_db_admin.firebase_uid and not recover:
                raise CommandError(
                    f'An Admin account with email {email} already exists and is linked to Firebase. '
                    'Aborting to prevent duplicate creation.'
                )
            if existing_db_admin.firebase_uid and provided_uid and existing_db_admin.firebase_uid != provided_uid:
                raise CommandError(
                    f'Database user {email} is already linked to a different Firebase UID.'
                )

        if (
            User.objects.filter(role=User.Role.ADMIN, firebase_uid__isnull=False)
            .exclude(email=email)
            .exists()
            and not allow_additional
        ):
            raise CommandError(
                'An Admin account linked to Firebase already exists. '
                'Pass --allow-additional-admin if you intentionally want to provision another Admin.'
            )

        # Resolve or create Firebase Authentication account
        firebase_uid = ''
        if provided_uid:
            try:
                fb_user = get_firebase_user(provided_uid)
                if fb_user is None:
                    raise CommandError(f'No Firebase Auth user found for UID: {provided_uid}')
                firebase_uid = fb_user.uid
            except FirebaseNotConfiguredError as exc:
                raise CommandError(str(exc))
            except FirebaseServiceError as exc:
                raise CommandError(str(exc))
        else:
            try:
                existing_fb = get_firebase_user_by_email(email)
            except FirebaseNotConfiguredError as exc:
                raise CommandError(str(exc))
            except FirebaseServiceError as exc:
                raise CommandError(str(exc))

            if existing_fb is not None:
                if not recover:
                    raise CommandError(
                        f'A Firebase Auth user with email {email} already exists (UID: {existing_fb.uid}). '
                        'To safely recover and link this existing Firebase account, re-run with --recover.'
                    )
                firebase_uid = existing_fb.uid
                self.stdout.write(
                    self.style.WARNING(f'Recovering existing Firebase Auth account UID: {firebase_uid}')
                )
            else:
                password = self._prompt_password()
                try:
                    fb_user = create_firebase_user(
                        email=email,
                        password=password,
                        display_name=full_name,
                        phone_number=phone,
                    )
                    firebase_uid = fb_user.uid
                    self.stdout.write(self.style.SUCCESS(f'Created Firebase Auth account (UID: {firebase_uid}).'))
                except (FirebaseNotConfiguredError, FirebaseServiceError) as exc:
                    raise CommandError(f'Firebase account creation failed: {exc}')
                except Exception as exc:
                    raise CommandError(f'Unable to create Firebase account: {type(exc).__name__}')

        # Persist Admin profile atomically in PostgreSQL/SQLite
        first_name, last_name = split_full_name(full_name)
        now = timezone.now()

        try:
            with transaction.atomic():
                if existing_db_admin is None:
                    db_dup_uid = User.objects.filter(firebase_uid=firebase_uid).first()
                    if db_dup_uid is not None:
                        raise CommandError(
                            f'Firebase UID {firebase_uid} is already linked to another user ({db_dup_uid.email}).'
                        )
                    db_dup_phone = User.objects.filter(phone=phone).exclude(email=email).first()
                    if db_dup_phone is not None:
                        raise CommandError(
                            f'Phone number {phone} is already associated with another account.'
                        )

                    admin_user = User(
                        username=_generate_unique_username(email),
                        email=email,
                        full_name=full_name,
                        first_name=first_name,
                        last_name=last_name,
                        phone=phone,
                        firebase_uid=firebase_uid,
                        role=User.Role.ADMIN,
                        is_staff=True,
                        is_superuser=True,
                        is_active=True,
                        account_status=User.AccountStatus.ACTIVE,
                        email_verified=True,
                        email_verified_at=now,
                        phone_verified=True,
                        phone_verified_at=now,
                    )
                    admin_user.set_unusable_password()
                    admin_user.save()
                    created = True
                else:
                    previous_role = existing_db_admin.role
                    previous_status = existing_db_admin.account_status
                    existing_db_admin.full_name = full_name
                    existing_db_admin.first_name = first_name
                    existing_db_admin.last_name = last_name
                    existing_db_admin.phone = phone
                    existing_db_admin.firebase_uid = firebase_uid
                    existing_db_admin.role = User.Role.ADMIN
                    existing_db_admin.is_staff = True
                    existing_db_admin.is_superuser = True
                    existing_db_admin.is_active = True
                    existing_db_admin.account_status = User.AccountStatus.ACTIVE
                    existing_db_admin.email_verified = True
                    existing_db_admin.email_verified_at = existing_db_admin.email_verified_at or now
                    existing_db_admin.phone_verified = True
                    existing_db_admin.phone_verified_at = existing_db_admin.phone_verified_at or now
                    existing_db_admin.save()
                    admin_user = existing_db_admin
                    created = False

                record_audit_log(
                    action=AuditLog.Action.ADMIN_CREATED,
                    actor=None,
                    target_user=admin_user,
                    previous_value={} if created else {'role': previous_role, 'account_status': previous_status},
                    new_value={
                        'role': admin_user.role,
                        'account_status': admin_user.account_status,
                        'firebase_uid': firebase_uid,
                    },
                    metadata={'source': 'management_command:create_admin', 'recovered': recover},
                )
        except CommandError:
            raise
        except Exception as exc:
            raise CommandError(
                f'Database creation failed after Firebase account UID={firebase_uid} existed ({type(exc).__name__}). '
                'Fix the database issue and re-run with --recover to link the existing Firebase account cleanly.'
            )

        # Final cross-check: confirm Firebase record and DB record are correctly linked
        verified_fb = get_firebase_user(firebase_uid)
        if verified_fb is None or admin_user.firebase_uid != verified_fb.uid:
            raise CommandError('Verification failed: Firebase account and database record are not properly linked.')

        self.stdout.write(
            self.style.SUCCESS(
                f'Admin provisioned and verified successfully: {admin_user.email} '
                f'(id={admin_user.pk}, role={admin_user.role}, firebase_uid={admin_user.firebase_uid})'
            )
        )
