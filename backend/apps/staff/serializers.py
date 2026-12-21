from decimal import Decimal
from django.core.exceptions import ValidationError as DjangoValidationError
from rest_framework import serializers
from rest_framework.exceptions import PermissionDenied

from apps.departments.serializers import DepartmentSerializer
from apps.shifts.serializers import ShiftSerializer
from .models import Staff, StaffSalaryHistory
from .services import StaffSalaryService


def _is_manager_or_admin(user) -> bool:
    return bool(
        user
        and user.is_authenticated
        and (user.is_superuser or user.role in ('ADMIN', 'MANAGER'))
    )


class StaffSalaryHistorySerializer(serializers.ModelSerializer):
    changed_by_username = serializers.CharField(
        source='changed_by.username',
        read_only=True,
        allow_null=True,
    )

    class Meta:
        model = StaffSalaryHistory
        fields = [
            'id', 'monthly_salary', 'effective_from',
            'changed_by', 'changed_by_username', 'reason', 'created_at',
        ]
        read_only_fields = fields


class StaffListSerializer(serializers.ModelSerializer):
    department_name = serializers.CharField(source='department.name', read_only=True)
    shift_name = serializers.CharField(source='shift.name', read_only=True, allow_null=True)
    shift_hours = serializers.DecimalField(max_digits=5, decimal_places=2, read_only=True)
    daily_salary = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)
    hourly_salary = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)
    active_salary_effective_from = serializers.DateField(read_only=True)

    class Meta:
        model = Staff
        fields = [
            'id', 'employee_code', 'full_name', 'phone', 'joining_date',
            'department', 'department_name', 'designation',
            'shift', 'shift_name', 'shift_hours', 'salary_type', 'monthly_salary',
            'daily_salary', 'hourly_salary', 'active_salary_effective_from',
            'status', 'created_at', 'updated_at'
        ]


class SupervisorStaffListSerializer(serializers.ModelSerializer):
    department_name = serializers.CharField(source='department.name', read_only=True)
    shift_name = serializers.CharField(source='shift.name', read_only=True, allow_null=True)
    shift_hours = serializers.DecimalField(max_digits=5, decimal_places=2, read_only=True)

    class Meta:
        model = Staff
        fields = [
            'id', 'employee_code', 'full_name', 'phone', 'joining_date',
            'department', 'department_name', 'designation',
            'shift', 'shift_name', 'shift_hours',
            'status', 'created_at', 'updated_at'
        ]


class StaffDetailSerializer(serializers.ModelSerializer):
    department_detail = DepartmentSerializer(source='department', read_only=True)
    shift_detail = ShiftSerializer(source='shift', read_only=True)
    shift_hours = serializers.DecimalField(max_digits=5, decimal_places=2, read_only=True)
    daily_salary = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)
    hourly_salary = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)
    active_salary_effective_from = serializers.DateField(read_only=True)
    salary_history = StaffSalaryHistorySerializer(many=True, read_only=True)

    class Meta:
        model = Staff
        fields = [
            'id', 'employee_code', 'full_name', 'phone', 'joining_date',
            'department', 'department_detail', 'designation',
            'shift', 'shift_detail', 'shift_hours', 'salary_type', 'monthly_salary',
            'daily_salary', 'hourly_salary', 'active_salary_effective_from',
            'salary_history', 'status', 'created_at', 'updated_at'
        ]


class SupervisorStaffDetailSerializer(serializers.ModelSerializer):
    department_detail = DepartmentSerializer(source='department', read_only=True)
    shift_detail = ShiftSerializer(source='shift', read_only=True)
    shift_hours = serializers.DecimalField(max_digits=5, decimal_places=2, read_only=True)

    class Meta:
        model = Staff
        fields = [
            'id', 'employee_code', 'full_name', 'phone', 'joining_date',
            'department', 'department_detail', 'designation',
            'shift', 'shift_detail', 'shift_hours',
            'status', 'created_at', 'updated_at'
        ]


class StaffCreateUpdateSerializer(serializers.ModelSerializer):
    effective_from = serializers.DateField(required=False, allow_null=True, write_only=True)
    salary_change_reason = serializers.CharField(
        required=False,
        allow_blank=True,
        max_length=255,
        default='',
        write_only=True,
    )

    class Meta:
        model = Staff
        fields = [
            'id', 'employee_code', 'full_name', 'phone', 'joining_date',
            'department', 'designation', 'shift', 'salary_type',
            'monthly_salary', 'effective_from', 'salary_change_reason', 'status'
        ]

    def validate_monthly_salary(self, value):
        if value < Decimal('0'):
            raise serializers.ValidationError("Monthly salary cannot be negative.")
        return value

    def validate(self, attrs):
        request = self.context.get('request')
        user = getattr(request, 'user', None)
        if not _is_manager_or_admin(user):
            raise PermissionDenied("Only Admin and Manager roles can modify staff or compensation.")
        return attrs

    def create(self, validated_data):
        effective_from = validated_data.pop('effective_from', None)
        reason = validated_data.pop('salary_change_reason', '')
        request = self.context.get('request')
        user = getattr(request, 'user', None)

        instance = Staff(**validated_data)
        instance._changed_by = user if (user and user.is_authenticated) else None
        if effective_from is not None:
            instance._initial_effective_from = effective_from
        if reason:
            instance._initial_salary_reason = reason
        instance.save()
        return instance

    def update(self, instance, validated_data):
        effective_from = validated_data.pop('effective_from', None)
        reason = validated_data.pop('salary_change_reason', '')
        has_salary_in_payload = 'monthly_salary' in validated_data
        new_salary = validated_data.pop('monthly_salary', None)

        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        if validated_data:
            instance.save()

        self._recalculated_draft_payrolls = []
        if has_salary_in_payload and new_salary is not None:
            request = self.context.get('request')
            user = getattr(request, 'user', None)
            salary_changed = new_salary != instance.monthly_salary or effective_from is not None
            if salary_changed:
                try:
                    instance, recalculated = StaffSalaryService.update_monthly_salary(
                        staff=instance,
                        new_salary=new_salary,
                        effective_from=effective_from,
                        changed_by=user if (user and user.is_authenticated) else None,
                        reason=reason,
                    )
                    self._recalculated_draft_payrolls = recalculated
                except DjangoValidationError as exc:
                    raise serializers.ValidationError(exc.message_dict if hasattr(exc, 'message_dict') else exc.messages)

        return instance

    def to_representation(self, instance):
        data = StaffDetailSerializer(instance, context=self.context).data
        recalc = getattr(self, '_recalculated_draft_payrolls', None)
        if recalc is not None:
            data['recalculated_draft_payrolls'] = recalc
        return data
