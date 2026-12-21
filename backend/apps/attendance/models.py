from django.db import models
from django.core.exceptions import ValidationError
from decimal import Decimal
from apps.core.models import TimeStampedModel
from apps.staff.models import Staff

class Attendance(TimeStampedModel):
    class Status(models.TextChoices):
        PRESENT = 'PRESENT', 'Present'
        HALF_DAY = 'HALF_DAY', 'Half Day'
        ABSENT = 'ABSENT', 'Absent'
        LEAVE = 'LEAVE', 'Leave'

    staff = models.ForeignKey(
        Staff, 
        on_delete=models.PROTECT, 
        related_name='attendance_records'
    )
    date = models.DateField(db_index=True)
    status = models.CharField(
        max_length=20, 
        choices=Status.choices, 
        default=Status.PRESENT
    )
    overtime_hours = models.DecimalField(
        max_digits=4, 
        decimal_places=2, 
        default=Decimal('0.00'),
        help_text="Overtime hours worked on this day (0.00 to 12.00; reporting only)."
    )
    overtime_payment_amount = models.DecimalField(
        max_digits=12,
        decimal_places=2,
        default=Decimal('0.00'),
        help_text="Editable overtime payment amount for this day (>= 0.00)."
    )
    remarks = models.CharField(max_length=255, blank=True, default='')

    class Meta:
        db_table = 'attendance'
        ordering = ['-date', 'staff__employee_code']
        constraints = [
            models.UniqueConstraint(
                fields=['staff', 'date'], 
                name='unique_staff_date_attendance'
            ),
            models.CheckConstraint(
                condition=models.Q(overtime_hours__gte=0) & models.Q(overtime_hours__lte=12),
                name='attendance_overtime_hours_range'
            ),
            models.CheckConstraint(
                condition=models.Q(overtime_payment_amount__gte=0),
                name='attendance_overtime_payment_non_negative'
            ),
        ]
        indexes = [
            models.Index(fields=['date']),
            models.Index(fields=['staff', 'date']),
        ]

    def clean(self):
        super().clean()
        if self.overtime_hours < 0 or self.overtime_hours > 12:
            raise ValidationError({'overtime_hours': 'Overtime hours must be between 0.00 and 12.00.'})
        if self.overtime_payment_amount < 0:
            raise ValidationError({'overtime_payment_amount': 'Overtime payment amount cannot be negative.'})

    def __str__(self):
        return f"{self.staff.employee_code} - {self.date} ({self.status})"

    @property
    def paid_day_weight(self):
        if self.status == self.Status.PRESENT:
            return Decimal('1.0')
        elif self.status == self.Status.HALF_DAY:
            return Decimal('0.5')
        return Decimal('0.0')

    @property
    def overtime_amount(self):
        return Decimal(str(self.overtime_payment_amount)).quantize(Decimal('0.01'))


class AttendanceSyncOperation(models.Model):
    class Endpoint(models.TextChoices):
        CREATE = 'CREATE', 'Single Create'
        BULK_MARK = 'BULK_MARK', 'Bulk Mark'

    operation_id = models.CharField(max_length=64, unique=True, db_index=True)
    payload_version = models.PositiveSmallIntegerField(default=1)
    endpoint = models.CharField(max_length=32, choices=Endpoint.choices)
    business_key = models.CharField(max_length=128, db_index=True)
    payload_hash = models.CharField(max_length=64)
    response_status = models.PositiveSmallIntegerField()
    response_body = models.JSONField(default=dict)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'attendance_sync_operations'
        ordering = ['-created_at']

    def __str__(self):
        return f"{self.endpoint}:{self.operation_id} ({self.business_key})"
