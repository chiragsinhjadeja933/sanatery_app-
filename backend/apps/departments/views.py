from rest_framework import viewsets
from apps.core.permissions import IsManagerOrAdmin, IsUserRoleOrAbove, is_admin_user
from .models import Department
from .serializers import DepartmentSerializer

class DepartmentViewSet(viewsets.ModelViewSet):
    """
    Department CRUD ViewSet.
    - All operational active users can list/retrieve departments.
    - ADMIN and MANAGER can create, update, or delete departments.
    """
    queryset = Department.objects.all().order_by('name')
    serializer_class = DepartmentSerializer

    def get_permissions(self):
        if self.action in ['list', 'retrieve']:
            return [IsUserRoleOrAbove()]
        return [IsManagerOrAdmin()]

    def get_queryset(self):
        qs = super().get_queryset()
        user = getattr(self.request, 'user', None)
        if not is_admin_user(user):
            qs = qs.exclude(name__iexact='Manager')
        status_param = self.request.query_params.get('is_active')
        if status_param is not None:
            is_active = status_param.lower() in ['true', '1']
            qs = qs.filter(is_active=is_active)
        return qs
