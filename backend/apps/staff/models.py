from decimal import Decimal, ROUND_HALF_UP
from django.conf import settings
from django.core.exceptions import ValidationError
from django.db import models
from django.utils import timezone
from apps.core.models import TimeStampedModel
from apps.departments.models import Department
from apps.shifts.models import Shift


class Staff(TimeStampedModel):
    class Status(models.TextChoices):
        ACTIVE = 'ACTIVE', 'Active'
        INACTIVE = 'INACTIVE', 'Inactive'

    class SalaryType(models.TextChoices):
        MONTHLY = 'MONTHLY', 'Monthly'

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='staff_profile',
        help_text="Authenticated login user linked to this staff record for self-service access.",
    )

    employee_code = models.CharField(
        max_length=30,
        unique=True,
        db_index=True,
        help_text="Unique Employee ID / Code (e.g. STF001)."
    )
    full_name = models.CharField(max_length=150)
    phone = models.CharField(max_length=20)
    joining_date = models.DateField()
    department = models.ForeignKey(
        Department,
        on_delete=models.PROTECT,
        related_name='staff_members'
    )
    designation = models.CharField(max_length=100)
    shift = models.ForeignKey(
        Shift,
        on_delete=models.PROTECT,
        null=True,
        blank=True,
        related_name='staff_members'
    )
    salary_type = models.CharField(
        max_length=20,
        choices=SalaryType.choices,
        default=SalaryType.MONTHLY
    )
    monthly_salary = models.DecimalField(
        max_digits=12,
        decimal_places=2,
        default=Decimal('0.00'),
        help_text="Active monthly salary in currency units."
    )
    status = models.CharField(
        max_length=20,
        choices=Status.choices,
        default=Status.ACTIVE,
        db_index=True
    )

    class Meta:
        db_table = 'staff'
        ordering = ['employee_code']
        constraints = [
            models.CheckConstraint(
                condition=models.Q(monthly_salary__gte=0),
                name='staff_monthly_salary_non_negative'
            ),
        ]

    def clean(self):
        super().clean()
        if self.monthly_salary < 0:
            raise ValidationError({'monthly_salary': 'Monthly salary cannot be negative.'})

    def save(self, *args, **kwargs):
        is_creating = self._state.adding
        super().save(*args, **kwargs)
        if is_creating and not getattr(self, '_skip_initial_salary_history', False):
            if not StaffSalaryHistory.objects.filter(staff=self).exists():
                StaffSalaryHistory.objects.create(
                    staff=self,
                    monthly_salary=Decimal(self.monthly_salary).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP),
                    effective_from=getattr(self, '_initial_effective_from', None) or self.joining_date,
                    changed_by=getattr(self, '_changed_by', None),
                    reason=getattr(self, '_initial_salary_reason', 'Initial salary'),
                )

    def __str__(self):
        return f"{self.employee_code} - {self.full_name}"

    @property
    def daily_salary(self):
        """Standard 30-day daily salary assumption."""
        return (self.monthly_salary / Decimal('30')).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)

    @property
    def shift_hours(self):
        """Extracts duration hours from assigned shift; defaults to 8.0 hours if unassigned."""
        if self.shift and self.shift.duration_hours > 0:
            return Decimal(str(self.shift.duration_hours))
        return Decimal('8.00')

    @property
    def hourly_salary(self):
        """Calculates hourly rate dynamically based on active monthly salary and shift hours."""
        return (self.daily_salary / self.shift_hours).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)

    def get_effective_monthly_salary(self, target_date):
        """
        Returns the effective monthly salary as of target_date using StaffSalaryHistory.
        Falls back to staff.monthly_salary if no history entry matches.
        """
        entry = (
            self.salary_history.filter(effective_from__lte=target_date)
            .order_by('-effective_from', '-created_at', '-id')
            .values_list('monthly_salary', flat=True)
            .first()
        )
        if entry is not None:
            return Decimal(entry).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)
        return Decimal(self.monthly_salary).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)

    @property
    def active_salary_effective_from(self):
        today = timezone.localdate()
        eff = (
            self.salary_history.filter(effective_from__lte=today)
            .order_by('-effective_from', '-created_at', '-id')
            .values_list('effective_from', flat=True)
            .first()
        )
        return eff or self.joining_date


class StaffSalaryHistory(models.Model):
    staff = models.ForeignKey(
        Staff,
        on_delete=models.CASCADE,
        related_name='salary_history',
    )
    monthly_salary = models.DecimalField(
        max_digits=12,
        decimal_places=2,
    )
    effective_from = models.DateField(db_index=True)
    changed_by = models.ForeignKey(
        'accounts.User',
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='salary_changes_made',
    )
    reason = models.CharField(max_length=255, blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'staff_salary_history'
        ordering = ['-effective_from', '-created_at', '-id']
        constraints = [
            models.CheckConstraint(
                condition=models.Q(monthly_salary__gte=0),
                name='salary_history_monthly_salary_non_negative',
            ),
        ]
        indexes = [
            models.Index(fields=['staff', 'effective_from']),
        ]

    def __str__(self):
        return f"{self.staff.employee_code}: {self.monthly_salary} effective {self.effective_from}"
