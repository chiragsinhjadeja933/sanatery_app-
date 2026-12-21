from rest_framework.exceptions import PermissionDenied
from rest_framework.permissions import BasePermission


def is_manager_or_admin(user) -> bool:
    return bool(
        user
        and user.is_authenticated
        and (user.role in ['ADMIN', 'MANAGER'] or user.is_superuser)
    )


def get_linked_staff(user):
    from apps.staff.models import Staff

    if not user or not user.is_authenticated:
        raise PermissionDenied("Authentication required.")
    staff = Staff.objects.select_related('department', 'shift').filter(user_id=user.id).first()
    if staff is None:
        raise PermissionDenied(
            "Your user account is not linked to an employee profile. Please contact an Administrator."
        )
    return staff


class IsAdminRole(BasePermission):
    """
    Allows access only to Admin role users.
    """
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and (request.user.role == 'ADMIN' or request.user.is_superuser)
        )


class IsManagerOrAdmin(BasePermission):
    """
    Allows access to Manager and Admin role users.
    """
    def has_permission(self, request, view):
        return is_manager_or_admin(request.user)


class IsUserRole(BasePermission):
    """
    Allows access only to standard self-service USER role accounts.
    """
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and request.user.role == 'USER'
        )


class IsUserRoleOrAbove(BasePermission):
    """
    Allows access to USER, MANAGER, and ADMIN roles.
    """
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and (request.user.role in ['ADMIN', 'MANAGER', 'USER'] or request.user.is_superuser)
        )
