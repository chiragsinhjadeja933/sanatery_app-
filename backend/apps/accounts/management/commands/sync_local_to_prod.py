import sqlite3
from decimal import Decimal
from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from apps.accounts.models import User
from apps.departments.models import Department
from apps.shifts.models import Shift
from apps.staff.models import Staff, StaffSalaryHistory


class Command(BaseCommand):
    help = (
        'Safely and idempotently copies users, departments, shifts, and staff records from '
        'a local SQLite file (default: backend/db.sqlite3) into the currently configured '
        'database (e.g. Render PostgreSQL) without overwriting existing records.'
    )

    def add_arguments(self, parser):
        parser.add_argument(
            '--sqlite-path',
            default=str(Path(settings.BASE_DIR) / 'db.sqlite3'),
            help='Path to the source SQLite database file.',
        )
        parser.add_argument(
            '--dry-run',
            action='store_true',
            help='Show what would be copied without modifying the target database.',
        )

    def handle(self, *args, **options):
        if settings.DATABASES['default']['ENGINE'] == 'django.db.backends.sqlite3':
            raise CommandError(
                'Target database is currently SQLite. Set USE_SQLITE=False and DATABASE_URL '
                'to your PostgreSQL URL before running sync_local_to_prod.'
            )

        sqlite_path = Path(options['sqlite_path'])
        if not sqlite_path.is_file():
            raise CommandError(f'Source SQLite file not found: {sqlite_path}')

        dry_run = bool(options['dry_run'])
        conn = sqlite3.connect(f'file:{sqlite_path}?mode=ro', uri=True)
        conn.row_factory = sqlite3.Row

        try:
            with transaction.atomic():
                user_map = self._sync_users(conn, dry_run=dry_run)
                dept_map = self._sync_departments(conn, dry_run=dry_run)
                shift_map = self._sync_shifts(conn, dry_run=dry_run)
                self._sync_staff(conn, user_map=user_map, dept_map=dept_map, shift_map=shift_map, dry_run=dry_run)
                if dry_run:
                    transaction.set_rollback(True)
                    self.stdout.write(self.style.WARNING('Dry run complete — no changes written.'))
        finally:
            conn.close()

    def _sync_users(self, conn: sqlite3.Connection, dry_run: bool) -> dict[int, User]:
        rows = conn.execute(
            """
            SELECT id, username, first_name, last_name, email, full_name, phone, role,
                   account_status, email_verified, email_verified_at, phone_verified,
                   phone_verified_at, firebase_uid, is_staff, is_superuser, is_active,
                   must_change_password
            FROM users
            ORDER BY id ASC
            """
        ).fetchall()

        user_map: dict[int, User] = {}
        created = 0
        skipped = 0

        for row in rows:
            email = (row['email'] or '').strip().lower()
            firebase_uid = (row['firebase_uid'] or '').strip() or None
            phone = (row['phone'] or '').strip() or None

            existing = None
            if firebase_uid:
                existing = User.objects.filter(firebase_uid=firebase_uid).first()
            if existing is None and email:
                existing = User.objects.filter(email=email).first()
            if existing is None and phone:
                existing = User.objects.filter(phone=phone).first()

            if existing is not None:
                user_map[row['id']] = existing
                skipped += 1
                self.stdout.write(f'  [SKIP user] {email} (already exists as id={existing.pk}, role={existing.role})')
                continue

            username = (row['username'] or '').strip()
            if not username or User.objects.filter(username=username).exists():
                base = (email.split('@')[0] or 'user').replace(' ', '_')
                candidate = base
                idx = 1
                while User.objects.filter(username=candidate).exists():
                    idx += 1
                    candidate = f'{base}_{idx}'
                username = candidate

            new_user = User(
                username=username,
                first_name=row['first_name'] or '',
                last_name=row['last_name'] or '',
                email=email,
                full_name=row['full_name'] or '',
                phone=phone,
                role=row['role'] or User.Role.USER,
                account_status=row['account_status'] or User.AccountStatus.ACTIVE,
                email_verified=bool(row['email_verified']),
                email_verified_at=row['email_verified_at'],
                phone_verified=bool(row['phone_verified']),
                phone_verified_at=row['phone_verified_at'],
                firebase_uid=firebase_uid,
                is_staff=bool(row['is_staff']),
                is_superuser=bool(row['is_superuser']),
                is_active=bool(row['is_active']),
                must_change_password=bool(row['must_change_password']),
            )
            new_user.set_unusable_password()
            new_user.save()
            user_map[row['id']] = new_user
            created += 1
            prefix = '[DRY-RUN ADD user]' if dry_run else '[ADD user]'
            self.stdout.write(self.style.SUCCESS(f'  {prefix} {email} (role={new_user.role}, status={new_user.account_status})'))

        self.stdout.write(f'Users: created={created}, skipped={skipped}')
        return user_map

    def _sync_departments(self, conn: sqlite3.Connection, dry_run: bool) -> dict[int, Department]:
        rows = conn.execute('SELECT id, name, description, is_active FROM departments ORDER BY id ASC').fetchall()
        dept_map: dict[int, Department] = {}
        created = 0
        skipped = 0

        for row in rows:
            name = (row['name'] or '').strip()
            existing = Department.objects.filter(name__iexact=name).first()
            if existing is not None:
                dept_map[row['id']] = existing
                skipped += 1
                continue
            dept = Department.objects.create(
                name=name,
                description=row['description'] or '',
                is_active=bool(row['is_active']),
            )
            dept_map[row['id']] = dept
            created += 1
            prefix = '[DRY-RUN ADD dept]' if dry_run else '[ADD dept]'
            self.stdout.write(self.style.SUCCESS(f'  {prefix} {name}'))

        self.stdout.write(f'Departments: created={created}, skipped={skipped}')
        return dept_map

    def _sync_shifts(self, conn: sqlite3.Connection, dry_run: bool) -> dict[int, Shift]:
        rows = conn.execute('SELECT id, name, start_time, end_time, is_active FROM shifts ORDER BY id ASC').fetchall()
        shift_map: dict[int, Shift] = {}
        created = 0
        skipped = 0

        for row in rows:
            name = (row['name'] or '').strip()
            existing = Shift.objects.filter(name__iexact=name).first()
            if existing is not None:
                shift_map[row['id']] = existing
                skipped += 1
                continue
            shift = Shift.objects.create(
                name=name,
                start_time=row['start_time'],
                end_time=row['end_time'],
                is_active=bool(row['is_active']),
            )
            shift_map[row['id']] = shift
            created += 1
            prefix = '[DRY-RUN ADD shift]' if dry_run else '[ADD shift]'
            self.stdout.write(self.style.SUCCESS(f'  {prefix} {name}'))

        self.stdout.write(f'Shifts: created={created}, skipped={skipped}')
        return shift_map

    def _sync_staff(
        self,
        conn: sqlite3.Connection,
        user_map: dict[int, User],
        dept_map: dict[int, Department],
        shift_map: dict[int, Shift],
        dry_run: bool,
    ) -> None:
        rows = conn.execute(
            """
            SELECT id, employee_code, full_name, phone, joining_date, designation,
                   salary_type, monthly_salary, status, department_id, shift_id, user_id
            FROM staff
            ORDER BY id ASC
            """
        ).fetchall()
        created = 0
        skipped = 0

        for row in rows:
            code = (row['employee_code'] or '').strip()
            if Staff.objects.filter(employee_code__iexact=code).exists():
                skipped += 1
                continue

            dept = dept_map.get(row['department_id'])
            if dept is None:
                self.stdout.write(self.style.WARNING(f'  [SKIP staff] {code} (department missing)'))
                skipped += 1
                continue

            linked_user = user_map.get(row['user_id']) if row['user_id'] else None
            if linked_user is not None and Staff.objects.filter(user=linked_user).exists():
                linked_user = None

            staff = Staff.objects.create(
                employee_code=code,
                full_name=row['full_name'] or '',
                phone=row['phone'] or '',
                joining_date=row['joining_date'],
                department=dept,
                designation=row['designation'] or '',
                shift=shift_map.get(row['shift_id']) if row['shift_id'] else None,
                salary_type=row['salary_type'] or 'MONTHLY',
                monthly_salary=Decimal(str(row['monthly_salary'] or '0.00')),
                status=row['status'] or Staff.Status.ACTIVE,
                user=linked_user,
            )
            StaffSalaryHistory.objects.get_or_create(
                staff=staff,
                effective_from=staff.joining_date,
                defaults={'monthly_salary': staff.monthly_salary},
            )
            created += 1
            prefix = '[DRY-RUN ADD staff]' if dry_run else '[ADD staff]'
            self.stdout.write(self.style.SUCCESS(f'  {prefix} {code} - {staff.full_name}'))

        self.stdout.write(f'Staff: created={created}, skipped={skipped}')
