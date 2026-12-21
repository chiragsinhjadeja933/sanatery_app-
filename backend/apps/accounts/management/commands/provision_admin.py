import getpass
from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

from apps.accounts.firebase_service import (
    FirebaseNotConfiguredError,
    FirebaseServiceError,
    create_firebase_user,
    get_firebase_user,
)
from apps.accounts.models import User
from apps.accounts.serializers import _generate_unique_username
from apps.accounts.validators import normalize_email, normalize_full_name, normalize_phone_e164, split_full_name


class Command(BaseCommand):
    help = (
        'Securely provisions or promotes an initial ADMIN account linked to Firebase Authentication. '
        'No public HTTP endpoint exists for admin creation.'
    )

    def add_arguments(self, parser):
        parser.add_argument('--email', required=True, help='Administrator email address.')
        parser.add_argument('--full-name', required=True, help='Administrator full name.')
        parser.add_argument('--phone', default='', help='Optional E.164 phone number (defaults to +91).')
        parser.add_argument('--firebase-uid', default='', help='Existing Firebase Auth UID to link.')
        parser.add_argument(
            '--create-firebase-user',
            action='store_true',
            help='Create the Firebase Auth user using an interactively entered password (requires Firebase Admin SDK).',
        )

    def handle(self, *args, **options):
        try:
            email = normalize_email(options['email'])
            full_name = normalize_full_name(options['full_name'])
            phone = normalize_phone_e164(options['phone'], default_country_code='+91') if options['phone'] else ''
        except ValidationError as exc:
            raise CommandError(str(exc.messages[0] if hasattr(exc, 'messages') else exc))

        firebase_uid = (options['firebase_uid'] or '').strip()

        if options['create_firebase_user']:
            if firebase_uid:
                raise CommandError('Do not combine --firebase-uid with --create-firebase-user.')
            password = getpass.getpass('Enter initial Firebase password for admin (min 8 chars): ')
            confirm = getpass.getpass('Confirm password: ')
            if password != confirm:
                raise CommandError('Passwords do not match.')
            if len(password) < 8:
                raise CommandError('Password must be at least 8 characters long.')
            try:
                fb_user = create_firebase_user(
                    email=email,
                    password=password,
                    display_name=full_name,
                    phone_number=phone or None,
                )
                firebase_uid = fb_user.uid
                self.stdout.write(self.style.SUCCESS(f'Created Firebase Auth user with UID: {firebase_uid}'))
            except (FirebaseNotConfiguredError, FirebaseServiceError) as exc:
                raise CommandError(f'Firebase user creation failed: {exc}')
        elif firebase_uid:
            try:
                fb_user = get_firebase_user(firebase_uid)
                if fb_user is None:
                    raise CommandError(f'No Firebase Auth user found for UID: {firebase_uid}')
            except FirebaseNotConfiguredError:
                self.stdout.write(
                    self.style.WARNING(
                        'Firebase Admin SDK is not configured; linking UID locally without remote verification.'
                    )
                )

        first_name, last_name = split_full_name(full_name)
        now = timezone.now()

        with transaction.atomic():
            user = User.objects.filter(email=email).first()
            if user is None and firebase_uid:
                user = User.objects.filter(firebase_uid=firebase_uid).first()

            if user is None:
                user = User(
                    username=_generate_unique_username(email),
                    email=email,
                    full_name=full_name,
                    first_name=first_name,
                    last_name=last_name,
                    phone=phone,
                    firebase_uid=firebase_uid or None,
                    role=User.Role.ADMIN,
                    is_staff=True,
                    is_superuser=True,
                    is_active=True,
                    account_status=User.AccountStatus.ACTIVE,
                    email_verified=True,
                    email_verified_at=now,
                    phone_verified=bool(phone),
                    phone_verified_at=now if phone else None,
                )
                user.set_unusable_password()
                user.save()
                self.stdout.write(self.style.SUCCESS(f'Provisioned new ADMIN user: {user.email} (id={user.pk})'))
            else:
                user.email = email
                user.full_name = full_name
                user.first_name = first_name
                user.last_name = last_name
                if phone:
                    user.phone = phone
                    user.phone_verified = True
                    user.phone_verified_at = now
                if firebase_uid:
                    user.firebase_uid = firebase_uid
                user.role = User.Role.ADMIN
                user.is_staff = True
                user.is_superuser = True
                user.is_active = True
                user.account_status = User.AccountStatus.ACTIVE
                user.email_verified = True
                user.email_verified_at = user.email_verified_at or now
                user.save()
                self.stdout.write(self.style.SUCCESS(f'Updated existing user to ADMIN: {user.email} (id={user.pk})'))
