from rest_framework import viewsets, permissions, status
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError as DRFValidationError
from rest_framework.response import Response
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction
from django.db.models import Sum
from django.utils import timezone
from datetime import datetime
from decimal import Decimal

from apps.core.permissions import (
    IsManagerOrAdmin,
    IsUserRoleOrAbove,
    get_linked_staff,
    is_admin_user,
    is_manager_or_admin,
)
from apps.payroll.models import Payroll
from apps.staff.models import Staff
from .models import Attendance, AttendanceSyncOperation
from .services import AttendanceService
from .serializers import (
    AttendanceSerializer,
    AttendanceCreateUpdateSerializer,
    BulkAttendanceSubmissionSerializer
)


class AttendanceViewSet(viewsets.ModelViewSet):
    """
    Attendance CRUD and Self-Service ViewSet.
    - Admin & Manager: Full attendance management, daily roster, bulk marking, summary.
    - USER role: Strictly read-only access to own attendance records via list/retrieve or `/api/attendance/me/`.
    """
    queryset = Attendance.objects.select_related('staff', 'staff__department').all().order_by('-date', 'staff__employee_code')

    def get_permissions(self):
        if self.action in ['list', 'retrieve', 'me']:
            return [IsUserRoleOrAbove()]
        return [IsManagerOrAdmin()]

    def get_serializer_context(self):
        ctx = super().get_serializer_context()
        if self.action in ['list', 'retrieve', 'me']:
            finalized_keys = set(
                Payroll.objects.filter(status=Payroll.Status.FINALIZED)
                .values_list('staff_id', 'month', 'year')
            )
            ctx['finalized_keys'] = finalized_keys
        return ctx

    def get_serializer_class(self):
        if self.action in ['create', 'update', 'partial_update']:
            return AttendanceCreateUpdateSerializer
        return AttendanceSerializer

    def _apply_filters(self, qs, include_org_filters: bool, allow_staff_filter: bool = True):
        date_param = self.request.query_params.get('date')
        if date_param:
            qs = qs.filter(date=date_param)

        month_param = self.request.query_params.get('month')
        if month_param:
            qs = qs.filter(date__month=month_param)

        year_param = self.request.query_params.get('year')
        if year_param:
            qs = qs.filter(date__year=year_param)

        if allow_staff_filter:
            staff_id = self.request.query_params.get('staff')
            if staff_id:
                qs = qs.filter(staff_id=staff_id)

        if include_org_filters:
            dept_id = self.request.query_params.get('department')
            if dept_id:
                qs = qs.filter(staff__department_id=dept_id)

        status_param = self.request.query_params.get('status')
        if status_param:
            qs = qs.filter(status=status_param.upper())

        return qs

    def get_queryset(self):
        qs = super().get_queryset()
        user = getattr(self.request, 'user', None)
        can_manage = is_manager_or_admin(user)
        if not can_manage:
            if user and user.is_authenticated:
                qs = qs.filter(staff__user_id=user.id)
            else:
                return qs.none()
        elif not is_admin_user(user):
            qs = qs.exclude(staff__user__role='MANAGER').exclude(
                staff__department__name__iexact='Manager'
            )
        return self._apply_filters(qs, include_org_filters=can_manage, allow_staff_filter=True)

    @action(detail=False, methods=['get'], permission_classes=[IsUserRoleOrAbove])
    def me(self, request):
        """
        Returns strictly the authenticated user's own attendance history.
        """
        staff = get_linked_staff(request.user)
        qs = self._apply_filters(
            Attendance.objects.select_related('staff', 'staff__department')
            .filter(staff=staff)
            .order_by('-date'),
            include_org_filters=False,
            allow_staff_filter=False,
        )
        page = self.paginate_queryset(qs)
        if page is not None:
            serializer = AttendanceSerializer(
                page, many=True, context=self.get_serializer_context()
            )
            return self.get_paginated_response(serializer.data)
        serializer = AttendanceSerializer(
            qs, many=True, context=self.get_serializer_context()
        )
        return Response(serializer.data)

    @action(detail=False, methods=['get'])
    def summary(self, request):
        """
        Returns attendance summary metrics for a given date (default: today).
        """
        date_str = request.query_params.get('date')
        if date_str:
            try:
                target_date = datetime.strptime(date_str, '%Y-%m-%d').date()
            except ValueError:
                return Response({"detail": "Invalid date format. Use YYYY-MM-DD."}, status=status.HTTP_400_BAD_REQUEST)
        else:
            target_date = timezone.localdate()

        staff_qs = Staff.objects.filter(status=Staff.Status.ACTIVE)
        records = Attendance.objects.filter(date=target_date)
        if not is_admin_user(request.user):
            staff_qs = staff_qs.exclude(user__role='MANAGER').exclude(department__name__iexact='Manager')
            records = records.exclude(staff__user__role='MANAGER').exclude(staff__department__name__iexact='Manager')
        total_active_staff = staff_qs.count()

        present_count = records.filter(status=Attendance.Status.PRESENT).count()
        half_day_count = records.filter(status=Attendance.Status.HALF_DAY).count()
        absent_count = records.filter(status=Attendance.Status.ABSENT).count()
        leave_count = records.filter(status=Attendance.Status.LEAVE).count()
        total_ot_hours = records.aggregate(total_ot=Sum('overtime_hours'))['total_ot'] or Decimal('0.00')

        unmarked_count = max(0, total_active_staff - records.count())

        return Response({
            "date": target_date.strftime('%Y-%m-%d'),
            "total_active_staff": total_active_staff,
            "present_count": present_count,
            "half_day_count": half_day_count,
            "absent_count": absent_count,
            "leave_count": leave_count,
            "unmarked_count": unmarked_count,
            "total_overtime_hours": float(total_ot_hours),
        })

    @action(detail=False, methods=['get'])
    def daily_roster(self, request):
        """
        Returns all active staff alongside their attendance status for a target date.
        Perfect for the mobile Daily Attendance Sheet.
        """
        date_str = request.query_params.get('date')
        if date_str:
            try:
                target_date = datetime.strptime(date_str, '%Y-%m-%d').date()
            except ValueError:
                return Response({"detail": "Invalid date format. Use YYYY-MM-DD."}, status=status.HTTP_400_BAD_REQUEST)
        else:
            target_date = timezone.localdate()

        dept_id = request.query_params.get('department')
        staff_qs = Staff.objects.filter(status=Staff.Status.ACTIVE).select_related('department', 'shift')
        if not is_admin_user(request.user):
            staff_qs = staff_qs.exclude(user__role='MANAGER').exclude(department__name__iexact='Manager')
        if dept_id:
            staff_qs = staff_qs.filter(department_id=dept_id)

        attendances = {
            att.staff_id: att 
            for att in Attendance.objects.filter(date=target_date)
        }
        finalized_staff_ids = set(
            Payroll.objects.filter(
                month=target_date.month,
                year=target_date.year,
                status=Payroll.Status.FINALIZED,
            ).values_list('staff_id', flat=True)
        )

        roster_data = []
        for member in staff_qs:
            att = attendances.get(member.id)
            item = {
                "staff_id": member.id,
                "employee_code": member.employee_code,
                "full_name": member.full_name,
                "department_id": member.department_id,
                "department_name": member.department.name,
                "shift_name": member.shift.name if member.shift else 'None',
                "is_marked": att is not None,
                "is_payroll_finalized": member.id in finalized_staff_ids,
                "attendance_id": att.id if att else None,
                "status": att.status if att else None,
                "overtime_hours": str(att.overtime_hours) if att else "0.00",
                "overtime_payment_amount": str(att.overtime_payment_amount) if att else "0.00",
                "remarks": att.remarks if att else "",
            }
            roster_data.append(item)

        return Response({
            "date": target_date.strftime('%Y-%m-%d'),
            "total_members": len(roster_data),
            "roster": roster_data
        })

    def _extract_idempotency(self, request):
        op_id = request.headers.get('Idempotency-Key') or request.data.get('operation_id')
        if isinstance(op_id, str):
            op_id = op_id.strip() or None
        else:
            op_id = None
        raw_version = request.data.get('payload_version', 1)
        try:
            payload_version = max(1, int(raw_version))
        except (TypeError, ValueError):
            payload_version = 1
        return op_id, payload_version

    def create(self, request, *args, **kwargs):
        operation_id, payload_version = self._extract_idempotency(request)
        if not operation_id:
            return super().create(request, *args, **kwargs)

        canonical_payload = {
            k: v for k, v in request.data.items() if k not in ('operation_id', 'payload_version')
        }
        payload_hash = AttendanceService.compute_payload_hash(canonical_payload)

        with transaction.atomic():
            replay, is_conflict = AttendanceService.get_idempotent_replay(
                operation_id=operation_id,
                endpoint=AttendanceSyncOperation.Endpoint.CREATE,
                payload_hash=payload_hash,
            )
            if is_conflict:
                return Response(
                    {
                        "success": False,
                        "message": "Idempotency key was already used with a different attendance payload.",
                        "errors": {"operation_id": ["Idempotency payload mismatch."]},
                    },
                    status=status.HTTP_409_CONFLICT,
                )
            if replay is not None:
                replay_body = dict(replay.response_body)
                return Response(
                    {
                        "success": True,
                        "message": "Attendance request already processed (idempotent replay).",
                        "idempotent_replay": True,
                        "data": replay_body,
                    },
                    status=replay.response_status,
                )

            response = super().create(request, *args, **kwargs)
            business_key = f"{response.data.get('staff')}:{response.data.get('date')}"
            AttendanceService.record_idempotent_operation(
                operation_id=operation_id,
                payload_version=payload_version,
                endpoint=AttendanceSyncOperation.Endpoint.CREATE,
                business_key=business_key,
                payload_hash=payload_hash,
                response_status=response.status_code,
                response_body=dict(response.data),
            )
            return response

    def update(self, request, *args, **kwargs):
        return super().update(request, *args, **kwargs)

    def perform_destroy(self, instance):
        try:
            AttendanceService.delete_attendance(instance)
        except DjangoValidationError as exc:
            raise DRFValidationError({"detail": exc.messages[0] if exc.messages else str(exc)})

    @action(detail=False, methods=['post'])
    def bulk_mark(self, request):
        """
        Marks or updates attendance for multiple employees atomically for a date.
        Supports idempotent operation_id / Idempotency-Key replays.
        """
        serializer = BulkAttendanceSubmissionSerializer(
            data=request.data,
            context={'request': request},
        )
        serializer.is_valid(raise_exception=True)

        target_date = serializer.validated_data['date']
        items = serializer.validated_data['attendances']
        header_op_id, header_version = self._extract_idempotency(request)
        operation_id = serializer.validated_data.get('operation_id') or header_op_id
        payload_version = serializer.validated_data.get('payload_version') or header_version

        if operation_id:
            canonical_items = []
            for item in sorted(items, key=lambda x: x['staff_id']):
                entry = {
                    'staff_id': item['staff_id'],
                    'status': item['status'],
                    'remarks': item.get('remarks', '') or '',
                }
                if 'overtime_hours' in item and item['overtime_hours'] is not None:
                    entry['overtime_hours'] = str(item['overtime_hours'])
                if 'overtime_payment_amount' in item and item['overtime_payment_amount'] is not None:
                    entry['overtime_payment_amount'] = str(item['overtime_payment_amount'])
                canonical_items.append(entry)

            canonical_payload = {
                'date': target_date.strftime('%Y-%m-%d'),
                'attendances': canonical_items,
            }
            payload_hash = AttendanceService.compute_payload_hash(canonical_payload)
            staff_part = ','.join(str(x['staff_id']) for x in sorted(items, key=lambda i: i['staff_id']))
            business_key = f"bulk:{target_date.strftime('%Y-%m-%d')}:{staff_part}"[:128]

            with transaction.atomic():
                replay, is_conflict = AttendanceService.get_idempotent_replay(
                    operation_id=operation_id,
                    endpoint=AttendanceSyncOperation.Endpoint.BULK_MARK,
                    payload_hash=payload_hash,
                )
                if is_conflict:
                    return Response(
                        {
                            "success": False,
                            "message": "Idempotency key was already used with a different bulk attendance payload.",
                            "errors": {"operation_id": ["Idempotency payload mismatch."]},
                        },
                        status=status.HTTP_409_CONFLICT,
                    )
                if replay is not None:
                    replay_body = dict(replay.response_body)
                    replay_body['idempotent_replay'] = True
                    return Response(replay_body, status=replay.response_status)

                try:
                    saved_count = AttendanceService.bulk_mark_attendance(
                        target_date=target_date,
                        items=items,
                    )
                except DjangoValidationError as exc:
                    raise DRFValidationError({"detail": exc.messages[0] if exc.messages else str(exc)})

                response_payload = {
                    "success": True,
                    "message": f"Successfully recorded attendance for {saved_count} staff members on {target_date}.",
                    "date": target_date.strftime('%Y-%m-%d'),
                    "saved_count": saved_count,
                    "operation_id": operation_id,
                }
                AttendanceService.record_idempotent_operation(
                    operation_id=operation_id,
                    payload_version=payload_version,
                    endpoint=AttendanceSyncOperation.Endpoint.BULK_MARK,
                    business_key=business_key,
                    payload_hash=payload_hash,
                    response_status=status.HTTP_200_OK,
                    response_body=response_payload,
                )
                return Response(response_payload)

        try:
            saved_count = AttendanceService.bulk_mark_attendance(
                target_date=target_date,
                items=items,
            )
        except DjangoValidationError as exc:
            raise DRFValidationError({"detail": exc.messages[0] if exc.messages else str(exc)})

        return Response({
            "success": True,
            "message": f"Successfully recorded attendance for {saved_count} staff members on {target_date}.",
            "date": target_date.strftime('%Y-%m-%d'),
            "saved_count": saved_count
        })
