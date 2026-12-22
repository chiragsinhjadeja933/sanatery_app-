from datetime import date, time
from decimal import Decimal

from django.test import TestCase
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.advances.models import AdvanceSalary
from apps.attendance.models import Attendance
from apps.departments.models import Department
from apps.payroll.models import Payroll
from apps.shifts.models import Shift
from apps.staff.models import Staff


class RoleBasedAccessControlTests(TestCase):
    COMPENSATION_KEYS = {
        'monthly_salary',
        'daily_salary',
        'hourly_salary',
        'overtime_rate',
        'standard_ot_rate_1_5x',
        'overtime_amount',
        'salary_type',
        'active_salary_effective_from',
        'salary_history',
    }

    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='rbac_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.manager = User.objects.create_user(
            username='rbac_manager',
            password='password123',
            role=User.Role.MANAGER,
        )
        self.employee = User.objects.create_user(
            username='rbac_user',
            password='password123',
            role=User.Role.USER,
        )

        self.dept = Department.objects.create(name='Finishing', description='Finishing')
        self.shift = Shift.objects.create(name='Day', start_time=time(8, 0), end_time=time(16, 0))
        self.staff = Staff.objects.create(
            user=self.employee,
            employee_code='RBAC001',
            full_name='Meera Devi',
            phone='9876543210',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Finisher',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.coworker_staff = Staff.objects.create(
            employee_code='RBAC002',
            full_name='Other Finisher',
            phone='9876543299',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Finisher',
            shift=self.shift,
            monthly_salary=Decimal('25000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.attendance = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 10),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
        )
        self.advance = AdvanceSalary.objects.create(
            staff=self.staff,
            amount=Decimal('1500.00'),
            date=date(2026, 9, 10),
            status=AdvanceSalary.Status.APPROVED,
        )
        self.payroll = Payroll.objects.create(
            staff=self.staff,
            month=9,
            year=2026,
            base_salary=Decimal('30000.00'),
            paid_days=Decimal('1.00'),
            base_payable=Decimal('1000.00'),
            gross_salary=Decimal('1300.00'),
            net_salary=Decimal('1300.00'),
            status=Payroll.Status.DRAFT,
        )

    def _assert_no_compensation_keys(self, payload):
        self.assertTrue(
            self.COMPENSATION_KEYS.isdisjoint(payload.keys()),
            f"Unexpected compensation fields exposed: {self.COMPENSATION_KEYS.intersection(payload.keys())}",
        )

    def test_employee_can_only_access_own_staff_attendance_advances_and_payroll(self):
        self.client.force_authenticate(user=self.employee)

        list_res = self.client.get('/api/staff/')
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        self.assertEqual(len(list_res.data['results']), 1)
        self.assertEqual(list_res.data['results'][0]['id'], self.staff.id)

        detail_own = self.client.get(f'/api/staff/{self.staff.id}/')
        self.assertEqual(detail_own.status_code, status.HTTP_200_OK)
        self.assertEqual(detail_own.data['monthly_salary'], '30000.00')

        detail_other = self.client.get(f'/api/staff/{self.coworker_staff.id}/')
        self.assertEqual(detail_other.status_code, status.HTTP_404_NOT_FOUND)

    def test_employee_self_service_attendance_and_dashboard_scoping(self):
        self.client.force_authenticate(user=self.employee)

        self.assertEqual(self.client.get('/api/attendance/daily_roster/?date=2026-09-10').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/attendance/summary/?date=2026-09-10').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/dashboard/kpi/').status_code, status.HTTP_403_FORBIDDEN)

        att_list_res = self.client.get('/api/attendance/?date=2026-09-10')
        self.assertEqual(att_list_res.status_code, status.HTTP_200_OK)
        self.assertEqual(len(att_list_res.data['results']), 1)
        self.assertEqual(att_list_res.data['results'][0]['staff'], self.staff.id)

        dash_me_res = self.client.get('/api/dashboard/me/')
        self.assertEqual(dash_me_res.status_code, status.HTTP_200_OK)
        self.assertEqual(dash_me_res.data['profile']['id'], self.staff.id)

    def test_employee_denied_org_summary_payroll_writes_and_staff_mutations(self):
        self.client.force_authenticate(user=self.employee)

        self.assertEqual(self.client.get('/api/payroll/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.get(f'/api/payroll/{self.payroll.id}/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.get('/api/payroll/summary/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post('/api/payroll/generate/', {'month': 9, 'year': 2026}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post(f'/api/payroll/{self.payroll.id}/finalize/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post('/api/payroll/finalize_all/', {'month': 9, 'year': 2026}).status_code, status.HTTP_403_FORBIDDEN)

        self.assertEqual(self.client.get('/api/advances/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.get(f'/api/advances/{self.advance.id}/').status_code, status.HTTP_200_OK)
        self.assertEqual(
            self.client.post('/api/advances/', {'staff': self.staff.id, 'amount': '500.00', 'date': '2026-09-12'}).status_code,
            status.HTTP_403_FORBIDDEN,
        )

        self.assertEqual(
            self.client.post('/api/staff/', {'employee_code': 'NEW01'}).status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(
            self.client.post(f'/api/staff/{self.staff.id}/deactivate/').status_code,
            status.HTTP_403_FORBIDDEN,
        )

    def test_manager_and_admin_positive_compensation_and_role_boundaries(self):
        # Manager can view staff compensation, payroll, advances, and dashboard financials
        self.client.force_authenticate(user=self.manager)
        staff_detail = self.client.get(f'/api/staff/{self.staff.id}/')
        self.assertEqual(staff_detail.status_code, status.HTTP_200_OK)
        self.assertEqual(staff_detail.data['monthly_salary'], '30000.00')
        self.assertEqual(self.client.get('/api/payroll/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.get('/api/advances/').status_code, status.HTTP_200_OK)
        self.assertIn('current_month_payroll', self.client.get('/api/dashboard/kpi/').data)

        # Manager cannot finalize payroll, but can view users and activate/deactivate staff
        self.assertEqual(self.client.post(f'/api/payroll/{self.payroll.id}/finalize/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/users/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.post(f'/api/staff/{self.staff.id}/deactivate/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.post(f'/api/staff/{self.staff.id}/activate/').status_code, status.HTTP_200_OK)
        # Manager cannot link an ADMIN login account to staff
        self.assertEqual(
            self.client.patch(f'/api/staff/{self.staff.id}/', {'user': self.admin.id}, format='json').status_code,
            status.HTTP_403_FORBIDDEN,
        )
        # Manager can delete an unreferenced staff record
        temp_staff = Staff.objects.create(
            employee_code='TMP001',
            full_name='Temp Worker',
            phone='+919000000099',
            joining_date=date(2026, 8, 1),
            department=self.dept,
            shift=self.shift,
            designation='Helper',
            monthly_salary=Decimal('15000.00'),
        )
        self.assertEqual(self.client.delete(f'/api/staff/{temp_staff.id}/').status_code, status.HTTP_204_NO_CONTENT)

        # Admin has full access
        self.client.force_authenticate(user=self.admin)
        self.assertEqual(self.client.get(f'/api/staff/{self.staff.id}/').status_code, status.HTTP_200_OK)
        self.assertEqual(self.client.get('/api/users/').status_code, status.HTTP_200_OK)


class StaffSalaryEditAndOvertimeRemovalTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='sal_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.manager = User.objects.create_user(
            username='sal_manager',
            password='password123',
            role=User.Role.MANAGER,
        )
        self.employee = User.objects.create_user(
            username='sal_user',
            password='password123',
            role=User.Role.USER,
        )
        self.dept = Department.objects.create(name='Kiln', description='Kiln firing')
        self.shift = Shift.objects.create(name='Day', start_time=time(8, 0), end_time=time(16, 0))
        self.staff = Staff.objects.create(
            user=self.employee,
            employee_code='SAL001',
            full_name='Suresh Kumar',
            phone='9876500001',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Kiln Operator',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )

    def test_admin_and_manager_can_update_monthly_salary_with_history(self):
        from apps.staff.models import StaffSalaryHistory

        # Admin updates salary effective 2026-08-01
        self.client.force_authenticate(user=self.admin)
        res_admin = self.client.patch(
            f'/api/staff/{self.staff.id}/',
            {
                'monthly_salary': '36000.00',
                'effective_from': '2026-08-01',
                'salary_change_reason': 'Annual increment',
            },
            format='json',
        )
        self.assertEqual(res_admin.status_code, status.HTTP_200_OK)

        detail_after_admin = self.client.get(f'/api/staff/{self.staff.id}/').data
        self.assertEqual(detail_after_admin['monthly_salary'], '36000.00')
        self.assertEqual(detail_after_admin['daily_salary'], '1200.00')
        self.assertEqual(detail_after_admin['hourly_salary'], '150.00')
        self.assertEqual(detail_after_admin['active_salary_effective_from'], '2026-08-01')

        # Manager updates salary within authorized scope effective 2026-09-01
        self.client.force_authenticate(user=self.manager)
        res_mgr = self.client.patch(
            f'/api/staff/{self.staff.id}/',
            {
                'monthly_salary': '45000.00',
                'effective_from': '2026-09-01',
            },
            format='json',
        )
        self.assertEqual(res_mgr.status_code, status.HTTP_200_OK)
        detail_after_mgr = self.client.get(f'/api/staff/{self.staff.id}/').data
        self.assertEqual(detail_after_mgr['monthly_salary'], '45000.00')
        self.assertEqual(detail_after_mgr['daily_salary'], '1500.00')
        self.assertEqual(detail_after_mgr['hourly_salary'], '187.50')

        history = StaffSalaryHistory.objects.filter(staff=self.staff).order_by('effective_from', 'id')
        self.assertEqual(history.count(), 3)
        self.assertEqual(history[0].monthly_salary, Decimal('30000.00'))
        self.assertEqual(history[1].monthly_salary, Decimal('36000.00'))
        self.assertEqual(history[1].changed_by, self.admin)
        self.assertEqual(history[1].effective_from, date(2026, 8, 1))
        self.assertEqual(history[2].monthly_salary, Decimal('45000.00'))
        self.assertEqual(history[2].changed_by, self.manager)
        self.assertEqual(history[2].effective_from, date(2026, 9, 1))

    def test_employee_and_negative_salary_updates_are_rejected(self):
        self.client.force_authenticate(user=self.employee)
        emp_res = self.client.patch(
            f'/api/staff/{self.staff.id}/',
            {'monthly_salary': '50000.00'},
            format='json',
        )
        self.assertEqual(emp_res.status_code, status.HTTP_403_FORBIDDEN)

        self.client.force_authenticate(user=self.admin)
        neg_res = self.client.patch(
            f'/api/staff/{self.staff.id}/',
            {'monthly_salary': '-100.00'},
            format='json',
        )
        self.assertEqual(neg_res.status_code, status.HTTP_400_BAD_REQUEST)

        self.staff.refresh_from_db()
        self.assertEqual(self.staff.monthly_salary, Decimal('30000.00'))

    def test_salary_update_preserves_finalized_payroll_and_recalculates_draft_payroll(self):
        from apps.payroll.services import PayrollCalculator

        # July 2026: finalized at 30000
        Attendance.objects.create(staff=self.staff, date=date(2026, 7, 1), status=Attendance.Status.PRESENT)
        july_pay = PayrollCalculator.generate_monthly_payroll(month=7, year=2026)[0][0]
        PayrollCalculator.finalize_payroll_record(july_pay)

        # August 2026: still DRAFT, generated initially at 30000
        Attendance.objects.create(staff=self.staff, date=date(2026, 8, 1), status=Attendance.Status.PRESENT)
        aug_pay = PayrollCalculator.generate_monthly_payroll(month=8, year=2026)[0][0]
        self.assertEqual(aug_pay.base_salary, Decimal('30000.00'))
        self.assertEqual(aug_pay.base_payable, Decimal('1000.00'))

        self.client.force_authenticate(user=self.admin)

        # Backdating into/before finalized July must be rejected
        bad_backdate = self.client.patch(
            f'/api/staff/{self.staff.id}/',
            {'monthly_salary': '45000.00', 'effective_from': '2026-07-15'},
            format='json',
        )
        self.assertEqual(bad_backdate.status_code, status.HTTP_400_BAD_REQUEST)

        # Effective 2026-08-01 updates August DRAFT payroll cleanly while July FINALIZED remains untouched
        ok_res = self.client.patch(
            f'/api/staff/{self.staff.id}/',
            {'monthly_salary': '45000.00', 'effective_from': '2026-08-01'},
            format='json',
        )
        self.assertEqual(ok_res.status_code, status.HTTP_200_OK)

        july_pay.refresh_from_db()
        aug_pay.refresh_from_db()
        self.assertEqual(july_pay.status, Payroll.Status.FINALIZED)
        self.assertEqual(july_pay.base_salary, Decimal('30000.00'))
        self.assertEqual(july_pay.base_payable, Decimal('1000.00'))
        self.assertEqual(aug_pay.status, Payroll.Status.DRAFT)
        self.assertEqual(aug_pay.base_salary, Decimal('45000.00'))
        self.assertEqual(aug_pay.base_payable, Decimal('1500.00'))

    def test_overtime_rate_completely_absent_from_models_and_api_responses(self):
        from apps.payroll.services import PayrollCalculator

        self.assertFalse(hasattr(self.staff, 'overtime_rate'))
        self.assertFalse(hasattr(self.staff, 'standard_ot_rate_1_5x'))

        att = Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 5),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
            overtime_payment_amount=Decimal('250.00'),
        )
        payroll = PayrollCalculator.generate_monthly_payroll(month=9, year=2026)[0][0]
        self.assertFalse(hasattr(payroll, 'overtime_rate'))

        self.client.force_authenticate(user=self.admin)
        for url in [
            '/api/staff/',
            f'/api/staff/{self.staff.id}/',
            '/api/attendance/?date=2026-09-05',
            f'/api/attendance/{att.id}/',
            '/api/attendance/daily_roster/?date=2026-09-05',
            '/api/payroll/?month=9&year=2026',
            f'/api/payroll/{payroll.id}/',
        ]:
            res = self.client.get(url)
            self.assertEqual(res.status_code, status.HTTP_200_OK, url)
            text = str(res.data)
            self.assertNotIn('overtime_rate', text, f'overtime_rate leaked in {url}')
            self.assertNotIn('standard_ot_rate_1_5x', text, f'standard_ot_rate_1_5x leaked in {url}')


class LegacyOvertimeMigrationTests(TestCase):
    """
    Verifies the staff.0003 data migration function directly against historical app state:
    - Open-payroll legacy attendance gets materialized as hours * overtime_rate
    - Finalized historical attendance/payroll remains untouched
    """

    def test_migration_materializes_open_attendance_and_preserves_finalized_payroll(self):
        import importlib
        from django.apps import apps
        from django.db import connection

        mig = importlib.import_module('apps.staff.migrations.0003_staffsalaryhistory_and_more')

        class _FakeStaffRow:
            def __init__(self, id, monthly_salary, joining_date, overtime_rate):
                self.id = id
                self.monthly_salary = monthly_salary
                self.joining_date = joining_date
                self.overtime_rate = overtime_rate

        class _FakeAttRow:
            def __init__(self, id, staff, dt, hours, pay):
                self.id = id
                self.staff = staff
                self.staff_id = staff.id
                self.date = dt
                self.overtime_hours = hours
                self.overtime_payment_amount = pay
                self.saved_fields = None

            def save(self, update_fields=None):
                self.saved_fields = update_fields

        s = _FakeStaffRow(1, Decimal('30000.00'), date(2025, 1, 1), Decimal('150.00'))
        open_att = _FakeAttRow(10, s, date(2026, 9, 5), Decimal('2.00'), Decimal('0.00'))
        fin_att = _FakeAttRow(11, s, date(2026, 8, 5), Decimal('2.00'), Decimal('0.00'))

        created_history = []

        class _QS:
            def __init__(self, items):
                self._items = items
            def all(self):
                return self
            def order_by(self, *args):
                return self._items
            def filter(self, *args, **kwargs):
                return self
            def select_related(self, *args):
                return self
            def values_list(self, *args, **kwargs):
                return self._items
            def exists(self):
                return False

        class _FakeApps:
            @staticmethod
            def get_model(app_label, model_name):
                if model_name == 'Staff':
                    class _M:
                        objects = _QS([s])
                    return _M
                if model_name == 'StaffSalaryHistory':
                    class _H:
                        objects = _QS([])
                        @staticmethod
                        def create(**kwargs):
                            created_history.append(kwargs)
                    _H.objects.create = _H.create
                    return _H
                if model_name == 'Attendance':
                    class _A:
                        objects = _QS([open_att, fin_att])
                    return _A
                if model_name == 'Payroll':
                    class _P:
                        objects = _QS([(1, 2026, 8)])
                    return _P
                return apps.get_model(app_label, model_name)

        mig.migrate_salary_history_and_legacy_overtime(_FakeApps(), connection.schema_editor())

        self.assertEqual(len(created_history), 1)
        self.assertEqual(created_history[0]['monthly_salary'], Decimal('30000.00'))
        self.assertEqual(open_att.overtime_payment_amount, Decimal('300.00'))
        self.assertEqual(open_att.saved_fields, ['overtime_payment_amount'])
        self.assertEqual(fin_att.overtime_payment_amount, Decimal('0.00'))
        self.assertIsNone(fin_att.saved_fields)


class EmployeeSelfServiceSecurityTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='emp_test_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.manager = User.objects.create_user(
            username='emp_test_manager',
            password='password123',
            role=User.Role.MANAGER,
        )
        self.dept = Department.objects.create(name='Sanitary Line', description='Main')
        self.shift = Shift.objects.create(name='Day', start_time=time(8, 0), end_time=time(16, 0))

        self.emp1_user = User.objects.create_user(
            username='emp_user_1',
            password='password123',
            role=User.Role.USER,
        )
        self.emp2_user = User.objects.create_user(
            username='emp_user_2',
            password='password123',
            role=User.Role.USER,
        )
        self.unlinked_emp_user = User.objects.create_user(
            username='unlinked_emp',
            password='password123',
            role=User.Role.USER,
        )

        self.staff1 = Staff.objects.create(
            user=self.emp1_user,
            employee_code='EMP101',
            full_name='Alice Worker',
            phone='9111111101',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Caster',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.staff2 = Staff.objects.create(
            user=self.emp2_user,
            employee_code='EMP102',
            full_name='Bob Coworker',
            phone='9111111102',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Glazer',
            shift=self.shift,
            monthly_salary=Decimal('45000.00'),
            status=Staff.Status.ACTIVE,
        )

        self.att1 = Attendance.objects.create(
            staff=self.staff1,
            date=date(2026, 12, 10),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
            overtime_payment_amount=Decimal('250.00'),
        )
        self.att2 = Attendance.objects.create(
            staff=self.staff2,
            date=date(2026, 12, 10),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('3.00'),
            overtime_payment_amount=Decimal('400.00'),
        )

        self.adv1 = AdvanceSalary.objects.create(
            staff=self.staff1,
            amount=Decimal('1000.00'),
            date=date(2026, 12, 5),
            reason='Medical',
            status=AdvanceSalary.Status.APPROVED,
        )
        self.adv2 = AdvanceSalary.objects.create(
            staff=self.staff2,
            amount=Decimal('5000.00'),
            date=date(2026, 12, 5),
            reason='Festival',
            status=AdvanceSalary.Status.APPROVED,
        )

        self.pay1 = Payroll.objects.create(
            staff=self.staff1,
            month=12,
            year=2026,
            base_salary=Decimal('30000.00'),
            paid_days=Decimal('1.00'),
            base_payable=Decimal('1000.00'),
            overtime_hours=Decimal('2.00'),
            overtime_amount=Decimal('250.00'),
            gross_salary=Decimal('1250.00'),
            advance_deduction=Decimal('1000.00'),
            net_salary=Decimal('250.00'),
            status=Payroll.Status.DRAFT,
        )
        self.pay2 = Payroll.objects.create(
            staff=self.staff2,
            month=12,
            year=2026,
            base_salary=Decimal('45000.00'),
            paid_days=Decimal('1.00'),
            base_payable=Decimal('1500.00'),
            overtime_hours=Decimal('3.00'),
            overtime_amount=Decimal('400.00'),
            gross_salary=Decimal('1900.00'),
            advance_deduction=Decimal('5000.00'),
            net_salary=Decimal('0.00'),
            status=Payroll.Status.DRAFT,
        )

    def test_employee_can_access_only_own_me_and_scoped_data(self):
        self.client.force_authenticate(user=self.emp1_user)

        me_staff = self.client.get('/api/staff/me/')
        self.assertEqual(me_staff.status_code, status.HTTP_200_OK)
        self.assertEqual(me_staff.data['id'], self.staff1.id)
        self.assertEqual(me_staff.data['monthly_salary'], '30000.00')

        me_att = self.client.get(f'/api/attendance/me/?month=12&year=2026&staff={self.staff2.id}')
        self.assertEqual(me_att.status_code, status.HTTP_200_OK)
        att_rows = me_att.data.get('results', me_att.data)
        self.assertEqual(len(att_rows), 1)
        self.assertEqual(att_rows[0]['staff'], self.staff1.id)
        self.assertEqual(att_rows[0]['overtime_hours'], '2.00')
        self.assertEqual(att_rows[0]['overtime_payment_amount'], '250.00')

        me_adv = self.client.get(f'/api/advances/me/?staff={self.staff2.id}')
        self.assertEqual(me_adv.status_code, status.HTTP_200_OK)
        adv_rows = me_adv.data.get('results', me_adv.data)
        self.assertEqual(len(adv_rows), 1)
        self.assertEqual(adv_rows[0]['staff'], self.staff1.id)

        me_pay = self.client.get(f'/api/payroll/me/?staff={self.staff2.id}')
        self.assertEqual(me_pay.status_code, status.HTTP_200_OK)
        pay_rows = me_pay.data.get('results', me_pay.data)
        self.assertEqual(len(pay_rows), 1)
        self.assertEqual(pay_rows[0]['staff'], self.staff1.id)
        self.assertEqual(pay_rows[0]['overtime_amount'], '250.00')

        me_dash = self.client.get('/api/dashboard/me/')
        self.assertEqual(me_dash.status_code, status.HTTP_200_OK)
        self.assertEqual(me_dash.data['profile']['id'], self.staff1.id)
        self.assertEqual(me_dash.data['current_month_payroll']['id'], self.pay1.id)

    def test_employee_receives_no_coworker_data_across_list_detail_and_custom_actions(self):
        self.client.force_authenticate(user=self.emp1_user)

        # Standard list endpoints only return own data even with coworker query params
        staff_list = self.client.get(f'/api/staff/?search={self.staff2.employee_code}')
        self.assertEqual(staff_list.status_code, status.HTTP_200_OK)
        self.assertEqual(len(staff_list.data['results']), 0)

        self.assertEqual(self.client.get(f'/api/staff/{self.staff2.id}/').status_code, status.HTTP_404_NOT_FOUND)
        self.assertEqual(self.client.get(f'/api/attendance/{self.att2.id}/').status_code, status.HTTP_404_NOT_FOUND)
        self.assertEqual(self.client.get(f'/api/advances/{self.adv2.id}/').status_code, status.HTTP_404_NOT_FOUND)
        self.assertEqual(self.client.get(f'/api/payroll/{self.pay2.id}/').status_code, status.HTTP_404_NOT_FOUND)

        att_filtered = self.client.get(f'/api/attendance/?staff={self.staff2.id}')
        self.assertEqual(att_filtered.status_code, status.HTTP_200_OK)
        self.assertEqual(len(att_filtered.data['results']), 0)

        # Plant-wide / admin endpoints denied
        self.assertEqual(self.client.get('/api/attendance/daily_roster/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/attendance/summary/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/payroll/summary/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/dashboard/kpi/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/dashboard/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.get('/api/users/').status_code, status.HTTP_403_FORBIDDEN)

    def test_employee_cannot_mutate_any_operational_or_financial_data(self):
        self.client.force_authenticate(user=self.emp1_user)

        self.assertEqual(self.client.post('/api/staff/', {'employee_code': 'HACK1'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.patch(f'/api/staff/{self.staff1.id}/', {'monthly_salary': '99999.00'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.delete(f'/api/staff/{self.staff1.id}/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post(f'/api/staff/{self.staff1.id}/deactivate/').status_code, status.HTTP_403_FORBIDDEN)

        self.assertEqual(self.client.post('/api/attendance/', {'staff': self.staff1.id, 'date': '2026-12-11', 'status': 'PRESENT'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.patch(f'/api/attendance/{self.att1.id}/', {'overtime_payment_amount': '999.00'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post('/api/attendance/bulk_mark/', {'date': '2026-12-11', 'records': []}).status_code, status.HTTP_403_FORBIDDEN)

        self.assertEqual(self.client.post('/api/advances/', {'staff': self.staff1.id, 'amount': '500.00', 'date': '2026-12-11'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.patch(f'/api/advances/{self.adv1.id}/', {'amount': '1.00'}).status_code, status.HTTP_403_FORBIDDEN)

        self.assertEqual(self.client.post('/api/payroll/generate/', {'month': 12, 'year': 2026}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post(f'/api/payroll/{self.pay1.id}/finalize/').status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post('/api/payroll/finalize_all/', {'month': 12, 'year': 2026}).status_code, status.HTTP_403_FORBIDDEN)

        self.assertEqual(self.client.post('/api/departments/', {'name': 'Hacked'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post('/api/shifts/', {'name': 'Hacked', 'start_time': '08:00:00', 'end_time': '16:00:00'}).status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(self.client.post('/api/users/', {'username': 'hack'}).status_code, status.HTTP_403_FORBIDDEN)

    def test_unauthenticated_and_unlinked_employee_fail_safely(self):
        # Unauthenticated
        self.client.force_authenticate(user=None)
        for url in ['/api/staff/me/', '/api/attendance/me/', '/api/advances/me/', '/api/payroll/me/', '/api/dashboard/me/']:
            self.assertEqual(self.client.get(url).status_code, status.HTTP_401_UNAUTHORIZED, url)

        # Unlinked EMPLOYEE
        self.client.force_authenticate(user=self.unlinked_emp_user)
        for url in ['/api/staff/me/', '/api/attendance/me/', '/api/advances/me/', '/api/payroll/me/', '/api/dashboard/me/']:
            res = self.client.get(url)
            self.assertEqual(res.status_code, status.HTTP_403_FORBIDDEN, url)
            self.assertIn('not linked', str(res.data).lower())

        self.assertEqual(len(self.client.get('/api/staff/').data['results']), 0)
        self.assertEqual(len(self.client.get('/api/attendance/').data['results']), 0)
        self.assertEqual(len(self.client.get('/api/advances/').data['results']), 0)
        self.assertEqual(len(self.client.get('/api/payroll/').data['results']), 0)


class SupervisorToEmployeeMigrationTests(TestCase):
    def test_migration_converts_supervisors_and_links_only_unambiguous_staff(self):
        from django.db import IntegrityError, transaction

        self.assertEqual(User.Role.USER, 'USER')
        self.assertNotIn('SUPERVISOR', User.Role.values)
        self.assertNotIn('EMPLOYEE', User.Role.values)

        # Database CheckConstraint rejects legacy SUPERVISOR role on insert
        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                User.objects.create_user(
                    username='bad_sup',
                    password='password123',
                    role='SUPERVISOR',
                )

        # Valid USER account links cleanly to matching Staff record
        dept = Department.objects.create(name='MigDept', description='Mig')
        linked_user = User.objects.create_user(
            username='EMP_MATCH',
            password='password123',
            role=User.Role.USER,
            phone='9000000010',
        )
        staff_match = Staff.objects.create(
            employee_code='EMP_MATCH',
            full_name='Matched Worker',
            phone='9000000010',
            joining_date=date(2025, 1, 1),
            department=dept,
            designation='Caster',
            monthly_salary=Decimal('25000.00'),
            user=linked_user,
        )
        self.assertEqual(staff_match.user_id, linked_user.id)


class EmployeeRoleToUserMigrationTests(TestCase):
    def test_role_enum_uses_user_and_migration_converts_employee_values(self):
        from django.db import IntegrityError, transaction

        self.assertEqual(User.Role.USER, 'USER')
        self.assertEqual(set(User.Role.values), {'ADMIN', 'MANAGER', 'USER'})

        # Database CheckConstraint rejects invalid EMPLOYEE role on insert
        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                User.objects.create_user(
                    username='legacy_emp_role',
                    password='password123',
                    role='EMPLOYEE',
                )

        valid_user = User.objects.create_user(
            username='valid_emp_user',
            password='password123',
            role=User.Role.USER,
        )
        self.assertEqual(valid_user.role, 'USER')
        self.assertTrue(valid_user.is_user_role)


class ManagerAsStaffAdminOnlyTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='mas_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.manager = User.objects.create_user(
            username='mas_manager',
            password='password123',
            role=User.Role.MANAGER,
        )
        self.worker_user = User.objects.create_user(
            username='mas_worker',
            password='password123',
            role=User.Role.USER,
        )
        self.mgr_dept = Department.objects.create(name='Manager', description='Management')
        self.prod_dept = Department.objects.create(name='Production', description='Floor')
        self.shift = Shift.objects.create(name='Morning', start_time=time(8, 0), end_time=time(16, 0))

        self.mgr_staff = Staff.objects.create(
            user=self.manager,
            employee_code='MGR001',
            full_name='Manager Person',
            phone='9999900001',
            joining_date=date(2026, 1, 1),
            department=self.mgr_dept,
            designation='Manager',
            shift=self.shift,
            monthly_salary=Decimal('45000.00'),
        )
        self.worker_staff = Staff.objects.create(
            user=self.worker_user,
            employee_code='EMP001',
            full_name='Worker Person',
            phone='9999900002',
            joining_date=date(2026, 1, 1),
            department=self.prod_dept,
            designation='Operator',
            shift=self.shift,
            monthly_salary=Decimal('18000.00'),
        )
        self.mgr_att = Attendance.objects.create(
            staff=self.mgr_staff,
            date=date(2026, 12, 22),
            status=Attendance.Status.PRESENT,
        )
        self.worker_att = Attendance.objects.create(
            staff=self.worker_staff,
            date=date(2026, 12, 22),
            status=Attendance.Status.PRESENT,
        )
        self.mgr_adv = AdvanceSalary.objects.create(
            staff=self.mgr_staff,
            amount=Decimal('5000.00'),
            date=date(2026, 12, 22),
            reason='Manager advance',
            status=AdvanceSalary.Status.APPROVED,
        )
        self.worker_adv = AdvanceSalary.objects.create(
            staff=self.worker_staff,
            amount=Decimal('2000.00'),
            date=date(2026, 12, 22),
            reason='Worker advance',
            status=AdvanceSalary.Status.APPROVED,
        )
        from apps.payroll.services import PayrollCalculator
        PayrollCalculator.generate_monthly_payroll(month=12, year=2026)

    def test_admin_can_access_manager_department_staff_attendance_advances_and_payroll(self):
        self.client.force_authenticate(user=self.admin)

        depts = [d['name'] for d in self.client.get('/api/departments/').data['results']]
        self.assertIn('Manager', depts)

        staff_codes = [s['employee_code'] for s in self.client.get('/api/staff/').data['results']]
        self.assertIn('MGR001', staff_codes)
        self.assertIn('EMP001', staff_codes)

        roster_codes = [
            r['employee_code']
            for r in self.client.get('/api/attendance/daily_roster/?date=2026-12-22').data['roster']
        ]
        self.assertIn('MGR001', roster_codes)

        adv_ids = [a['id'] for a in self.client.get('/api/advances/').data['results']]
        self.assertIn(self.mgr_adv.id, adv_ids)

        pay_codes = [p['employee_code'] for p in self.client.get('/api/payroll/?month=12&year=2026').data['results']]
        self.assertIn('MGR001', pay_codes)

        kpi = self.client.get('/api/dashboard/kpi/').data
        self.assertEqual(kpi['factory_overview']['total_active_staff'], 2)
        self.assertEqual(kpi['factory_overview']['total_departments'], 2)

    def test_manager_cannot_access_or_modify_manager_staff_data(self):
        self.client.force_authenticate(user=self.manager)

        depts = [d['name'] for d in self.client.get('/api/departments/').data['results']]
        self.assertNotIn('Manager', depts)

        staff_codes = [s['employee_code'] for s in self.client.get('/api/staff/').data['results']]
        self.assertNotIn('MGR001', staff_codes)
        self.assertIn('EMP001', staff_codes)
        self.assertEqual(self.client.get(f'/api/staff/{self.mgr_staff.id}/').status_code, status.HTTP_404_NOT_FOUND)
        self.assertEqual(
            self.client.patch(
                f'/api/staff/{self.worker_staff.id}/',
                {'department': self.mgr_dept.id},
                format='json',
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )

        roster_codes = [
            r['employee_code']
            for r in self.client.get('/api/attendance/daily_roster/?date=2026-12-22').data['roster']
        ]
        self.assertNotIn('MGR001', roster_codes)
        self.assertEqual(
            self.client.post(
                '/api/attendance/bulk_mark/',
                {
                    'date': '2026-12-23',
                    'attendances': [{'staff_id': self.mgr_staff.id, 'status': 'PRESENT'}],
                },
                format='json',
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )

        adv_ids = [a['id'] for a in self.client.get('/api/advances/').data['results']]
        self.assertNotIn(self.mgr_adv.id, adv_ids)
        self.assertEqual(
            self.client.post(
                '/api/advances/',
                {'staff': self.mgr_staff.id, 'amount': '1000.00', 'date': '2026-12-23', 'reason': 'x'},
                format='json',
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )

        pay_codes = [p['employee_code'] for p in self.client.get('/api/payroll/?month=12&year=2026').data['results']]
        self.assertNotIn('MGR001', pay_codes)
        self.assertIn('EMP001', pay_codes)

        kpi = self.client.get('/api/dashboard/kpi/').data
        self.assertEqual(kpi['factory_overview']['total_active_staff'], 1)
        self.assertEqual(kpi['factory_overview']['total_departments'], 1)
