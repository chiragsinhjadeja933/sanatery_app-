from django.core.exceptions import ValidationError as DjangoValidationError
from rest_framework import viewsets, permissions, status
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError as DRFValidationError
from rest_framework.response import Response
from django.db.models import Sum
from django.utils import timezone
from apps.core.permissions import (
    IsAdminRole,
    IsManagerOrAdmin,
    IsUserRoleOrAbove,
    get_linked_staff,
    is_admin_user,
    is_manager_or_admin,
)
from .models import Payroll
from .services import PayrollCalculator
from .serializers import (
    PayrollListSerializer,
    PayrollDetailSerializer,
    PayrollGenerateRequestSerializer
)

class PayrollViewSet(viewsets.ReadOnlyModelViewSet):
    """
    Payroll ViewSet.
    - Admins and Managers can view all payroll lists, payslip details, and summaries.
    - USER role can view only their own payslips via list/retrieve or `/api/payroll/me/`.
    - Admins can generate and finalize monthly payrolls.
    """
    queryset = Payroll.objects.select_related('staff', 'staff__department', 'staff__shift').all().order_by('-year', '-month', 'staff__employee_code')

    def get_permissions(self):
        if self.action in ['list', 'retrieve', 'me']:
            return [IsUserRoleOrAbove()]
        if self.action == 'summary':
            return [IsManagerOrAdmin()]
        return [IsAdminRole()]

    def get_serializer_class(self):
        if self.action == 'retrieve':
            return PayrollDetailSerializer
        return PayrollListSerializer

    def _apply_filters(self, qs, include_org_filters: bool, allow_staff_filter: bool = True):
        month = self.request.query_params.get('month')
        if month:
            qs = qs.filter(month=month)

        year = self.request.query_params.get('year')
        if year:
            qs = qs.filter(year=year)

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
        Returns strictly the authenticated user's own payroll records/payslips.
        """
        staff = get_linked_staff(request.user)
        qs = self._apply_filters(
            Payroll.objects.select_related('staff', 'staff__department', 'staff__shift')
            .filter(staff=staff)
            .order_by('-year', '-month'),
            include_org_filters=False,
            allow_staff_filter=False,
        )
        page = self.paginate_queryset(qs)
        if page is not None:
            return self.get_paginated_response(PayrollListSerializer(page, many=True).data)
        return Response(PayrollListSerializer(qs, many=True).data)

    @action(detail=False, methods=['post'], permission_classes=[IsAdminRole])
    def generate(self, request):
        """
        Generates or recalculates draft monthly payrolls for staff.
        """
        serializer = PayrollGenerateRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        month = serializer.validated_data['month']
        year = serializer.validated_data['year']
        dept_id = serializer.validated_data.get('department_id')

        generated, skipped = PayrollCalculator.generate_monthly_payroll(
            month=month,
            year=year,
            department_id=dept_id
        )

        message = f"Successfully generated/updated {len(generated)} payroll records for {month:02d}/{year}."
        if skipped:
            message += f" {len(skipped)} finalized records were protected and skipped."

        return Response({
            "success": True,
            "message": message,
            "generated_count": len(generated),
            "skipped_count": len(skipped),
            "skipped_employees": skipped,
            "data": PayrollListSerializer(generated, many=True).data
        })

    @action(detail=True, methods=['post'], permission_classes=[IsAdminRole])
    def finalize(self, request, pk=None):
        """
        Finalizes an individual payroll record.
        """
        payroll = self.get_object()
        if payroll.is_finalized:
            return Response({
                "success": False,
                "message": "This payroll record is already finalized.",
                "data": PayrollDetailSerializer(payroll).data
            }, status=status.HTTP_400_BAD_REQUEST)

        try:
            finalized_payroll = PayrollCalculator.finalize_payroll_record(payroll)
        except DjangoValidationError as exc:
            raise DRFValidationError({"detail": exc.messages[0] if exc.messages else str(exc)})
        return Response({
            "success": True,
            "message": f"Payroll for {payroll.staff.full_name} for {payroll.month:02d}/{payroll.year} finalized successfully.",
            "data": PayrollDetailSerializer(finalized_payroll).data
        })

    @action(detail=False, methods=['post'], permission_classes=[IsAdminRole])
    def finalize_all(self, request):
        """
        Bulk finalizes all DRAFT payrolls for a given month and year atomically.
        """
        serializer = PayrollGenerateRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        month = serializer.validated_data['month']
        year = serializer.validated_data['year']
        dept_id = serializer.validated_data.get('department_id')

        try:
            count = PayrollCalculator.finalize_monthly_payroll(
                month=month,
                year=year,
                department_id=dept_id,
            )
        except DjangoValidationError as exc:
            raise DRFValidationError({"detail": exc.messages[0] if exc.messages else str(exc)})

        return Response({
            "success": True,
            "message": f"Finalized {count} payroll records for {month:02d}/{year}.",
            "finalized_count": count
        })

    @action(detail=False, methods=['get'], permission_classes=[IsManagerOrAdmin])
    def summary(self, request):
        """
        Aggregated monthly payroll totals and status distribution.
        """
        now = timezone.localdate()
        month = request.query_params.get('month', now.month)
        year = request.query_params.get('year', now.year)

        payrolls = Payroll.objects.filter(month=month, year=year)
        if not is_admin_user(request.user):
            payrolls = payrolls.exclude(staff__user__role='MANAGER').exclude(
                staff__department__name__iexact='Manager'
            )

        total_net = payrolls.aggregate(total=Sum('net_salary'))['total'] or 0.00
        total_gross = payrolls.aggregate(total=Sum('gross_salary'))['total'] or 0.00
        total_advances = payrolls.aggregate(total=Sum('advance_deduction'))['total'] or 0.00
        total_ot_amount = payrolls.aggregate(total=Sum('overtime_amount'))['total'] or 0.00

        draft_count = payrolls.filter(status=Payroll.Status.DRAFT).count()
        finalized_count = payrolls.filter(status=Payroll.Status.FINALIZED).count()

        return Response({
            "month": int(month),
            "year": int(year),
            "total_records": payrolls.count(),
            "draft_count": draft_count,
            "finalized_count": finalized_count,
            "total_net_salary": float(total_net),
            "total_gross_salary": float(total_gross),
            "total_advance_deductions": float(total_advances),
            "total_overtime_amount": float(total_ot_amount),
        })
