from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from .models import AuditLog, EmailOTP, Notification, RegistrationRequest, User, UserProvisioningOperation


@admin.register(User)
class UserAdmin(BaseUserAdmin):
    list_display = (
        'full_name',
        'email',
        'phone',
        'role',
        'email_verified',
        'phone_verified',
        'account_status',
        'is_active',
        'date_joined',
    )
    list_filter = ('role', 'account_status', 'email_verified', 'phone_verified', 'is_active')
    search_fields = ('username', 'email', 'full_name', 'phone', 'firebase_uid')
    readonly_fields = ('firebase_uid', 'email_verified_at', 'phone_verified_at', 'date_joined', 'updated_at')
    fieldsets = BaseUserAdmin.fieldsets + (
        (
            'Factory Role & Firebase Identity',
            {
                'fields': (
                    'full_name',
                    'role',
                    'phone',
                    'firebase_uid',
                    'account_status',
                    'email_verified',
                    'email_verified_at',
                    'phone_verified',
                    'phone_verified_at',
                    'updated_at',
                )
            },
        ),
    )
    add_fieldsets = BaseUserAdmin.add_fieldsets + (
        (
            'Factory Role & Info',
            {'fields': ('full_name', 'role', 'phone', 'account_status')},
        ),
    )


@admin.register(EmailOTP)
class EmailOTPAdmin(admin.ModelAdmin):
    list_display = ('user', 'email', 'created_at', 'expires_at', 'attempts', 'is_used', 'is_invalidated')
    list_filter = ('is_used', 'is_invalidated')
    search_fields = ('email', 'user__username', 'user__full_name')
    readonly_fields = ('user', 'email', 'otp_hash', 'salt', 'created_at', 'expires_at', 'attempts', 'ip_address')

    def has_add_permission(self, request):
        return False


@admin.register(AuditLog)
class AuditLogAdmin(admin.ModelAdmin):
    list_display = ('action', 'actor', 'target_user', 'ip_address', 'created_at')
    list_filter = ('action',)
    search_fields = ('actor__email', 'target_user__email', 'action')
    readonly_fields = ('actor', 'target_user', 'action', 'previous_value', 'new_value', 'ip_address', 'metadata', 'created_at')

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


@admin.register(RegistrationRequest)
class RegistrationRequestAdmin(admin.ModelAdmin):
    list_display = ('full_name', 'email', 'phone', 'status', 'approved_employee_code', 'reviewed_by', 'created_at')
    list_filter = ('status',)
    search_fields = ('full_name', 'email', 'phone', 'approved_employee_code')
    readonly_fields = ('firebase_uid', 'created_at', 'updated_at', 'reviewed_at')


@admin.register(Notification)
class NotificationAdmin(admin.ModelAdmin):
    list_display = ('recipient', 'notification_type', 'title', 'is_read', 'created_at')
    list_filter = ('notification_type', 'is_read')
    search_fields = ('title', 'message', 'recipient__email')
    readonly_fields = ('created_at', 'read_at')


@admin.register(UserProvisioningOperation)
class UserProvisioningOperationAdmin(admin.ModelAdmin):
    list_display = ('operation_id', 'email', 'employee_code', 'status', 'initiated_by', 'created_at')
    list_filter = ('status',)
    search_fields = ('operation_id', 'email', 'employee_code', 'firebase_uid')
    readonly_fields = ('operation_id', 'payload_hash', 'firebase_uid', 'created_at', 'updated_at')
