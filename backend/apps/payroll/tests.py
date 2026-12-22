from datetime import date, time
from decimal import Decimal
from unittest.mock import patch

from django.test import TestCase, TransactionTestCase
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.advances.models import AdvanceSalary
from apps.attendance.models import Attendance
from apps.departments.models import Department
from apps.payroll.models import Payroll
from apps.payroll.services import PayrollCalculator
from apps.shifts.models import Shift
from apps.staff.models import Staff


class PayrollCalculationFormulaTests(TestCase):
    def setUp(self):
        self.dept = Department.objects.create(name='Moulding', description='Moulding line')
        self.shift = Shift.objects.create(
            name='Morning',
            start_time=time(8, 0),
            end_time=time(16, 0),
        )
        self.staff = Staff.objects.create(
            employee_code='PAY001',
            full_name='Rahul Patel',
            phone='9876543210',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Operator',
            shift=self.shift,
            monthly_salary=Decimal('32000.00'),
            status=Staff.Status.ACTIVE,
        )

    def test_payroll_formula_present_half_day_absent_leave_ot_bonus_advance_and_rounding(self):
        # 26 present, 1 half day, 1 absent, 2 leave = 26.5 paid days out of 30
        for d in range(1, 27):
            Attendance.objects.create(
                staff=self.staff,
                date=date(2026, 9, d),
                status=Attendance.Status.PRESENT,
                overtime_hours=Decimal('0.00'),
            )
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 27),
            status=Attendance.Status.HALF_DAY,
            overtime_hours=Decimal('10.00'),
            overtime_payment_amount=Decimal('1500.00'),
        )
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 28),
            status=Attendance.Status.ABSENT,
            overtime_hours=Decimal('0.00'),
        )
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 29),
            status=Attendance.Status.LEAVE,
            overtime_hours=Decimal('0.00'),
        )
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 9, 30),
            status=Attendance.Status.LEAVE,
            overtime_hours=Decimal('0.00'),
        )

        AdvanceSalary.objects.create(
            staff=self.staff,
            amount=Decimal('2000.00'),
            date=date(2026, 9, 10),
            status=AdvanceSalary.Status.APPROVED,
        )

        result = PayrollCalculator.calculate_employee_payroll(
            self.staff,
            month=9,
            year=2026,
            other_bonuses=Decimal('500.00'),
            other_deductions=Decimal('250.00'),
        )

        # 32000 * 26.5 / 30 = 28266.6666... -> 28266.67 (ROUND_HALF_UP)
        self.assertEqual(result['days_present'], Decimal('26.0'))
        self.assertEqual(result['days_half_day'], Decimal('1.0'))
        self.assertEqual(result['days_absent'], Decimal('1.0'))
        self.assertEqual(result['days_leave'], Decimal('2.0'))
        self.assertEqual(result['paid_days'], Decimal('26.50'))
        self.assertEqual(result['base_salary'], Decimal('32000.00'))
        self.assertEqual(result['base_payable'], Decimal('28266.67'))
        self.assertEqual(result['attendance_deduction'], Decimal('3733.33'))
        self.assertEqual(result['overtime_hours'], Decimal('10.00'))
        self.assertEqual(result['overtime_amount'], Decimal('1500.00'))
        self.assertEqual(result['other_bonuses'], Decimal('500.00'))
        # Gross = base_payable (28266.67) + overtime (1500.00) + bonuses (500.00) = 30266.67
        self.assertEqual(result['gross_salary'], Decimal('30266.67'))
        self.assertEqual(result['advance_deduction'], Decimal('2000.00'))
        self.assertEqual(result['other_deductions'], Decimal('250.00'))
        # Net = gross (30266.67) - advance (2000.00) - other_deductions (250.00) = 28016.67
        self.assertEqual(result['net_salary'], Decimal('28016.67'))

    def test_half_up_rounding_half_paise_boundary(self):
        # base_salary = 1000.05 -> * 1 / 30 = 33.335 -> 33.34 under ROUND_HALF_UP
        staff = Staff.objects.create(
            employee_code='PAY_RND',
            full_name='Round Worker',
            phone='9876543299',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Helper',
            shift=self.shift,
            monthly_salary=Decimal('1000.05'),
            status=Staff.Status.ACTIVE,
        )
        Attendance.objects.create(
            staff=staff,
            date=date(2026, 7, 1),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('0.50'),
        )
        result = PayrollCalculator.calculate_employee_payroll(staff, month=7, year=2026)
        # 1000.05 * 1 / 30 = 33.335 -> 33.34; overtime payment is editable (0.00 here, not 0.50 * 10.05)
        self.assertEqual(result['base_payable'], Decimal('33.34'))
        self.assertEqual(result['overtime_hours'], Decimal('0.50'))
        self.assertEqual(result['overtime_amount'], Decimal('0.00'))
        self.assertEqual(result['gross_salary'], Decimal('33.34'))
        self.assertEqual(result['net_salary'], Decimal('33.34'))

    def test_payroll_sums_editable_daily_overtime_payments(self):
        # 2 days with identical 2.00 overtime hours, different payment amounts (100 and 200)
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 11, 1),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
            overtime_payment_amount=Decimal('100.00'),
        )
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 11, 2),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('2.00'),
            overtime_payment_amount=Decimal('200.00'),
        )
        # Legacy-style record with overtime_hours > 0 and default 0.00 payment must stay 0.00
        Attendance.objects.create(
            staff=self.staff,
            date=date(2026, 11, 3),
            status=Attendance.Status.PRESENT,
            overtime_hours=Decimal('3.00'),
        )

        result = PayrollCalculator.calculate_employee_payroll(self.staff, month=11, year=2026)

        # 3 present days on 32000/30 = 3200.00 earned base
        self.assertEqual(result['overtime_hours'], Decimal('7.00'))
        self.assertEqual(result['overtime_amount'], Decimal('300.00'))
        self.assertEqual(result['base_payable'], Decimal('3200.00'))
        self.assertEqual(result['gross_salary'], Decimal('3500.00'))
        self.assertEqual(result['net_salary'], Decimal('3500.00'))


