from decimal import Decimal, ROUND_HALF_UP
import hashlib
import json
from django.core.exceptions import ValidationError
from django.db import IntegrityError, transaction
from django.utils import timezone

from apps.payroll.models import Payroll
from apps.payroll.services import PayrollCalculator
from apps.staff.models import Staff
from .models import Attendance, AttendanceSyncOperation

MONEY_QUANT = Decimal('0.01')


class AttendanceService:
    """
    Service layer enforcing attendance integrity, duplicate prevention,
    concurrency safety, and finalized-payroll immutability across API and internal callers.
    """

    @staticmethod
    def ensure_payroll_not_finalized(staff: Staff, target_date) -> None:
        if Payroll.objects.filter(
            staff=staff,
            month=target_date.month,
            year=target_date.year,
            status=Payroll.Status.FINALIZED,
        ).exists():
            raise ValidationError(
                f"Attendance for {target_date.strftime('%B %Y')} is locked. Payroll has already been finalized."
            )

    @staticmethod
    def ensure_payroll_not_finalized_bulk(staff_ids: list[int], target_date) -> None:
        finalized_codes = list(
            Payroll.objects.filter(
                staff_id__in=staff_ids,
                month=target_date.month,
                year=target_date.year,
                status=Payroll.Status.FINALIZED,
            ).values_list('staff__employee_code', flat=True)
        )
        if finalized_codes:
            raise ValidationError(
                f"Attendance cannot be modified. Payroll for {target_date.strftime('%B %Y')} is already finalized for: {', '.join(finalized_codes)}."
            )

    @classmethod
    def create_attendance(
        cls,
        *,
        staff: Staff,
        target_date,
        status_val: str = Attendance.Status.PRESENT,
        overtime_hours: Decimal = Decimal('0.00'),
        overtime_payment_amount: Decimal = Decimal('0.00'),
        remarks: str = '',
    ) -> Attendance:
        payment = Decimal(str(overtime_payment_amount)).quantize(MONEY_QUANT, rounding=ROUND_HALF_UP)
        if payment < Decimal('0.00'):
            raise ValidationError("Overtime payment amount cannot be negative.")

        with transaction.atomic():
            cls.ensure_payroll_not_finalized(staff, target_date)

            if Attendance.objects.filter(staff=staff, date=target_date).exists():
                raise ValidationError(
                    f"Attendance for {staff.full_name} ({staff.employee_code}) on {target_date} already exists."
                )

            record = Attendance(
                staff=staff,
                date=target_date,
                status=status_val,
                overtime_hours=overtime_hours,
                overtime_payment_amount=payment,
                remarks=remarks or '',
            )
            record.full_clean()
            try:
                record.save()
            except IntegrityError as exc:
                raise ValidationError(
                    f"Attendance for {staff.full_name} ({staff.employee_code}) on {target_date} already exists."
                ) from exc
            PayrollCalculator.recalculate_draft_payrolls_for_staff_month(
                staff_ids=[staff.id],
                month=target_date.month,
                year=target_date.year,
            )
            return record

    @classmethod
    def update_attendance(
        cls,
        instance: Attendance,
        *,
        staff: Staff | None = None,
        target_date=None,
        status_val: str | None = None,
        overtime_hours: Decimal | None = None,
        overtime_payment_amount: Decimal | None = None,
        remarks: str | None = None,
    ) -> Attendance:
        if overtime_payment_amount is not None:
            payment = Decimal(str(overtime_payment_amount)).quantize(MONEY_QUANT, rounding=ROUND_HALF_UP)
            if payment < Decimal('0.00'):
                raise ValidationError("Overtime payment amount cannot be negative.")
        else:
            payment = None

        with transaction.atomic():
            old_staff_id = instance.staff_id
            old_month = instance.date.month
            old_year = instance.date.year
            cls.ensure_payroll_not_finalized(instance.staff, instance.date)

            new_staff = staff if staff is not None else instance.staff
            new_date = target_date if target_date is not None else instance.date

            if new_staff != instance.staff or new_date != instance.date:
                cls.ensure_payroll_not_finalized(new_staff, new_date)

            if Attendance.objects.filter(staff=new_staff, date=new_date).exclude(pk=instance.pk).exists():
                raise ValidationError(
                    f"Attendance for {new_staff.full_name} ({new_staff.employee_code}) on {new_date} already exists."
                )

            instance.staff = new_staff
            instance.date = new_date
            if status_val is not None:
                instance.status = status_val
            if overtime_hours is not None:
                instance.overtime_hours = overtime_hours
            if payment is not None:
                instance.overtime_payment_amount = payment
            if remarks is not None:
                instance.remarks = remarks

            instance.full_clean()
            try:
                instance.save()
            except IntegrityError as exc:
                raise ValidationError(
                    f"Attendance for {new_staff.full_name} ({new_staff.employee_code}) on {new_date} already exists."
                ) from exc

            PayrollCalculator.recalculate_draft_payrolls_for_staff_month(
                staff_ids=[new_staff.id],
                month=new_date.month,
                year=new_date.year,
            )
            if (old_staff_id, old_month, old_year) != (new_staff.id, new_date.month, new_date.year):
                PayrollCalculator.recalculate_draft_payrolls_for_staff_month(
                    staff_ids=[old_staff_id],
                    month=old_month,
                    year=old_year,
                )
            return instance

    @classmethod
    def delete_attendance(cls, instance: Attendance) -> None:
        with transaction.atomic():
            staff_id = instance.staff_id
            month = instance.date.month
            year = instance.date.year
            cls.ensure_payroll_not_finalized(instance.staff, instance.date)
            instance.delete()
            PayrollCalculator.recalculate_draft_payrolls_for_staff_month(
                staff_ids=[staff_id],
                month=month,
                year=year,
            )

    @classmethod
    def bulk_mark_attendance(cls, *, target_date, items: list[dict]) -> int:
        if not items:
            return 0

        staff_ids = [item['staff_id'] for item in items]
        if len(staff_ids) != len(set(staff_ids)):
            raise ValidationError("Duplicate staff entries found in bulk attendance submission.")

        existing_staff_ids = set(Staff.objects.filter(id__in=staff_ids).values_list('id', flat=True))
        missing_ids = [sid for sid in staff_ids if sid not in existing_staff_ids]
        if missing_ids:
            raise ValidationError(f"Invalid staff IDs provided: {', '.join(map(str, missing_ids))}.")

        for item in items:
            ot = item.get('overtime_hours')
            if ot is not None and (ot < Decimal('0.00') or ot > Decimal('12.00')):
                raise ValidationError("Overtime hours must be between 0.00 and 12.00.")
            ot_pay = item.get('overtime_payment_amount')
            if ot_pay is not None and ot_pay < Decimal('0.00'):
                raise ValidationError("Overtime payment amount cannot be negative.")

        with transaction.atomic():
            cls.ensure_payroll_not_finalized_bulk(staff_ids, target_date)

            existing_records = {
                att.staff_id: att
                for att in Attendance.objects.select_for_update().filter(
                    date=target_date,
                    staff_id__in=staff_ids,
                )
            }

            now = timezone.now()
            to_create = []
            to_update = []

            for item in items:
                staff_id = item['staff_id']
                status_val = item['status']
                ot_hours = item.get('overtime_hours')
                ot_pay = item.get('overtime_payment_amount')
                remarks = item.get('remarks', '') or ''

                if staff_id in existing_records:
                    rec = existing_records[staff_id]
                    rec.status = status_val
                    if ot_hours is not None:
                        rec.overtime_hours = ot_hours
                    if ot_pay is not None:
                        rec.overtime_payment_amount = Decimal(str(ot_pay)).quantize(
                            MONEY_QUANT, rounding=ROUND_HALF_UP
                        )
                    rec.remarks = remarks
                    rec.updated_at = now
                    to_update.append(rec)
                else:
                    to_create.append(
                        Attendance(
                            staff_id=staff_id,
                            date=target_date,
                            status=status_val,
                            overtime_hours=ot_hours if ot_hours is not None else Decimal('0.00'),
                            overtime_payment_amount=(
                                Decimal(str(ot_pay)).quantize(MONEY_QUANT, rounding=ROUND_HALF_UP)
                                if ot_pay is not None
                                else Decimal('0.00')
                            ),
                            remarks=remarks,
                        )
                    )

            try:
                if to_update:
                    Attendance.objects.bulk_update(
                        to_update,
                        ['status', 'overtime_hours', 'overtime_payment_amount', 'remarks', 'updated_at'],
                    )
                if to_create:
                    Attendance.objects.bulk_create(to_create)
            except IntegrityError as exc:
                raise ValidationError(
                    "Concurrent attendance submission conflicted with an existing record."
                ) from exc

            PayrollCalculator.recalculate_draft_payrolls_for_staff_month(
                staff_ids=staff_ids,
                month=target_date.month,
                year=target_date.year,
            )
            return len(to_update) + len(to_create)

    @staticmethod
    def compute_payload_hash(payload) -> str:
        canonical = json.dumps(payload, sort_keys=True, separators=(',', ':'), default=str)
        return hashlib.sha256(canonical.encode('utf-8')).hexdigest()

    @classmethod
    def get_idempotent_replay(cls, *, operation_id: str, endpoint: str, payload_hash: str):
        existing = AttendanceSyncOperation.objects.select_for_update().filter(
            operation_id=operation_id
        ).first()
        if existing is None:
            return None, False
        if existing.endpoint != endpoint or existing.payload_hash != payload_hash:
            return None, True
        return existing, False

    @classmethod
    def record_idempotent_operation(
        cls,
        *,
        operation_id: str,
        payload_version: int,
        endpoint: str,
        business_key: str,
        payload_hash: str,
        response_status: int,
        response_body: dict,
    ) -> AttendanceSyncOperation:
        serializable_body = json.loads(json.dumps(response_body, default=str))
        return AttendanceSyncOperation.objects.create(
            operation_id=operation_id,
            payload_version=payload_version,
            endpoint=endpoint,
            business_key=business_key,
            payload_hash=payload_hash,
            response_status=response_status,
            response_body=serializable_body,
        )
