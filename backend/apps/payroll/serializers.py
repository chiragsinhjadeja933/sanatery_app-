from rest_framework import serializers
from .models import Payroll


class CanonicalPayrollSerializer(serializers.ModelSerializer):
    employee_code = serializers.CharField(source='staff.employee_code', read_only=True)
    staff_name = serializers.CharField(source='staff.full_name', read_only=True)
    phone = serializers.CharField(source='staff.phone', read_only=True)
    department_name = serializers.CharField(source='staff.department.name', read_only=True)
    designation = serializers.CharField(source='staff.designation', read_only=True)
    shift_name = serializers.CharField(source='staff.shift.name', read_only=True, allow_null=True)
    total_working_days = serializers.IntegerField(read_only=True)
    calculated_earned_salary = serializers.DecimalField(
        source='base_payable',
        max_digits=12,
        decimal_places=2,
        read_only=True,
    )
    overtime_payment_amount = serializers.DecimalField(
        source='overtime_amount',
        max_digits=12,
        decimal_places=2,
        read_only=True,
    )
    is_finalized = serializers.BooleanField(read_only=True)

    class Meta:
        model = Payroll
        fields = [
            'id', 'staff', 'employee_code', 'staff_name', 'phone',
            'department_name', 'designation', 'shift_name',
            'month', 'year', 'payroll_days', 'total_working_days',
            'days_present', 'days_half_day', 'days_absent', 'days_leave',
            'paid_days', 'base_salary', 'base_payable', 'calculated_earned_salary',
            'attendance_deduction', 'overtime_hours',
            'overtime_amount', 'overtime_payment_amount', 'other_bonuses', 'gross_salary',
            'advance_deduction', 'other_deductions', 'net_salary',
            'status', 'is_finalized', 'generated_at', 'finalized_at',
        ]


class PayrollListSerializer(CanonicalPayrollSerializer):
    pass


class PayrollDetailSerializer(CanonicalPayrollSerializer):
    pass


class PayrollGenerateRequestSerializer(serializers.Serializer):
    month = serializers.IntegerField(min_value=1, max_value=12)
    year = serializers.IntegerField(min_value=2000, max_value=2100)
    department_id = serializers.IntegerField(required=False, allow_null=True)
