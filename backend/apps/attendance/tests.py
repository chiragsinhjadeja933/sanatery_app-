from datetime import date, time
from decimal import Decimal
from unittest.mock import patch

from django.core.exceptions import ValidationError as DjangoValidationError
from django.test import TransactionTestCase
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.attendance.models import Attendance
from apps.departments.models import Department
from apps.payroll.models import Payroll
from apps.shifts.models import Shift
from apps.staff.models import Staff


class AttendanceIntegrityAndPayrollLockTests(TransactionTestCase):
    def setUp(self):
        self.client = APIClient()
        self.manager = User.objects.create_user(
            username='att_manager',
            password='password123',
            role=User.Role.MANAGER,
        )
        self.employee = User.objects.create_user(
            username='att_user',
            password='password123',
            role=User.Role.USER,
        )
        self.dept = Department.objects.create(name='Kiln', description='Kiln line')
        self.shift = Shift.objects.create(
            name='Day Shift',
            start_time=time(8, 0),
            end_time=time(16, 0),
        )
        self.staff = Staff.objects.create(
            user=self.employee,
            employee_code='ATT001',
            full_name='Ramesh Worker',
            phone='9876543210',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Kiln Operator',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.other_staff = Staff.objects.create(
            employee_code='ATT002',
            full_name='Suresh Worker',
            phone='9876543211',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Helper',
            shift=self.shift,
            monthly_salary=Decimal('24000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.client.force_authenticate(user=self.manager)

    def test_duplicate_create_rejected_with_clean_validation_error(self):
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 10),
            status=Attendance.Status.PRESENT,
        )

        self.client.force_authenticate(user=self.manager)
        response = self.client.post(
            '/api/attendance/',
            {
                'staff': self.staff.id,
                'date': '2026-09-10',
                'status': 'PRESENT',
                'overtime_hours': '1.00',
            },
            format='json',
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(Attendance.objects.filter(staff=self.staff, date=date(2026, 9, 10)).count(), 1)
        body_text = str(response.data).lower()
        self.assertNotIn('unique constraint failed', body_text)
        self.assertNotIn('sqlite', body_text)

    def test_self_update_succeeds_without_false_duplicate(self):
        self.client.force_authenticate(user=self.manager)
        att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 10),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('1.00'),
        )

        patch_res = self.client.patch(
            f'/api/attendance/{att.id}/',
            {'status': 'HALF_DAY', 'overtime_hours': '2.50', 'remarks': 'Half shift'},
            format='json',
        )
        self.assertEqual(patch_res.status_code, status.HTTP_200_OK)

        put_res = self.client.put(
            f'/api/attendance/{att.id}/',
            {
                'staff': self.staff.id,
                'date': '2026-09-10',
                'status': 'PRESENT',
                'overtime_hours': '3.00',
                'remarks': 'Full update',
            },
            format='json',
        )
        self.assertEqual(put_res.status_code, status.HTTP_200_OK)
        att.refresh_from_db()
        self.assertEqual(att.status, Attendance.Status.PRESENT)
        self.assertEqual(att.overtime_hours, Decimal('3.00'))

    def test_collision_update_rejected_with_clean_validation_error(self):
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 10),
            status=Attendance.Status.PRESENT,
        )
        att_b = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 11),
            status=Attendance.Status.PRESENT,
        )

        response = self.client.patch(
            f'/api/attendance/{att_b.id}/',
            {'date': '2026-09-10'},
            format='json',
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        att_b.refresh_from_db()
        self.assertEqual(att_b.date, date(2026, 9, 11))
        body_text = str(response.data).lower()
        self.assertNotIn('unique constraint failed', body_text)

    def test_finalized_payroll_blocks_create_update_move_delete_and_bulk_mark(self):
        sep_att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 5),
            status=Attendance.Status.PRESENT,
        )
        aug_att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 8, 15),
            status=Attendance.Status.PRESENT,
        )
        Payroll.objects.create(
            staff=self.staff,
            month=9,
            year=2026,
            base_salary=Decimal('30000.00'),
            paid_days=Decimal('1.00'),
            gross_salary=Decimal('1000.00'),
            net_salary=Decimal('1000.00'),
            status=Payroll.Status.FINALIZED,
        )

        # 1. Create inside finalized period
        create_res = self.client.post(
            '/api/attendance/',
            {
                'staff': self.staff.id,
                'date': '2026-09-10',
                'status': 'PRESENT',
                'overtime_hours': '0.00',
            },
            format='json',
        )
        self.assertEqual(create_res.status_code, status.HTTP_400_BAD_REQUEST)

        # 2. Update existing record inside finalized period
        update_res = self.client.patch(
            f'/api/attendance/{sep_att.id}/',
            {'status': 'ABSENT'},
            format='json',
        )
        self.assertEqual(update_res.status_code, status.HTTP_400_BAD_REQUEST)

        # 3. Move unfinalized record INTO finalized period
        move_in_res = self.client.patch(
            f'/api/attendance/{aug_att.id}/',
            {'date': '2026-09-12'},
            format='json',
        )
        self.assertEqual(move_in_res.status_code, status.HTTP_400_BAD_REQUEST)

        # 4. Move finalized-period record OUT to unfinalized month
        move_out_res = self.client.patch(
            f'/api/attendance/{sep_att.id}/',
            {'date': '2026-08-20'},
            format='json',
        )
        self.assertEqual(move_out_res.status_code, status.HTTP_400_BAD_REQUEST)

        # 5. Delete record inside finalized period
        delete_res = self.client.delete(f'/api/attendance/{sep_att.id}/')
        self.assertEqual(delete_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertTrue(Attendance.objects.filter(id=sep_att.id).exists())

        # 6. Bulk mark inside finalized period
        bulk_res = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                'date': '2026-09-15',
                'attendances': [
                    {'staff_id': self.staff.id, 'status': 'PRESENT', 'overtime_hours': '0.00'},
                    {'staff_id': self.other_staff.id, 'status': 'PRESENT', 'overtime_hours': '0.00'},
                ],
            },
            format='json',
        )
        self.assertEqual(bulk_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertFalse(Attendance.objects.filter(staff=self.other_staff, date=date(2026, 9, 15)).exists())

    def test_bulk_mark_validates_overtime_and_unknown_staff_cleanly(self):
        bad_ot_res = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                'date': '2026-09-18',
                'attendances': [
                    {'staff_id': self.staff.id, 'status': 'PRESENT', 'overtime_hours': '15.00'},
                ],
            },
            format='json',
        )
        self.assertEqual(bad_ot_res.status_code, status.HTTP_400_BAD_REQUEST)

        bad_staff_res = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                'date': '2026-09-18',
                'attendances': [
                    {'staff_id': 999999, 'status': 'PRESENT', 'overtime_hours': '1.00'},
                ],
            },
            format='json',
        )
        self.assertEqual(bad_staff_res.status_code, status.HTTP_400_BAD_REQUEST)

    def test_service_layer_enforces_finalized_payroll_and_uniqueness(self):
        from apps.attendance.services import AttendanceService

        Payroll.objects.create(
            staff=self.staff,
            month=9,
            year=2026,
            base_salary=Decimal('30000.00'),
            paid_days=Decimal('0.00'),
            gross_salary=Decimal('0.00'),
            net_salary=Decimal('0.00'),
            status=Payroll.Status.FINALIZED,
        )

        with self.assertRaises(DjangoValidationError):
            AttendanceService.create_attendance(
                staff=self.staff,
                target_date=date(2026, 9, 10),
                status_val=Attendance.Status.PRESENT,
            )

        AttendanceService.create_attendance(
            staff=self.other_staff,
            target_date=date(2026, 9, 10),
            status_val=Attendance.Status.PRESENT,
        )
        with self.assertRaises(DjangoValidationError):
            AttendanceService.create_attendance(
                staff=self.other_staff,
                target_date=date(2026, 9, 10),
                status_val=Attendance.Status.ABSENT,
            )

    def test_concurrent_duplicate_create_race_returns_clean_validation_error(self):
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 12),
            status=Attendance.Status.PRESENT,
        )

        # Simulate two concurrent creates passing pre-check simultaneously before DB insert
        with patch('apps.attendance.serializers.Attendance.objects.filter') as mock_filter, \
                patch('apps.attendance.services.Attendance.objects.filter') as mock_svc_filter:
            mock_filter.return_value.exclude.return_value.exists.return_value = False
            mock_filter.return_value.exists.return_value = False
            mock_svc_filter.return_value.exists.return_value = False

            self.client.force_authenticate(user=self.manager)
        response = self.client.post(
                '/api/attendance/',
                {
                    'staff': self.staff.id,
                    'date': '2026-09-12',
                    'status': 'PRESENT',
                    'overtime_hours': '0.00',
                },
                format='json',
            )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(Attendance.objects.filter(staff=self.staff, date=date(2026, 9, 12)).count(), 1)
        body_text = str(response.data).lower()
        self.assertNotIn('unique constraint failed', body_text)
        self.assertNotIn('attendance.staff_id', body_text)

    def test_idempotent_single_create_replay_succeeds_while_distinct_duplicate_rejected(self):
        self.client.force_authenticate(user=self.manager)
        payload = {
            'operation_id': 'op-single-001',
            'payload_version': 1,
            'staff': self.staff.id,
            'date': '2026-09-20',
            'status': 'PRESENT',
            'overtime_hours': '2.00',
            'remarks': 'Offline shift',
        }

        first = self.client.post('/api/attendance/', payload, format='json')
        self.assertEqual(first.status_code, status.HTTP_201_CREATED)
        self.assertEqual(Attendance.objects.filter(staff=self.staff, date=date(2026, 9, 20)).count(), 1)

        # Replay of exact same operation_id + payload succeeds safely
        replay = self.client.post('/api/attendance/', payload, format='json')
        self.assertIn(replay.status_code, (status.HTTP_200_OK, status.HTTP_201_CREATED))
        self.assertEqual(Attendance.objects.filter(staff=self.staff, date=date(2026, 9, 20)).count(), 1)

        # Genuinely new submission (different operation_id) for same staff/date is rejected
        distinct_dup = self.client.post(
            '/api/attendance/',
            {**payload, 'operation_id': 'op-single-002'},
            format='json',
        )
        self.assertEqual(distinct_dup.status_code, status.HTTP_400_BAD_REQUEST)

        # Reusing same operation_id with a different payload is rejected as conflict
        mutated_replay = self.client.post(
            '/api/attendance/',
            {**payload, 'status': 'ABSENT'},
            format='json',
        )
        self.assertEqual(mutated_replay.status_code, status.HTTP_409_CONFLICT)

    def test_idempotent_bulk_mark_replay_succeeds_and_rejects_mismatched_payload(self):
        self.client.force_authenticate(user=self.manager)
        payload = {
            'operation_id': 'op-bulk-001',
            'payload_version': 1,
            'date': '2026-09-21',
            'attendances': [
                {'staff_id': self.staff.id, 'status': 'PRESENT', 'overtime_hours': '1.50', 'remarks': 'Line A'},
            ],
        }

        first = self.client.post('/api/attendance/bulk_mark/', payload, format='json')
        self.assertEqual(first.status_code, status.HTTP_200_OK)
        self.assertEqual(first.data['saved_count'], 1)

        # Update attendance in DB via another operation to prove replay does not overwrite newer state
        Attendance.objects.filter(staff=self.staff, date=date(2026, 9, 21)).update(status=Attendance.Status.HALF_DAY)

        replay = self.client.post('/api/attendance/bulk_mark/', payload, format='json')
        self.assertEqual(replay.status_code, status.HTTP_200_OK)
        self.assertTrue(replay.data.get('idempotent_replay', False))
        att = Attendance.objects.get(staff=self.staff, date=date(2026, 9, 21))
        self.assertEqual(att.status, Attendance.Status.HALF_DAY)

        conflict = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                **payload,
                'attendances': [
                    {'staff_id': self.staff.id, 'status': 'ABSENT', 'overtime_hours': '0.00', 'remarks': 'Changed'},
                ],
            },
            format='json',
        )
        self.assertEqual(conflict.status_code, status.HTTP_409_CONFLICT)

    def test_cors_preflight_allows_idempotency_key_header(self):
        response = self.client.options(
            '/api/attendance/bulk_mark/',
            HTTP_ORIGIN='http://localhost:3000',
            HTTP_ACCESS_CONTROL_REQUEST_METHOD='POST',
            HTTP_ACCESS_CONTROL_REQUEST_HEADERS='authorization,content-type,idempotency-key',
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        allow_headers = response.headers.get('Access-Control-Allow-Headers', '').lower()
        self.assertIn('idempotency-key', allow_headers)


class EditableOvertimePaymentTests(TransactionTestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='ot_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.manager = User.objects.create_user(
            username='ot_manager',
            password='password123',
            role=User.Role.MANAGER,
        )
        self.employee = User.objects.create_user(
            username='ot_user',
            password='password123',
            role=User.Role.USER,
        )
        self.dept = Department.objects.create(name='Packing', description='Packing')
        self.shift = Shift.objects.create(name='Day', start_time=time(8, 0), end_time=time(16, 0))
        self.staff = Staff.objects.create(
            user=self.employee,
            employee_code='OT001',
            full_name='Kiran Mehta',
            phone='9876500099',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Packer',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )

    def test_manager_can_set_different_payments_for_same_hours_and_edit_before_finalization(self):
        self.client.force_authenticate(user=self.manager)

        day1 = self.client.post(
            '/api/attendance/',
            {
                'staff': self.staff.id,
                'date': '2026-10-01',
                'status': 'PRESENT',
                'overtime_hours': '2.00',
                'overtime_payment_amount': '100.00',
            },
            format='json',
        )
        self.assertEqual(day1.status_code, status.HTTP_201_CREATED)
        self.assertEqual(Decimal(day1.data['overtime_hours']), Decimal('2.00'))
        self.assertEqual(Decimal(day1.data['overtime_payment_amount']), Decimal('100.00'))

        day2 = self.client.post(
            '/api/attendance/',
            {
                'staff': self.staff.id,
                'date': '2026-10-02',
                'status': 'PRESENT',
                'overtime_hours': '2.00',
                'overtime_payment_amount': '200.00',
            },
            format='json',
        )
        self.assertEqual(day2.status_code, status.HTTP_201_CREATED)
        self.assertEqual(Decimal(day2.data['overtime_payment_amount']), Decimal('200.00'))

        # Edit day1 from 100 to 200 before payroll finalization
        edit_res = self.client.patch(
            f"/api/attendance/{day1.data['id']}/",
            {'overtime_hours': '2.00', 'overtime_payment_amount': '200.00'},
            format='json',
        )
        self.assertEqual(edit_res.status_code, status.HTTP_200_OK)
        self.assertEqual(Decimal(edit_res.data['overtime_payment_amount']), Decimal('200.00'))

    def test_zero_accepted_and_negative_overtime_payment_rejected(self):
        self.client.force_authenticate(user=self.admin)

        zero_res = self.client.post(
            '/api/attendance/',
            {
                'staff': self.staff.id,
                'date': '2026-10-03',
                'status': 'PRESENT',
                'overtime_hours': '0.00',
                'overtime_payment_amount': '0.00',
            },
            format='json',
        )
        self.assertEqual(zero_res.status_code, status.HTTP_201_CREATED)

        neg_res = self.client.post(
            '/api/attendance/',
            {
                'staff': self.staff.id,
                'date': '2026-10-04',
                'status': 'PRESENT',
                'overtime_hours': '2.00',
                'overtime_payment_amount': '-50.00',
            },
            format='json',
        )
        self.assertEqual(neg_res.status_code, status.HTTP_400_BAD_REQUEST)

        neg_bulk = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                'date': '2026-10-05',
                'attendances': [
                    {
                        'staff_id': self.staff.id,
                        'status': 'PRESENT',
                        'overtime_hours': '1.00',
                        'overtime_payment_amount': '-1.00',
                    }
                ],
            },
            format='json',
        )
        self.assertEqual(neg_bulk.status_code, status.HTTP_400_BAD_REQUEST)

    def test_employee_can_view_own_overtime_payment_only_and_cannot_edit_attendance(self):
        att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 10, 6),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
            overtime_payment_amount=Decimal('150.00'),
        )

        self.client.force_authenticate(user=self.employee)

        # Employee can view their own attendance & overtime payment via /me/ and filtered list
        list_res = self.client.get('/api/attendance/me/?date=2026-10-06')
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        rows = list_res.data.get('results', list_res.data)
        self.assertEqual(len(rows), 1)
        self.assertEqual(Decimal(rows[0]['overtime_hours']), Decimal('2.00'))
        self.assertEqual(Decimal(rows[0]['overtime_payment_amount']), Decimal('150.00'))

        # Employee cannot access roster or mark/edit/bulk_mark attendance
        roster_res = self.client.get('/api/attendance/daily_roster/?date=2026-10-06')
        self.assertEqual(roster_res.status_code, status.HTTP_403_FORBIDDEN)

        for bad_payload in (
            {
                'staff': self.staff.id,
                'date': '2026-10-07',
                'status': 'PRESENT',
                'overtime_hours': '0.00',
                'overtime_payment_amount': '100.00',
            },
            {
                'staff': self.staff.id,
                'date': '2026-10-07',
                'status': 'PRESENT',
                'overtime_hours': '2.00',
            },
        ):
            res = self.client.post('/api/attendance/', bad_payload, format='json')
            self.assertEqual(res.status_code, status.HTTP_403_FORBIDDEN)

        patch_pay = self.client.patch(
            f'/api/attendance/{att.id}/',
            {'overtime_payment_amount': '500.00'},
            format='json',
        )
        self.assertEqual(patch_pay.status_code, status.HTTP_403_FORBIDDEN)

        patch_hrs = self.client.patch(
            f'/api/attendance/{att.id}/',
            {'overtime_hours': '4.00'},
            format='json',
        )
        self.assertEqual(patch_hrs.status_code, status.HTTP_403_FORBIDDEN)

        bulk_res = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                'date': '2026-10-06',
                'attendances': [
                    {'staff_id': self.staff.id, 'status': 'PRESENT', 'remarks': 'Employee self edit attempt'}
                ],
            },
            format='json',
        )
        self.assertEqual(bulk_res.status_code, status.HTTP_403_FORBIDDEN)
        att.refresh_from_db()
        self.assertEqual(att.overtime_hours, Decimal('2.00'))
        self.assertEqual(att.overtime_payment_amount, Decimal('150.00'))

    def test_finalized_payroll_blocks_editing_overtime_hours_and_payment(self):
        att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 10, 10),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
            overtime_payment_amount=Decimal('100.00'),
        )
        Payroll.objects.create(
            staff=self.staff,
            month=10,
            year=2026,
            base_salary=Decimal('30000.00'),
            paid_days=Decimal('1.00'),
            base_payable=Decimal('1000.00'),
            overtime_hours=Decimal('2.00'),
            overtime_amount=Decimal('100.00'),
            gross_salary=Decimal('1100.00'),
            net_salary=Decimal('1100.00'),
            status=Payroll.Status.FINALIZED,
        )

        self.client.force_authenticate(user=self.admin)
        res = self.client.patch(
            f'/api/attendance/{att.id}/',
            {'overtime_hours': '3.00', 'overtime_payment_amount': '250.00'},
            format='json',
        )
        self.assertEqual(res.status_code, status.HTTP_400_BAD_REQUEST)
        att.refresh_from_db()
        self.assertEqual(att.overtime_hours, Decimal('2.00'))
        self.assertEqual(att.overtime_payment_amount, Decimal('100.00'))

    def test_roster_edits_and_bulk_mark_auto_recalculate_draft_payroll(self):
        from apps.payroll.services import PayrollCalculator

        # Create initial attendance + draft payroll (1 day present = 30000/30 = 1000)
        att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 11, 1),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('0.00'),
            overtime_payment_amount=Decimal('0.00'),
        )
        PayrollCalculator.generate_monthly_payroll(month=11, year=2026)
        payroll = Payroll.objects.get(staff=self.staff, month=11, year=2026)
        self.assertEqual(payroll.paid_days, Decimal('1.00'))
        self.assertEqual(payroll.net_salary, Decimal('1000.00'))

        # Bulk mark adds day 2 with overtime payment -> draft payroll updates automatically
        self.client.force_authenticate(user=self.admin)
        res = self.client.post(
            '/api/attendance/bulk_mark/',
            {
                'date': '2026-11-02',
                'attendances': [
                    {
                        'staff_id': self.staff.id,
                        'status': 'PRESENT',
                        'overtime_hours': '4.00',
                        'overtime_payment_amount': '500.00',
                    }
                ],
            },
            format='json',
        )
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        payroll.refresh_from_db()
        self.assertEqual(payroll.paid_days, Decimal('2.00'))
        self.assertEqual(payroll.overtime_hours, Decimal('4.00'))
        self.assertEqual(payroll.overtime_amount, Decimal('500.00'))
        self.assertEqual(payroll.net_salary, Decimal('2500.00'))

        # Editing day 1 to HALF_DAY -> draft payroll updates automatically
        patch_res = self.client.patch(
            f'/api/attendance/{att.id}/',
            {'status': 'HALF_DAY'},
            format='json',
        )
        self.assertEqual(patch_res.status_code, status.HTTP_200_OK)
        payroll.refresh_from_db()
        self.assertEqual(payroll.paid_days, Decimal('1.50'))
        self.assertEqual(payroll.net_salary, Decimal('2000.00'))

        # Deleting day 1 -> draft payroll updates automatically
        del_res = self.client.delete(f'/api/attendance/{att.id}/')
        self.assertEqual(del_res.status_code, status.HTTP_204_NO_CONTENT)
        payroll.refresh_from_db()
        self.assertEqual(payroll.paid_days, Decimal('1.00'))
        self.assertEqual(payroll.net_salary, Decimal('1500.00'))
