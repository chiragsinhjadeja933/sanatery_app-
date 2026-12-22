import calendar
from datetime import date
from decimal import Decimal, ROUND_HALF_UP

from django.core.exceptions import ValidationError
from django.db import transaction
from django.utils import timezone

from apps.staff.models import Staff, StaffSalaryHistory


class StaffSalaryService:
    """
    Handles effective-dated employee salary updates while keeping finalized
    historical payroll immutable and recalculating affected DRAFT payrolls.
    """

    @staticmethod
    def _period_end(year: int, month: int) -> date:
        last_day = calendar.monthrange(year, month)[1]
        return date(year, month, last_day)

    @classmethod
    def update_monthly_salary(
        cls,
        staff: Staff,
        new_salary: Decimal,
        effective_from: date | None = None,
        changed_by=None,
        reason: str = '',
    ) -> tuple[Staff, list[dict]]:
        from apps.payroll.models import Payroll
        from apps.payroll.services import PayrollCalculator

        quantized_salary = Decimal(new_salary).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)
        if quantized_salary < Decimal('0.00'):
            raise ValidationError({'monthly_salary': 'Monthly salary cannot be negative.'})

        eff_date = effective_from or timezone.localdate()

        with transaction.atomic():
            locked_staff = Staff.objects.select_for_update().get(pk=staff.pk)

            # Ensure historical baseline entry exists before appending a new rate
            if not StaffSalaryHistory.objects.filter(staff=locked_staff).exists():
                StaffSalaryHistory.objects.create(
                    staff=locked_staff,
                    monthly_salary=Decimal(locked_staff.monthly_salary).quantize(
                        Decimal('0.01'), rounding=ROUND_HALF_UP
                    ),
                    effective_from=locked_staff.joining_date,
                    changed_by=None,
                    reason='Baseline salary',
                )

            # Reject effective_from dates that fall inside or before any FINALIZED payroll period
            finalized_payrolls = Payroll.objects.select_for_update().filter(
                staff=locked_staff,
                status=Payroll.Status.FINALIZED,
            )
            for fp in finalized_payrolls:
                if eff_date <= cls._period_end(fp.year, fp.month):
                    raise ValidationError({
                        'effective_from': (
                            f"Cannot apply salary change on or before finalized payroll period "
                            f"({fp.month:02d}/{fp.year}). Finalized payroll history cannot be modified."
                        )
                    })

            StaffSalaryHistory.objects.create(
                staff=locked_staff,
                monthly_salary=quantized_salary,
                effective_from=eff_date,
                changed_by=changed_by,
                reason=(reason or '').strip(),
            )

            today = timezone.localdate()
            active_salary = locked_staff.get_effective_monthly_salary(today)
            locked_staff.monthly_salary = active_salary
            locked_staff.save(update_fields=['monthly_salary', 'updated_at'])

            # Recalculate affected DRAFT payrolls from eff_date forward (never finalized ones)
            draft_payrolls = list(
                Payroll.objects.select_for_update()
                .filter(staff=locked_staff, status=Payroll.Status.DRAFT)
                .order_by('year', 'month', 'id')
            )
            recalculated = []
            for draft in draft_payrolls:
                if cls._period_end(draft.year, draft.month) < eff_date:
                    continue
                recalc_data = PayrollCalculator.calculate_employee_payroll(
                    locked_staff,
                    month=draft.month,
                    year=draft.year,
                    other_bonuses=draft.other_bonuses,
                    other_deductions=draft.other_deductions,
                )
                for key, val in recalc_data.items():
                    setattr(draft, key, val)
                draft.save()
                recalculated.append({
                    'id': draft.id,
                    'month': draft.month,
                    'year': draft.year,
                    'base_salary': str(draft.base_salary),
                    'net_salary': str(draft.net_salary),
                })

        return locked_staff, recalculated
