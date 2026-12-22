from rest_framework.exceptions import PermissionDenied
from rest_framework.permissions import BasePermission


def _is_operational_user(user) -> bool:
    if not user or not user.is_authenticated:
        return False
    if not getattr(user, 'is_active', False):
        return False
    if getattr(user, 'must_change_password', False):
        return False
    account_status = getattr(user, 'account_status', 'ACTIVE')
    return account_status == 'ACTIVE'


is_operational_user = _is_operational_user


def is_admin_user(user) -> bool:
    return bool(
        _is_operational_user(user)
        and (user.role == 'ADMIN' or user.is_superuser)
    )


def is_manager_or_admin(user) -> bool:
    return bool(
        _is_operational_user(user)
        and (user.role in ['ADMIN', 'MANAGER'] or user.is_superuser)
    )


def is_manager_department_name(name: str | None) -> bool:
    return bool(name and name.strip().lower() == 'manager')


def is_manager_staff(staff) -> bool:
    """True when a Staff record represents a MANAGER (by linked user role or Manager department)."""
    if staff is None:
        return False
    linked_user = getattr(staff, 'user', None)
    if linked_user is not None and getattr(linked_user, 'role', None) == 'MANAGER':
        return True
    dept = getattr(staff, 'department', None)
    if dept is not None and is_manager_department_name(getattr(dept, 'name', None)):
        return True
    return False


def get_linked_staff(user):
    from apps.staff.models import Staff

    if not _is_operational_user(user):
        raise PermissionDenied('Active authenticated account required.')
    staff = Staff.objects.select_related('department', 'shift').filter(user_id=user.id).first()
    if staff is None:
        raise PermissionDenied(
            'Your user account is not linked to an employee profile. Please contact an Administrator.'
        )
    return staff


class IsAdminRole(BasePermission):
    """Allows access only to active Admin role users."""

    def has_permission(self, request, view):
        return bool(
            _is_operational_user(request.user)
            and (request.user.role == 'ADMIN' or request.user.is_superuser)
        )


class IsManagerOrAdmin(BasePermission):
    """Allows access to active Manager and Admin role users."""

    def has_permission(self, request, view):
        return is_manager_or_admin(request.user)


class IsUserRole(BasePermission):
    """Allows access only to active standard self-service USER role accounts."""

    def has_permission(self, request, view):
        return bool(
            _is_operational_user(request.user)
            and request.user.role == 'USER'
        )


class IsUserRoleOrAbove(BasePermission):
    """Allows access to active USER, MANAGER, and ADMIN roles."""

    def has_permission(self, request, view):
        return bool(
            _is_operational_user(request.user)
            and (request.user.role in ['ADMIN', 'MANAGER', 'USER'] or request.user.is_superuser)
        )


IsUserOrAbove = IsUserRoleOrAbove
