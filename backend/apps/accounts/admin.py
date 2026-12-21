from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from .models import EmailOTP, Notification, RegistrationRequest, User, UserProvisioningOperation


@admin.register(User)
class UserAdmin(BaseUserAdmin):
    list_display = (
        'display_name',
        'email',
        'phone',
        'role',
        'account_status',
        'must_change_password',
        'is_active',
        'date_joined',
    )
    list_filter = ('role', 'account_status', 'must_change_password', 'is_active')
    search_fields = ('username', 'email', 'full_name', 'phone', 'firebase_uid')
    readonly_fields = (
        'firebase_uid',
        'approved_by',
        'approved_at',
        'rejected_by',
        'rejected_at',
        'password_changed_at',
        'date_joined',
        'updated_at',
    )


@admin.register(RegistrationRequest)
class RegistrationRequestAdmin(admin.ModelAdmin):
    list_display = ('full_name', 'email', 'phone', 'status', 'reviewed_by', 'reviewed_at', 'created_at')
    list_filter = ('status',)
    search_fields = ('full_name', 'email', 'phone', 'approved_employee_code')


@admin.register(Notification)
class NotificationAdmin(admin.ModelAdmin):
    list_display = ('recipient', 'notification_type', 'title', 'is_read', 'created_at')
    list_filter = ('notification_type', 'is_read')
    search_fields = ('recipient__email', 'title', 'message')


@admin.register(UserProvisioningOperation)
class UserProvisioningOperationAdmin(admin.ModelAdmin):
    list_display = ('operation_id', 'email', 'employee_code', 'status', 'initiated_by', 'created_at')
    list_filter = ('status',)
    search_fields = ('operation_id', 'email', 'employee_code', 'firebase_uid')


@admin.register(EmailOTP)
class EmailOTPAdmin(admin.ModelAdmin):
    list_display = ('user', 'email', 'created_at', 'expires_at', 'attempts', 'is_used', 'is_invalidated')
    list_filter = ('is_used', 'is_invalidated')
    search_fields = ('email', 'user__username', 'user__full_name')
    readonly_fields = ('user', 'email', 'otp_hash', 'salt', 'created_at', 'expires_at', 'attempts', 'ip_address')

    def has_add_permission(self, request):
        return False
