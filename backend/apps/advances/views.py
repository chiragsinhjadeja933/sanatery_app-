from rest_framework import viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response
from apps.core.permissions import (
    IsManagerOrAdmin,
    IsUserRoleOrAbove,
    get_linked_staff,
    is_admin_user,
    is_manager_or_admin,
)
from .models import AdvanceSalary
from .serializers import (
    AdvanceSalarySerializer,
    AdvanceSalaryCreateUpdateSerializer,
)


class AdvanceSalaryViewSet(viewsets.ModelViewSet):
    """
    Advance Salary CRUD and Self-Service ViewSet.
    - Managers and Admins can create, manage, and view all advance records.
    - USER role can view only their own advances via list/retrieve or `/api/advances/me/`.
    """
    queryset = AdvanceSalary.objects.select_related('staff', 'staff__department').all().order_by('-date')

    def get_permissions(self):
        if self.action in ['list', 'retrieve', 'me']:
            return [IsUserRoleOrAbove()]
        return [IsManagerOrAdmin()]

    def get_serializer_class(self):
        if self.action in ['create', 'update', 'partial_update']:
            return AdvanceSalaryCreateUpdateSerializer
        return AdvanceSalarySerializer

    def _apply_filters(self, qs, allow_staff_filter: bool = True):
        if allow_staff_filter:
            staff_id = self.request.query_params.get('staff')
            if staff_id:
                qs = qs.filter(staff_id=staff_id)

        month = self.request.query_params.get('month')
        if month:
            qs = qs.filter(date__month=month)

        year = self.request.query_params.get('year')
        if year:
            qs = qs.filter(date__year=year)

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
        return self._apply_filters(qs, allow_staff_filter=True)

    @action(detail=False, methods=['get'], permission_classes=[IsUserRoleOrAbove])
    def me(self, request):
        """
        Returns strictly the authenticated user's own salary advances.
        """
        staff = get_linked_staff(request.user)
        qs = self._apply_filters(
            AdvanceSalary.objects.select_related('staff', 'staff__department')
            .filter(staff=staff)
            .order_by('-date'),
            allow_staff_filter=False,
        )
        page = self.paginate_queryset(qs)
        if page is not None:
            serializer = AdvanceSalarySerializer(page, many=True)
            return self.get_paginated_response(serializer.data)
        serializer = AdvanceSalarySerializer(qs, many=True)
        return Response(serializer.data)

    def update(self, request, *args, **kwargs):
        instance = self.get_object()
        if instance.status == AdvanceSalary.Status.DEDUCTED:
            raise ValidationError("This advance salary has already been deducted in payroll and cannot be edited.")
        return super().update(request, *args, **kwargs)

    def destroy(self, request, *args, **kwargs):
        instance = self.get_object()
        if instance.status == AdvanceSalary.Status.DEDUCTED:
            raise ValidationError("This advance salary has already been deducted in payroll and cannot be deleted.")
        return super().destroy(request, *args, **kwargs)
