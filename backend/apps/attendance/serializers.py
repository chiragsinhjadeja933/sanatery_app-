from decimal import Decimal
from django.core.exceptions import ValidationError as DjangoValidationError
from rest_framework import serializers
from rest_framework.exceptions import PermissionDenied

from apps.payroll.models import Payroll
from apps.staff.models import Staff
from .models import Attendance
from .services import AttendanceService


def _is_manager_or_admin(user) -> bool:
    return bool(
        user
        and user.is_authenticated
        and (user.role in ('ADMIN', 'MANAGER') or user.is_superuser)
    )


class AttendanceSerializer(serializers.ModelSerializer):
    employee_code = serializers.CharField(source='staff.employee_code', read_only=True)
    staff_name = serializers.CharField(source='staff.full_name', read_only=True)
    department_name = serializers.CharField(source='staff.department.name', read_only=True)
    overtime_amount = serializers.DecimalField(
        source='overtime_payment_amount',
        max_digits=12,
        decimal_places=2,
        read_only=True,
    )
    paid_day_weight = serializers.DecimalField(max_digits=3, decimal_places=1, read_only=True)
    is_payroll_finalized = serializers.SerializerMethodField()

    class Meta:
        model = Attendance
        fields = [
            'id', 'staff', 'employee_code', 'staff_name', 'department_name',
            'date', 'status', 'overtime_hours', 'overtime_payment_amount',
            'overtime_amount', 'paid_day_weight',
            'is_payroll_finalized', 'remarks', 'created_at', 'updated_at'
        ]
        read_only_fields = ['id', 'created_at', 'updated_at']

    def get_is_payroll_finalized(self, obj) -> bool:
        finalized_keys = self.context.get('finalized_keys')
        if finalized_keys is not None:
            return (obj.staff_id, obj.date.month, obj.date.year) in finalized_keys
        return Payroll.objects.filter(
            staff_id=obj.staff_id,
            month=obj.date.month,
            year=obj.date.year,
            status=Payroll.Status.FINALIZED,
        ).exists()


class SupervisorAttendanceSerializer(serializers.ModelSerializer):
    employee_code = serializers.CharField(source='staff.employee_code', read_only=True)
    staff_name = serializers.CharField(source='staff.full_name', read_only=True)
    department_name = serializers.CharField(source='staff.department.name', read_only=True)
    paid_day_weight = serializers.DecimalField(max_digits=3, decimal_places=1, read_only=True)
    is_payroll_finalized = serializers.SerializerMethodField()

    class Meta:
        model = Attendance
        fields = [
            'id', 'staff', 'employee_code', 'staff_name', 'department_name',
            'date', 'status', 'overtime_hours',
            'paid_day_weight', 'is_payroll_finalized', 'remarks', 'created_at', 'updated_at'
        ]
        read_only_fields = ['id', 'created_at', 'updated_at']

    def get_is_payroll_finalized(self, obj) -> bool:
        finalized_keys = self.context.get('finalized_keys')
        if finalized_keys is not None:
            return (obj.staff_id, obj.date.month, obj.date.year) in finalized_keys
        return Payroll.objects.filter(
            staff_id=obj.staff_id,
            month=obj.date.month,
            year=obj.date.year,
            status=Payroll.Status.FINALIZED,
        ).exists()


class AttendanceCreateUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Attendance
        fields = [
            'id', 'staff', 'date', 'status',
            'overtime_hours', 'overtime_payment_amount', 'remarks'
        ]
        read_only_fields = ['id']
        validators = []

    def validate_overtime_hours(self, value):
        if value < Decimal('0') or value > Decimal('12'):
            raise serializers.ValidationError("Overtime hours must be between 0.00 and 12.00.")
        return value

    def validate_overtime_payment_amount(self, value):
        if value < Decimal('0'):
            raise serializers.ValidationError("Overtime payment amount cannot be negative.")
        return value

    def validate(self, attrs):
        request = self.context.get('request')
        user = getattr(request, 'user', None)
        raw_data = self.initial_data if isinstance(self.initial_data, dict) else {}

        if request is not None and not _is_manager_or_admin(user):
            if 'overtime_payment_amount' in raw_data:
                raise PermissionDenied("Only Admins and Managers can submit or edit overtime payment.")
            if 'overtime_hours' in raw_data:
                if self.instance is None:
                    if attrs.get('overtime_hours', Decimal('0.00')) != Decimal('0.00'):
                        raise PermissionDenied("Only Admins and Managers can submit or edit overtime hours.")
                elif attrs.get('overtime_hours') != self.instance.overtime_hours:
                    raise PermissionDenied("Only Admins and Managers can edit overtime hours.")

        staff = attrs.get('staff', getattr(self.instance, 'staff', None))
        target_date = attrs.get('date', getattr(self.instance, 'date', None))

        if self.instance is not None:
            if Payroll.objects.filter(
                staff=self.instance.staff,
                month=self.instance.date.month,
                year=self.instance.date.year,
                status=Payroll.Status.FINALIZED,
            ).exists():
                raise serializers.ValidationError({
                    "non_field_errors": [
                        f"Attendance for {self.instance.date.strftime('%B %Y')} is locked. Payroll has already been finalized."
                    ]
                })

        if staff and target_date:
            if Payroll.objects.filter(
                staff=staff,
                month=target_date.month,
                year=target_date.year,
                status=Payroll.Status.FINALIZED,
            ).exists():
                raise serializers.ValidationError({
                    "non_field_errors": [
                        f"Attendance for {target_date.strftime('%B %Y')} is locked. Payroll has already been finalized."
                    ]
                })

            duplicate_qs = Attendance.objects.filter(staff=staff, date=target_date)
            if self.instance is not None:
                duplicate_qs = duplicate_qs.exclude(pk=self.instance.pk)
            if duplicate_qs.exists():
                raise serializers.ValidationError({
                    "non_field_errors": [
                        f"Attendance for {staff.full_name} ({staff.employee_code}) on {target_date} already exists."
                    ]
                })

        return attrs

    def create(self, validated_data):
        try:
            return AttendanceService.create_attendance(
                staff=validated_data['staff'],
                target_date=validated_data['date'],
                status_val=validated_data.get('status', Attendance.Status.PRESENT),
                overtime_hours=validated_data.get('overtime_hours', Decimal('0.00')),
                overtime_payment_amount=validated_data.get('overtime_payment_amount', Decimal('0.00')),
                remarks=validated_data.get('remarks', ''),
            )
        except DjangoValidationError as exc:
            raise serializers.ValidationError(exc.messages)

    def update(self, instance, validated_data):
        try:
            return AttendanceService.update_attendance(
                instance,
                staff=validated_data.get('staff'),
                target_date=validated_data.get('date'),
                status_val=validated_data.get('status'),
                overtime_hours=validated_data.get('overtime_hours'),
                overtime_payment_amount=validated_data.get('overtime_payment_amount'),
                remarks=validated_data.get('remarks'),
            )
        except DjangoValidationError as exc:
            raise serializers.ValidationError(exc.messages)


class BulkAttendanceItemSerializer(serializers.Serializer):
    staff_id = serializers.IntegerField()
    status = serializers.ChoiceField(choices=Attendance.Status.choices, default=Attendance.Status.PRESENT)
    overtime_hours = serializers.DecimalField(max_digits=4, decimal_places=2, required=False, allow_null=True)
    overtime_payment_amount = serializers.DecimalField(max_digits=12, decimal_places=2, required=False, allow_null=True)
    remarks = serializers.CharField(max_length=255, required=False, allow_blank=True, default='')

    def validate_overtime_hours(self, value):
        if value is not None and (value < Decimal('0') or value > Decimal('12')):
            raise serializers.ValidationError("Overtime hours must be between 0.00 and 12.00.")
        return value

    def validate_overtime_payment_amount(self, value):
        if value is not None and value < Decimal('0'):
            raise serializers.ValidationError("Overtime payment amount cannot be negative.")
        return value


class BulkAttendanceSubmissionSerializer(serializers.Serializer):
    operation_id = serializers.CharField(max_length=64, required=False, allow_blank=False)
    payload_version = serializers.IntegerField(min_value=1, required=False, default=1)
    date = serializers.DateField()
    attendances = BulkAttendanceItemSerializer(many=True)

    def validate_attendances(self, items):
        staff_ids = [item['staff_id'] for item in items]
        if len(staff_ids) != len(set(staff_ids)):
            raise serializers.ValidationError("Duplicate staff entries are not allowed in a single bulk submission.")
        existing_ids = set(Staff.objects.filter(id__in=staff_ids).values_list('id', flat=True))
        missing_ids = [sid for sid in staff_ids if sid not in existing_ids]
        if missing_ids:
            raise serializers.ValidationError(f"Unknown staff IDs: {', '.join(map(str, missing_ids))}.")
        return items

    def validate(self, attrs):
        request = self.context.get('request')
        user = getattr(request, 'user', None)
        if request is not None and not _is_manager_or_admin(user):
            raw_items = self.initial_data.get('attendances', []) if isinstance(self.initial_data, dict) else []
            target_date = attrs.get('date')
            existing_map = {}
            if target_date is not None:
                existing_map = {
                    a.staff_id: a
                    for a in Attendance.objects.filter(
                        date=target_date,
                        staff_id__in=[i['staff_id'] for i in attrs.get('attendances', [])],
                    )
                }

            for raw_item, parsed_item in zip(raw_items, attrs.get('attendances', [])):
                if not isinstance(raw_item, dict):
                    continue
                if 'overtime_payment_amount' in raw_item:
                    raise PermissionDenied("Only Admins and Managers can submit or edit overtime payment.")
                if 'overtime_hours' in raw_item and parsed_item.get('overtime_hours') is not None:
                    existing = existing_map.get(parsed_item['staff_id'])
                    if existing is None:
                        if parsed_item['overtime_hours'] != Decimal('0.00'):
                            raise PermissionDenied("Only Admins and Managers can submit or edit overtime hours.")
                    elif parsed_item['overtime_hours'] != existing.overtime_hours:
                        raise PermissionDenied("Only Admins and Managers can edit overtime hours.")

        return attrs
