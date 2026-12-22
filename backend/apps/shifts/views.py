from rest_framework import viewsets
from apps.core.permissions import IsManagerOrAdmin, IsUserRoleOrAbove
from .models import Shift
from .serializers import ShiftSerializer

class ShiftViewSet(viewsets.ModelViewSet):
    """
    Shift CRUD ViewSet.
    - All operational active users can list/retrieve shifts.
    - ADMIN and MANAGER can create, update, or delete shifts.
    """
    queryset = Shift.objects.all().order_by('start_time')
    serializer_class = ShiftSerializer

    def get_permissions(self):
        if self.action in ['list', 'retrieve']:
            return [IsUserRoleOrAbove()]
        return [IsManagerOrAdmin()]

    def get_queryset(self):
        qs = super().get_queryset()
        status_param = self.request.query_params.get('is_active')
        if status_param is not None:
            is_active = status_param.lower() in ['true', '1']
            qs = qs.filter(is_active=is_active)
        return qs
