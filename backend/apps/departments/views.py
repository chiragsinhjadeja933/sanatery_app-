from rest_framework import viewsets
from apps.core.permissions import IsAdminRole, IsUserRoleOrAbove
from .models import Department
from .serializers import DepartmentSerializer

class DepartmentViewSet(viewsets.ModelViewSet):
    """
    Department CRUD ViewSet.
    - All operational active users can list/retrieve departments.
    - Only ADMIN can create, update, or delete departments.
    """
    queryset = Department.objects.all().order_by('name')
    serializer_class = DepartmentSerializer

    def get_permissions(self):
        if self.action in ['list', 'retrieve']:
            return [IsUserRoleOrAbove()]
        return [IsAdminRole()]

    def get_queryset(self):
        qs = super().get_queryset()
        status_param = self.request.query_params.get('is_active')
        if status_param is not None:
            is_active = status_param.lower() in ['true', '1']
            qs = qs.filter(is_active=is_active)
        return qs