class PayrollFinalizationAtomicityTests(TransactionTestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='pay_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.dept = Department.objects.create(name='Glazing', description='Glazing line')
        self.shift = Shift.objects.create(name='Day', start_time=time(8, 0), end_time=time(16, 0))
        self.staff1 = Staff.objects.create(
            employee_code='FIN001',
            full_name='Worker One',
            phone='9000000001',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Glazer',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.staff2 = Staff.objects.create(
            employee_code='FIN002',
            full_name='Worker Two',
            phone='9000000002',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Glazer',
            shift=self.shift,
            monthly_salary=Decimal('30000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.client.force_authenticate(user=self.admin)

    def test_finalize_all_succeeds_atomically_and_marks_advances_deducted(self):
        for s in (self.staff1, self.staff2):
            Attendance.objects.create(staff=s, date=date(2026, 6, 1), status=Attendance.Status.PRESENT)
            AdvanceSalary.objects.create(
                staff=s,
                amount=Decimal('500.00'),
                date=date(2026, 6, 5),
                status=AdvanceSalary.Status.APPROVED,
            )

        gen_res = self.client.post('/api/payroll/generate/', {'month': 6, 'year': 2026}, format='json')
        self.assertEqual(gen_res.status_code, status.HTTP_200_OK)

        fin_res = self.client.post('/api/payroll/finalize_all/', {'month': 6, 'year': 2026}, format='json')
        self.assertEqual(fin_res.status_code, status.HTTP_200_OK)

        self.assertEqual(Payroll.objects.filter(month=6, year=2026, status=Payroll.Status.FINALIZED).count(), 2)
        self.assertEqual(AdvanceSalary.objects.filter(status=AdvanceSalary.Status.DEDUCTED).count(), 2)

    def test_finalize_all_rolls_back_all_records_if_one_record_fails(self):
        for s in (self.staff1, self.staff2):
            Attendance.objects.create(staff=s, date=date(2026, 5, 1), status=Attendance.Status.PRESENT)
            AdvanceSalary.objects.create(
                staff=s,
                amount=Decimal('500.00'),
                date=date(2026, 5, 5),
                status=AdvanceSalary.Status.APPROVED,
            )

        PayrollCalculator.generate_monthly_payroll(month=5, year=2026)
        # Corrupt the second record's gross_salary to fail pre-finalization consistency validation
        p2 = Payroll.objects.get(staff=self.staff2, month=5, year=2026)
        Payroll.objects.filter(pk=p2.pk).update(gross_salary=Decimal('99999.00'))

        fin_res = self.client.post('/api/payroll/finalize_all/', {'month': 5, 'year': 2026}, format='json')
        self.assertEqual(fin_res.status_code, status.HTTP_400_BAD_REQUEST)

        # Zero records finalized and zero advances marked DEDUCTED
        self.assertEqual(Payroll.objects.filter(month=5, year=2026, status=Payroll.Status.FINALIZED).count(), 0)
        self.assertEqual(Payroll.objects.filter(month=5, year=2026, status=Payroll.Status.DRAFT).count(), 2)
        self.assertEqual(AdvanceSalary.objects.filter(status=AdvanceSalary.Status.APPROVED).count(), 2)


class PayrollContractTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username='contract_admin',
            password='password123',
            role=User.Role.ADMIN,
        )
        self.dept = Department.objects.create(name='Moulding', description='Moulding')
        self.shift = Shift.objects.create(name='Morning', start_time=time(8, 0), end_time=time(16, 0))
        self.staff = Staff.objects.create(
            employee_code='PAY001',
            full_name='Rahul Patel',
            phone='9876543210',
            joining_date=date(2025, 1, 1),
            department=self.dept,
            designation='Operator',
            shift=self.shift,
            monthly_salary=Decimal('32000.00'),
            status=Staff.Status.ACTIVE,
        )
        self.client.force_authenticate(user=self.admin)

    def test_payroll_list_and_detail_match_shared_canonical_contract(self):
        import json
        from django.conf import settings

        fixture_path = settings.BASE_DIR.parent / 'test' / 'fixtures' / 'payroll_contract.json'
        expected_keys = set(json.loads(fixture_path.read_text(encoding='utf-8')).keys())

        Attendance.objects.create(staff=self.staff, date=date(2026, 9, 1), status=Attendance.Status.PRESENT)
        Attendance.objects.create(staff=self.staff, date=date(2026, 9, 2), status=Attendance.Status.HALF_DAY, overtime_hours=Decimal('2.00'))
        Attendance.objects.create(staff=self.staff, date=date(2026, 9, 3), status=Attendance.Status.ABSENT)
        Attendance.objects.create(staff=self.staff, date=date(2026, 9, 4), status=Attendance.Status.LEAVE)

        PayrollCalculator.generate_monthly_payroll(month=9, year=2026)

        list_res = self.client.get('/api/payroll/?month=9&year=2026')
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        list_payload = list_res.data['results'][0]
        self.assertEqual(set(list_payload.keys()), expected_keys)

        detail_res = self.client.get(f"/api/payroll/{list_payload['id']}/")
        self.assertEqual(detail_res.status_code, status.HTTP_200_OK)
        self.assertEqual(set(detail_res.data.keys()), expected_keys)
        self.assertEqual(list_payload, detail_res.data)
