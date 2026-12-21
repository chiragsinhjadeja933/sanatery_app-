from django.db import models
from decimal import Decimal
from apps.core.models import TimeStampedModel
from apps.staff.models import Staff

class Payroll(TimeStampedModel):
    class Status(models.TextChoices):
        DRAFT = 'DRAFT', 'Draft'
        FINALIZED = 'FINALIZED', 'Finalized'

    staff = models.ForeignKey(
        Staff, 
        on_delete=models.PROTECT, 
        related_name='payrolls'
    )
    month = models.SmallIntegerField(help_text="Payroll month (1-12).")
    year = models.SmallIntegerField(help_text="Payroll year (e.g. 2026).")
    
    # Financial snapshot fields
    base_salary = models.DecimalField(
        max_digits=12, 
        decimal_places=2,
        help_text="Snapshot of contractual monthly base salary at generation time."
    )
    payroll_days = models.DecimalField(
        max_digits=4, 
        decimal_places=2, 
        default=Decimal('30.00'),
        help_text="Standard payroll days in month (usually 30.00)."
    )
    days_present = models.DecimalField(
        max_digits=5,
        decimal_places=1,
        default=Decimal('0.0'),
        help_text="Snapshot of present days in payroll month."
    )
    days_half_day = models.DecimalField(
        max_digits=5,
        decimal_places=1,
        default=Decimal('0.0'),
        help_text="Snapshot of half days in payroll month."
    )
    days_absent = models.DecimalField(
        max_digits=5,
        decimal_places=1,
        default=Decimal('0.0'),
        help_text="Snapshot of absent days in payroll month."
    )
    days_leave = models.DecimalField(
        max_digits=5,
        decimal_places=1,
        default=Decimal('0.0'),
        help_text="Snapshot of leave days in payroll month."
    )
    paid_days = models.DecimalField(
        max_digits=4, 
        decimal_places=2, 
        default=Decimal('0.00'),
        help_text="Calculated paid days (Present + 0.5 * HalfDay)."
    )
    base_payable = models.DecimalField(
        max_digits=12,
        decimal_places=2,
        default=Decimal('0.00'),
        help_text="Attendance-adjusted earned base salary."
    )
    attendance_deduction = models.DecimalField(
        max_digits=12, 
        decimal_places=2, 
        default=Decimal('0.00'),
        help_text="Deduction for unpaid/absent days."
    )
    overtime_hours = models.DecimalField(
        max_digits=6, 
        decimal_places=2, 
        default=Decimal('0.00'),
        help_text="Total overtime hours worked in month (reporting only)."
    )
    overtime_amount = models.DecimalField(
        max_digits=12, 
        decimal_places=2, 
        default=Decimal('0.00'),
        help_text="Total overtime pay (sum of daily editable overtime payments)."
    )
    other_bonuses = models.DecimalField(
        max_digits=12,
        decimal_places=2,
        default=Decimal('0.00'),
        help_text="Approved bonuses and incentives."
    )
    gross_salary = models.DecimalField(
        max_digits=12, 
        decimal_places=2,
        help_text="Gross earned pay = Base Payable + Overtime Amount + Other Bonuses."
    )
    advance_deduction = models.DecimalField(
        max_digits=12, 
        decimal_places=2, 
        default=Decimal('0.00'),
        help_text="Total salary advances deducted this month."
    )
    other_deductions = models.DecimalField(
        max_digits=12, 
        decimal_places=2, 
        default=Decimal('0.00')
    )
    net_salary = models.DecimalField(
        max_digits=12, 
        decimal_places=2,
        help_text="Final payable salary = max(0.00, Gross Salary - Advance Deduction - Other Deductions)."
    )
    status = models.CharField(
        max_length=20, 
        choices=Status.choices, 
        default=Status.DRAFT
    )
    generated_at = models.DateTimeField(auto_now_add=True)
    finalized_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        db_table = 'payroll'
        ordering = ['-year', '-month', 'staff__employee_code']
        constraints = [
            models.UniqueConstraint(
                fields=['staff', 'month', 'year'],
                name='unique_staff_month_year_payroll'
            ),
            models.CheckConstraint(
                condition=models.Q(base_salary__gte=0),
                name='payroll_base_salary_non_negative'
            ),
            models.CheckConstraint(
                condition=models.Q(base_payable__gte=0),
                name='payroll_base_payable_non_negative'
            ),
            models.CheckConstraint(
                condition=models.Q(other_bonuses__gte=0),
                name='payroll_other_bonuses_non_negative'
            ),
            models.CheckConstraint(
                condition=models.Q(advance_deduction__gte=0),
                name='payroll_advance_deduction_non_negative'
            ),
            models.CheckConstraint(
                condition=models.Q(other_deductions__gte=0),
                name='payroll_other_deductions_non_negative'
            ),
            models.CheckConstraint(
                condition=models.Q(net_salary__gte=0),
                name='payroll_net_salary_non_negative'
            ),
            models.CheckConstraint(
                condition=models.Q(paid_days__gte=0) & models.Q(paid_days__lte=31),
                name='payroll_paid_days_range'
            ),
            models.CheckConstraint(
                condition=models.Q(month__gte=1) & models.Q(month__lte=12),
                name='payroll_month_valid_range'
            ),
        ]
        indexes = [
            models.Index(fields=['month', 'year']),
            models.Index(fields=['staff', 'month', 'year']),
            models.Index(fields=['status']),
        ]

    def __str__(self):
        return f"{self.staff.employee_code} - {self.month:02d}/{self.year} (₹{self.net_salary} - {self.status})"

    @property
    def is_finalized(self):
        return self.status == self.Status.FINALIZED

    @property
    def calculated_earned_salary(self):
        return self.base_payable

    @property
    def total_working_days(self):
        return int(self.payroll_days)
