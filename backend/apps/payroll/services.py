import calendar
from collections import defaultdict
from datetime import date
from decimal import Decimal, ROUND_HALF_UP
from django.core.exceptions import ValidationError
from django.db import transaction
from django.db.models import Sum
from django.utils import timezone

from apps.advances.models import AdvanceSalary
from apps.attendance.models import Attendance
from apps.staff.models import Staff, StaffSalaryHistory
from .models import Payroll

MONEY_QUANT = Decimal('0.01')
DAY_QUANT = Decimal('0.1')
PAID_DAY_QUANT = Decimal('0.01')
ROUNDING_MODE = ROUND_HALF_UP


class PayrollCalculator:
    """
    Authoritative Payroll Calculation Engine.
    Enforces the fixed 30-day standard payroll calculation, explicit ROUND_HALF_UP
    Decimal arithmetic, attendance snapshot preservation, and atomic finalization.
    """

    @staticmethod
    def _quantize_money(value: Decimal) -> Decimal:
        return Decimal(value).quantize(MONEY_QUANT, rounding=ROUNDING_MODE)

    @classmethod
    def calculate_employee_payroll(
        cls,
        staff: Staff,
        month: int,
        year: int,
        pre_attendances=None,
        pre_advances=None,
        pre_base_salary: Decimal | None = None,
        other_bonuses: Decimal = Decimal('0.00'),
        other_deductions: Decimal = Decimal('0.00'),
    ) -> dict:
        """
        Computes all financial fields for a staff member for a given month/year.
        Returns a dictionary of snapshot values ready for Payroll model insertion.
        """
        payroll_days = Decimal('30.00')
        if pre_base_salary is not None:
            base_salary = cls._quantize_money(pre_base_salary)
        else:
            period_end = date(year, month, calendar.monthrange(year, month)[1])
            base_salary = cls._quantize_money(staff.get_effective_monthly_salary(period_end))
        bonuses = cls._quantize_money(other_bonuses)
        other_ded = cls._quantize_money(other_deductions)

        if pre_attendances is not None:
            present_count = Decimal(sum(1 for a in pre_attendances if a.status == Attendance.Status.PRESENT))
            half_day_count = Decimal(sum(1 for a in pre_attendances if a.status == Attendance.Status.HALF_DAY))
            absent_count = Decimal(sum(1 for a in pre_attendances if a.status == Attendance.Status.ABSENT))
            leave_count = Decimal(sum(1 for a in pre_attendances if a.status == Attendance.Status.LEAVE))
            total_ot_hours = sum((Decimal(str(a.overtime_hours)) for a in pre_attendances), Decimal('0.00'))
            total_ot_payment = sum(
                (Decimal(str(a.overtime_payment_amount)) for a in pre_attendances),
                Decimal('0.00'),
            )
        else:
            attendances = Attendance.objects.filter(
                staff=staff,
                date__year=year,
                date__month=month,
            )
            present_count = Decimal(attendances.filter(status=Attendance.Status.PRESENT).count())
            half_day_count = Decimal(attendances.filter(status=Attendance.Status.HALF_DAY).count())
            absent_count = Decimal(attendances.filter(status=Attendance.Status.ABSENT).count())
            leave_count = Decimal(attendances.filter(status=Attendance.Status.LEAVE).count())
            agg = attendances.aggregate(
                total_ot=Sum('overtime_hours'),
                total_ot_pay=Sum('overtime_payment_amount'),
            )
            total_ot_hours = agg['total_ot'] or Decimal('0.00')
            total_ot_payment = agg['total_ot_pay'] or Decimal('0.00')

        days_present = present_count.quantize(DAY_QUANT, rounding=ROUNDING_MODE)
        days_half_day = half_day_count.quantize(DAY_QUANT, rounding=ROUNDING_MODE)
        days_absent = absent_count.quantize(DAY_QUANT, rounding=ROUNDING_MODE)
        days_leave = leave_count.quantize(DAY_QUANT, rounding=ROUNDING_MODE)
        total_ot_hours = cls._quantize_money(total_ot_hours)

        paid_days = (present_count * Decimal('1.0') + half_day_count * Decimal('0.5')).quantize(
            PAID_DAY_QUANT, rounding=ROUNDING_MODE
        )

        # Earned base pay = (contractual base_salary * paid_days) / 30.00
        base_payable = ((base_salary * paid_days) / payroll_days).quantize(
            MONEY_QUANT, rounding=ROUNDING_MODE
        )
        attendance_deduction = max(
            Decimal('0.00'),
            (base_salary - base_payable).quantize(MONEY_QUANT, rounding=ROUNDING_MODE),
        )

        # Sum saved daily overtime payment amounts (overtime_hours is reporting-only)
        overtime_amount = cls._quantize_money(total_ot_payment)

        # Gross Salary = Base Payable + Overtime Amount + Approved Bonuses
        gross_salary = (base_payable + overtime_amount + bonuses).quantize(
            MONEY_QUANT, rounding=ROUNDING_MODE
        )

        if pre_advances is not None:
            advance_deduction = cls._quantize_money(
                sum((Decimal(str(adv.amount)) for adv in pre_advances), Decimal('0.00'))
            )
        else:
            advances = AdvanceSalary.objects.filter(
                staff=staff,
                date__year=year,
                date__month=month,
                status__in=[AdvanceSalary.Status.APPROVED, AdvanceSalary.Status.DEDUCTED],
            )
            advance_deduction = cls._quantize_money(
                advances.aggregate(total_adv=Sum('amount'))['total_adv'] or Decimal('0.00')
            )

        # Net Salary = Gross Salary - Advance Deduction - Other Approved Deductions
        raw_net = gross_salary - advance_deduction - other_ded
        net_salary = max(Decimal('0.00'), raw_net).quantize(MONEY_QUANT, rounding=ROUNDING_MODE)

        return {
            'staff': staff,
            'month': month,
            'year': year,
            'base_salary': base_salary,
            'payroll_days': payroll_days,
            'days_present': days_present,
            'days_half_day': days_half_day,
            'days_absent': days_absent,
            'days_leave': days_leave,
            'paid_days': paid_days,
            'base_payable': base_payable,
            'attendance_deduction': attendance_deduction,
            'overtime_hours': total_ot_hours,
            'overtime_amount': overtime_amount,
            'other_bonuses': bonuses,
            'gross_salary': gross_salary,
            'advance_deduction': advance_deduction,
            'other_deductions': other_ded,
            'net_salary': net_salary,
            'status': Payroll.Status.DRAFT,
        }

    @classmethod
    def generate_monthly_payroll(cls, month: int, year: int, department_id: int = None):
        """
        Generates or updates DRAFT payrolls for active staff for the target month/year.
        Will NOT overwrite records already in FINALIZED status.
        """
        staff_qs = list(Staff.objects.filter(status=Staff.Status.ACTIVE).order_by('id'))
        if department_id:
            staff_qs = [s for s in staff_qs if s.department_id == department_id]

        if not staff_qs:
            return [], []

        staff_ids = [s.id for s in staff_qs]
        generated_records = []
        skipped_finalized = []

        with transaction.atomic():
            existing_payrolls = {
                p.staff_id: p
                for p in Payroll.objects.select_for_update()
                .filter(month=month, year=year, staff_id__in=staff_ids)
                .order_by('id')
            }

            all_attendances = Attendance.objects.filter(
                staff_id__in=staff_ids,
                date__year=year,
                date__month=month,
            )
            attendances_by_staff = defaultdict(list)
            for att in all_attendances:
                attendances_by_staff[att.staff_id].append(att)

            all_advances = AdvanceSalary.objects.filter(
                staff_id__in=staff_ids,
                date__year=year,
                date__month=month,
                status__in=[AdvanceSalary.Status.APPROVED, AdvanceSalary.Status.DEDUCTED],
            )
            advances_by_staff = defaultdict(list)
            for adv in all_advances:
                advances_by_staff[adv.staff_id].append(adv)

            period_end = date(year, month, calendar.monthrange(year, month)[1])
            salary_by_staff = {}
            for entry in (
                StaffSalaryHistory.objects.filter(
                    staff_id__in=staff_ids,
                    effective_from__lte=period_end,
                )
                .order_by('staff_id', '-effective_from', '-created_at', '-id')
            ):
                if entry.staff_id not in salary_by_staff:
                    salary_by_staff[entry.staff_id] = entry.monthly_salary

            for staff in staff_qs:
                existing = existing_payrolls.get(staff.id)
                if existing and existing.is_finalized:
                    skipped_finalized.append(staff.employee_code)
                    continue

                payroll_data = cls.calculate_employee_payroll(
                    staff,
                    month,
                    year,
                    pre_attendances=attendances_by_staff.get(staff.id, []),
                    pre_advances=advances_by_staff.get(staff.id, []),
                    pre_base_salary=salary_by_staff.get(staff.id, staff.monthly_salary),
                    other_bonuses=existing.other_bonuses if existing else Decimal('0.00'),
                    other_deductions=existing.other_deductions if existing else Decimal('0.00'),
                )

                if existing:
                    for key, val in payroll_data.items():
                        setattr(existing, key, val)
                    existing.save()
                    generated_records.append(existing)
                else:
                    payroll_record = Payroll.objects.create(**payroll_data)
                    generated_records.append(payroll_record)

        return generated_records, skipped_finalized

    @classmethod
    def recalculate_draft_payrolls_for_staff_month(
        cls,
        *,
        staff_ids: list[int],
        month: int,
        year: int,
    ) -> list[Payroll]:
        """
        Recalculates existing DRAFT payroll rows for the specified staff and period.
        Never touches FINALIZED payrolls and never creates payrolls for periods that
        have not been generated yet.
        """
        if not staff_ids:
            return []

        unique_ids = list(set(staff_ids))
        with transaction.atomic():
            drafts = list(
                Payroll.objects.select_for_update()
                .select_related('staff')
                .filter(
                    staff_id__in=unique_ids,
                    month=month,
                    year=year,
                    status=Payroll.Status.DRAFT,
                )
                .order_by('id')
            )
            if not drafts:
                return []

            updated: list[Payroll] = []
            for draft in drafts:
                recalc = cls.calculate_employee_payroll(
                    draft.staff,
                    month=draft.month,
                    year=draft.year,
                    other_bonuses=draft.other_bonuses,
                    other_deductions=draft.other_deductions,
                )
                for key, val in recalc.items():
                    setattr(draft, key, val)
                draft.save()
                updated.append(draft)
            return updated

    @classmethod
    def _validate_payroll_for_finalization(cls, payroll: Payroll, approved_advance_total: Decimal | None = None) -> None:
        if payroll.status != Payroll.Status.DRAFT:
            raise ValidationError(
                f"Payroll for {payroll.staff.employee_code} ({payroll.month:02d}/{payroll.year}) is already finalized."
            )

        non_negative_fields = (
            'base_salary',
            'base_payable',
            'attendance_deduction',
            'overtime_hours',
            'overtime_amount',
            'other_bonuses',
            'gross_salary',
            'advance_deduction',
            'other_deductions',
            'net_salary',
        )
        for field_name in non_negative_fields:
            if getattr(payroll, field_name) < Decimal('0.00'):
                raise ValidationError(
                    f"Payroll for {payroll.staff.employee_code} has invalid negative value for {field_name}."
                )

        if payroll.paid_days < Decimal('0.00') or payroll.paid_days > Decimal('31.00'):
            raise ValidationError(
                f"Payroll for {payroll.staff.employee_code} has invalid paid_days ({payroll.paid_days})."
            )

        expected_gross = cls._quantize_money(
            payroll.base_payable + payroll.overtime_amount + payroll.other_bonuses
        )
        if cls._quantize_money(payroll.gross_salary) != expected_gross:
            raise ValidationError(
                f"Payroll gross_salary mismatch for {payroll.staff.employee_code}: "
                f"expected {expected_gross}, got {payroll.gross_salary}. Please regenerate draft before finalizing."
            )

        expected_net = max(
            Decimal('0.00'),
            cls._quantize_money(expected_gross - payroll.advance_deduction - payroll.other_deductions),
        )
        if cls._quantize_money(payroll.net_salary) != expected_net:
            raise ValidationError(
                f"Payroll net_salary mismatch for {payroll.staff.employee_code}: "
                f"expected {expected_net}, got {payroll.net_salary}. Please regenerate draft before finalizing."
            )

        if approved_advance_total is not None and approved_advance_total > cls._quantize_money(payroll.advance_deduction):
            raise ValidationError(
                f"Unreconciled approved advances exist for {payroll.staff.employee_code}. Please regenerate draft before finalizing."
            )

    @classmethod
    def finalize_payroll_record(cls, payroll: Payroll) -> Payroll:
        """
        Finalizes a single payroll record atomically and marks corresponding advances as DEDUCTED.
        """
        with transaction.atomic():
            locked_payroll = Payroll.objects.select_for_update().select_related('staff').get(pk=payroll.pk)
            if locked_payroll.is_finalized:
                return locked_payroll

            approved_advances = list(
                AdvanceSalary.objects.select_for_update()
                .filter(
                    staff=locked_payroll.staff,
                    date__year=locked_payroll.year,
                    date__month=locked_payroll.month,
                    status=AdvanceSalary.Status.APPROVED,
                )
                .order_by('id')
            )
            approved_total = cls._quantize_money(
                sum((Decimal(str(a.amount)) for a in approved_advances), Decimal('0.00'))
            )

            cls._validate_payroll_for_finalization(locked_payroll, approved_advance_total=approved_total)

            now = timezone.now()
            locked_payroll.status = Payroll.Status.FINALIZED
            locked_payroll.finalized_at = now
            locked_payroll.save(update_fields=['status', 'finalized_at', 'updated_at'])

            if approved_advances:
                AdvanceSalary.objects.filter(id__in=[a.id for a in approved_advances]).update(
                    status=AdvanceSalary.Status.DEDUCTED,
                    updated_at=now,
                )

            return locked_payroll

    @classmethod
    def finalize_monthly_payroll(cls, month: int, year: int, department_id: int = None) -> int:
        """
        All-or-nothing batch finalization inside a single outer atomic transaction.
        Locks targets deterministically, validates every target before writing any target,
        and rolls back the entire batch on any validation or database error.
        """
        with transaction.atomic():
            qs = Payroll.objects.filter(
                month=month,
                year=year,
                status=Payroll.Status.DRAFT,
            )
            if department_id:
                qs = qs.filter(staff__department_id=department_id)

            payrolls = list(qs.select_for_update().select_related('staff').order_by('id'))
            if not payrolls:
                return 0

            staff_ids = [p.staff_id for p in payrolls]

            # Lock attendance rows for the period in deterministic order to prevent concurrent mutation
            list(
                Attendance.objects.select_for_update()
                .filter(staff_id__in=staff_ids, date__year=year, date__month=month)
                .order_by('id')
                .values_list('id', flat=True)
            )

            # Lock approved advances in deterministic order
            approved_advances = list(
                AdvanceSalary.objects.select_for_update()
                .filter(
                    staff_id__in=staff_ids,
                    date__year=year,
                    date__month=month,
                    status=AdvanceSalary.Status.APPROVED,
                )
                .order_by('id')
            )
            approved_by_staff = defaultdict(Decimal)
            for adv in approved_advances:
                approved_by_staff[adv.staff_id] += Decimal(str(adv.amount))

            # Validate EVERY target before writing ANY target
            for payroll in payrolls:
                approved_total = cls._quantize_money(approved_by_staff.get(payroll.staff_id, Decimal('0.00')))
                cls._validate_payroll_for_finalization(payroll, approved_advance_total=approved_total)

            # All targets validated; now finalize all records and advances
            now = timezone.now()
            Payroll.objects.filter(id__in=[p.id for p in payrolls]).update(
                status=Payroll.Status.FINALIZED,
                finalized_at=now,
                updated_at=now,
            )

            if approved_advances:
                AdvanceSalary.objects.filter(id__in=[a.id for a in approved_advances]).update(
                    status=AdvanceSalary.Status.DEDUCTED,
                    updated_at=now,
                )

            return len(payrolls)
