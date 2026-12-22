from rest_framework import viewsets, status
from rest_framework.decorators import action
from rest_framework.response import Response
from django.db.models import Q
from django.db.models.deletion import ProtectedError
from apps.core.permissions import (
    IsAdminRole,
    IsManagerOrAdmin,
    IsUserRoleOrAbove,
    get_linked_staff,
    is_admin_user,
    is_manager_or_admin,
)
from .models import Staff
from .serializers import (
    StaffListSerializer,
    StaffDetailSerializer,
    StaffCreateUpdateSerializer,
)


class StaffViewSet(viewsets.ModelViewSet):
    """
    Staff CRUD and Self-Service ViewSet.
    - Admin & Manager: View, create, update, activate, deactivate, delete staff (and link/unlink USER accounts).
    - USER role: Strictly scoped to own linked Staff record (`list`, `retrieve` for own ID, and `/api/staff/me/`).
    """
    queryset = (
        Staff.objects.select_related('user', 'department', 'shift')
        .prefetch_related('salary_history__changed_by')
        .all()
        .order_by('employee_code')
    )

    def get_serializer_class(self):
        if self.action in ['create', 'update', 'partial_update']:
            return StaffCreateUpdateSerializer
        if self.action in ['retrieve', 'me']:
            return StaffDetailSerializer
        return StaffListSerializer

    def get_permissions(self):
        if self.action in ['list', 'retrieve', 'me']:
            return [IsUserRoleOrAbove()]
        if self.action in ['create', 'update', 'partial_update', 'destroy', 'deactivate', 'activate']:
            return [IsManagerOrAdmin()]
        return [IsAdminRole()]

    def get_queryset(self):
        qs = super().get_queryset()
        user = getattr(self.request, 'user', None)

        if not is_manager_or_admin(user):
            if user and user.is_authenticated:
                qs = qs.filter(user_id=user.id)
            else:
                return qs.none()
        elif not is_admin_user(user):
            # Only Admin can view or manage Manager-as-Staff records and the Manager department
            qs = qs.exclude(user__role='MANAGER').exclude(department__name__iexact='Manager')

        search = self.request.query_params.get('search', '').strip()
        if search:
            qs = qs.filter(
                Q(full_name__icontains=search) |
                Q(employee_code__icontains=search) |
                Q(phone__icontains=search) |
                Q(designation__icontains=search)
            )

        department_id = self.request.query_params.get('department')
        if department_id:
            qs = qs.filter(department_id=department_id)

        shift_id = self.request.query_params.get('shift')
        if shift_id:
            qs = qs.filter(shift_id=shift_id)

        status_param = self.request.query_params.get('status')
        if status_param:
            qs = qs.filter(status=status_param.upper())

        return qs

    @action(detail=False, methods=['get'], permission_classes=[IsUserRoleOrAbove])
    def me(self, request):
        """
        Returns the authenticated user's own linked Staff profile.
        """
        staff = get_linked_staff(request.user)
        return Response(StaffDetailSerializer(staff, context={'request': request}).data)

    def destroy(self, request, *args, **kwargs):
        try:
            return super().destroy(request, *args, **kwargs)
        except ProtectedError:
            return Response({
                "success": False,
                "message": "Cannot delete staff with historical attendance, advance, or payroll records. Please deactivate instead.",
                "errors": {"detail": "Protected foreign key relation exists."}
            }, status=status.HTTP_400_BAD_REQUEST)

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def deactivate(self, request, pk=None):
        staff = self.get_object()
        staff.status = Staff.Status.INACTIVE
        staff.save(update_fields=['status', 'updated_at'])
        return Response({
            "success": True,
            "message": f"Staff {staff.full_name} ({staff.employee_code}) deactivated successfully.",
            "data": StaffDetailSerializer(staff, context={'request': request}).data
        })

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def activate(self, request, pk=None):
        staff = self.get_object()
        staff.status = Staff.Status.ACTIVE
        staff.save(update_fields=['status', 'updated_at'])
        return Response({
            "success": True,
            "message": f"Staff {staff.full_name} ({staff.employee_code}) activated successfully.",
            "data": StaffDetailSerializer(staff, context={'request': request}).data
        })
