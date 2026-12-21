from rest_framework.permissions import BasePermission


def _is_operational_user(user) -> bool:
    if not user or not user.is_authenticated:
        return False
    if not getattr(user, 'is_active', False):
        return False
    account_status = getattr(user, 'account_status', 'ACTIVE')
    return account_status == 'ACTIVE'


class IsAdminRole(BasePermission):
    """
    Allows access only to active Admin users.
    """

    def has_permission(self, request, view):
        return bool(
            _is_operational_user(request.user)
            and (request.user.role == 'ADMIN' or request.user.is_superuser)
        )


class IsManagerOrAdmin(BasePermission):
    """
    Allows access to active Managers and Admins.
    """

    def has_permission(self, request, view):
        return bool(
            _is_operational_user(request.user)
            and (request.user.role in ['ADMIN', 'MANAGER'] or request.user.is_superuser)
        )


class IsSupervisorOrAbove(BasePermission):
    """
    Allows access to active Supervisors, Managers, and Admins.
    """

    def has_permission(self, request, view):
        return bool(
            _is_operational_user(request.user)
            and (request.user.role in ['ADMIN', 'MANAGER', 'SUPERVISOR'] or request.user.is_superuser)
        )
