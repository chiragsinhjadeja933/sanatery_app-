from django.contrib.auth.models import AbstractUser
from django.db import models
from django.db.models import Q


class User(AbstractUser):
    class Role(models.TextChoices):
        ADMIN = 'ADMIN', 'Admin'
        MANAGER = 'MANAGER', 'Manager'
        USER = 'USER', 'User'

    class AccountStatus(models.TextChoices):
        PENDING_VERIFICATION = 'PENDING_VERIFICATION', 'Pending Verification'
        PENDING_APPROVAL = 'PENDING_APPROVAL', 'Pending Approval'
        ACTIVE = 'ACTIVE', 'Active'
        REJECTED = 'REJECTED', 'Rejected'
        SUSPENDED = 'SUSPENDED', 'Suspended'
        DISABLED = 'DISABLED', 'Disabled'

    firebase_uid = models.CharField(
        max_length=128,
        unique=True,
        null=True,
        blank=True,
        db_index=True,
        help_text='Unique Firebase Authentication user UID.',
    )
    full_name = models.CharField(
        max_length=150,
        blank=True,
        default='',
        help_text="User's full display name.",
    )
    role = models.CharField(
        max_length=20,
        choices=Role.choices,
        default=Role.USER,
        db_index=True,
        help_text='Designates the system role and permission level (ADMIN, MANAGER, USER).',
    )
    phone = models.CharField(
        max_length=20,
        blank=True,
        default='',
        help_text='Normalized E.164 phone number (e.g., +919876543210).',
    )
    email_verified = models.BooleanField(default=False)
    phone_verified = models.BooleanField(default=False)
    email_verified_at = models.DateTimeField(null=True, blank=True)
    phone_verified_at = models.DateTimeField(null=True, blank=True)
    account_status = models.CharField(
        max_length=32,
        choices=AccountStatus.choices,
        default=AccountStatus.ACTIVE,
        db_index=True,
        help_text='Lifecycle status controlling application access.',
    )
    must_change_password = models.BooleanField(
        default=False,
        db_index=True,
        help_text='True when account was provisioned with a temporary password and must update it on first login.',
    )
    password_changed_at = models.DateTimeField(null=True, blank=True)
    approved_by = models.ForeignKey(
        'self',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='approved_users',
    )
    approved_at = models.DateTimeField(null=True, blank=True)
    rejected_by = models.ForeignKey(
        'self',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='rejected_users',
    )
    rejected_at = models.DateTimeField(null=True, blank=True)
    fcm_token = models.CharField(
        max_length=512,
        blank=True,
        default='',
        help_text='Optional Firebase Cloud Messaging device registration token.',
    )
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'users'
        constraints = [
            models.UniqueConstraint(
                fields=['email'],
                condition=~Q(email=''),
                name='unique_non_empty_user_email',
            ),
            models.UniqueConstraint(
                fields=['phone'],
                condition=~Q(phone=''),
                name='unique_non_empty_user_phone',
            ),
            models.CheckConstraint(
                condition=Q(role__in=['ADMIN', 'MANAGER', 'USER']),
                name='valid_user_role',
            ),
            models.CheckConstraint(
                condition=Q(
                    account_status__in=[
                        'PENDING_VERIFICATION',
                        'PENDING_APPROVAL',
                        'ACTIVE',
                        'REJECTED',
                        'SUSPENDED',
                        'DISABLED',
                    ]
                ),
                name='valid_user_account_status',
            ),
        ]

    def __str__(self):
        return f'{self.display_name} ({self.get_role_display()})'

    @property
    def display_name(self) -> str:
        if self.full_name and self.full_name.strip():
            return self.full_name.strip()
        combined = f'{self.first_name} {self.last_name}'.strip()
        return combined or self.username or self.email

    @property
    def is_fully_verified(self) -> bool:
        return bool(self.email_verified and self.phone_verified)

    @property
    def is_operational(self) -> bool:
        return bool(
            self.is_active
            and self.account_status == self.AccountStatus.ACTIVE
            and not self.must_change_password
        )

    @property
    def is_admin(self):
        return self.role == self.Role.ADMIN or self.is_superuser

    @property
    def is_manager(self):
        return self.role == self.Role.MANAGER

    @property
    def is_regular_user(self):
        return self.role == self.Role.USER

    @property
    def is_user_role(self):
        return self.role == self.Role.USER

    def save(self, *args, **kwargs):
        if self.email:
            self.email = self.email.strip().lower()
        if self.full_name:
            self.full_name = self.full_name.strip()
            if not self.first_name and not self.last_name:
                parts = self.full_name.split(' ', 1)
                self.first_name = parts[0][:150]
                self.last_name = parts[1][:150] if len(parts) > 1 else ''
        elif self.first_name or self.last_name:
            self.full_name = f'{self.first_name} {self.last_name}'.strip()
        super().save(*args, **kwargs)


class EmailOTP(models.Model):
    """Stores salted HMAC-SHA256 hashes of 6-digit email verification OTPs."""

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name='email_otps',
    )
    email = models.EmailField(max_length=254, db_index=True)
    otp_hash = models.CharField(max_length=128)
    salt = models.CharField(max_length=32)
    created_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField(db_index=True)
    attempts = models.PositiveSmallIntegerField(default=0)
    is_used = models.BooleanField(default=False)
    is_invalidated = models.BooleanField(default=False)
    last_sent_at = models.DateTimeField(auto_now_add=True)
    ip_address = models.GenericIPAddressField(null=True, blank=True)

    class Meta:
        db_table = 'email_otps'
        indexes = [
            models.Index(
                fields=['user', 'is_used', 'is_invalidated', 'expires_at'],
                name='email_otps_active_lookup_idx',
            ),
        ]
        ordering = ['-created_at']

    def __str__(self):
        return f'EmailOTP(user_id={self.user_id}, used={self.is_used}, invalidated={self.is_invalidated})'


class AuditLog(models.Model):
    """Immutable audit log recording authentication, role, and account lifecycle actions."""

    class Action(models.TextChoices):
        ADMIN_CREATED = 'ADMIN_CREATED', 'Admin Created'
        USER_REGISTERED = 'USER_REGISTERED', 'User Registered'
        USER_CREATED = 'USER_CREATED', 'User Created'
        USER_UPDATED = 'USER_UPDATED', 'User Updated'
        MANAGER_PROMOTED = 'MANAGER_PROMOTED', 'Promoted to Manager'
        MANAGER_DEMOTED = 'MANAGER_DEMOTED', 'Demoted to User'
        ROLE_CHANGED = 'ROLE_CHANGED', 'Role Changed'
        ACCOUNT_ACTIVATED = 'ACCOUNT_ACTIVATED', 'Account Activated'
        ACCOUNT_SUSPENDED = 'ACCOUNT_SUSPENDED', 'Account Suspended'
        ACCOUNT_DEACTIVATED = 'ACCOUNT_DEACTIVATED', 'Account Deactivated'
        PASSWORD_RESET_INITIATED = 'PASSWORD_RESET_INITIATED', 'Password Reset Initiated'
        REGISTRATION_APPROVED = 'REGISTRATION_APPROVED', 'Registration Approved'
        REGISTRATION_REJECTED = 'REGISTRATION_REJECTED', 'Registration Rejected'
        PASSWORD_CHANGED = 'PASSWORD_CHANGED', 'Password Changed'

    actor = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='audit_actions_performed',
    )
    target_user = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='audit_actions_received',
    )
    action = models.CharField(max_length=40, choices=Action.choices, db_index=True)
    previous_value = models.JSONField(default=dict, blank=True)
    new_value = models.JSONField(default=dict, blank=True)
    ip_address = models.GenericIPAddressField(null=True, blank=True)
    metadata = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        db_table = 'audit_logs'
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['target_user', '-created_at'], name='audit_target_created_idx'),
            models.Index(fields=['action', '-created_at'], name='audit_action_created_idx'),
        ]

    def __str__(self):
        return f'AuditLog({self.action}, actor={self.actor_id}, target={self.target_user_id})'


class RegistrationRequest(models.Model):
    """Manager approval request created by onboarding self-registration flow."""

    class Status(models.TextChoices):
        PENDING = 'PENDING', 'Pending'
        APPROVED = 'APPROVED', 'Approved'
        REJECTED = 'REJECTED', 'Rejected'

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name='registration_requests',
    )
    firebase_uid = models.CharField(max_length=128, db_index=True)
    full_name = models.CharField(max_length=150)
    email = models.EmailField(max_length=254, db_index=True)
    phone = models.CharField(max_length=20, blank=True, default='')
    status = models.CharField(
        max_length=20,
        choices=Status.choices,
        default=Status.PENDING,
        db_index=True,
    )
    approved_employee_code = models.CharField(max_length=30, blank=True, default='')
    approved_department = models.ForeignKey(
        'departments.Department',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )
    approved_shift = models.ForeignKey(
        'shifts.Shift',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )
    approved_designation = models.CharField(max_length=100, blank=True, default='')
    staff = models.ForeignKey(
        'staff.Staff',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='registration_requests',
    )
    reviewed_by = models.ForeignKey(
        User,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='reviewed_registration_requests',
    )
    reviewed_at = models.DateTimeField(null=True, blank=True)
    manager_notes = models.TextField(blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'registration_requests'
        ordering = ['-created_at']

    def __str__(self):
        return f'RegistrationRequest({self.email}, {self.status})'


class Notification(models.Model):
    """Durable in-app notifications scoped strictly per recipient user."""

    class Type(models.TextChoices):
        REGISTRATION_PENDING = 'REGISTRATION_PENDING', 'Registration Pending Approval'
        REGISTRATION_APPROVED = 'REGISTRATION_APPROVED', 'Registration Approved'
        REGISTRATION_REJECTED = 'REGISTRATION_REJECTED', 'Registration Rejected'
        USER_PROVISIONED = 'USER_PROVISIONED', 'Account Created'
        SYSTEM = 'SYSTEM', 'System'

    recipient = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name='notifications',
        db_index=True,
    )
    notification_type = models.CharField(
        max_length=40,
        choices=Type.choices,
        db_index=True,
    )
    title = models.CharField(max_length=150)
    message = models.TextField()
    payload = models.JSONField(default=dict, blank=True)
    is_read = models.BooleanField(default=False, db_index=True)
    read_at = models.DateTimeField(null=True, blank=True)
    related_user = models.ForeignKey(
        User,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='related_notifications',
    )
    related_request = models.ForeignKey(
        RegistrationRequest,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='notifications',
    )
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        db_table = 'notifications'
        ordering = ['-created_at']
        indexes = [
            models.Index(
                fields=['recipient', 'is_read', '-created_at'],
                name='notif_recipient_unread_idx',
            ),
        ]

    def __str__(self):
        return f'Notification(to={self.recipient_id}, type={self.notification_type}, read={self.is_read})'


class UserProvisioningOperation(models.Model):
    """
    Idempotency & compensating-rollback ledger for manager-created user+staff accounts.
    Never stores passwords or secret tokens.
    """

    class Status(models.TextChoices):
        STARTED = 'STARTED', 'Started'
        SUCCEEDED = 'SUCCEEDED', 'Succeeded'
        COMPENSATED = 'COMPENSATED', 'Compensated'
        COMPENSATION_FAILED = 'COMPENSATION_FAILED', 'Compensation Failed'

    operation_id = models.CharField(max_length=100, unique=True, db_index=True)
    initiated_by = models.ForeignKey(
        User,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='provisioning_operations',
    )
    payload_hash = models.CharField(max_length=64)
    email = models.EmailField(max_length=254, db_index=True)
    employee_code = models.CharField(max_length=30, db_index=True)
    status = models.CharField(
        max_length=24,
        choices=Status.choices,
        default=Status.STARTED,
    )
    firebase_uid = models.CharField(max_length=128, blank=True, default='')
    created_user = models.ForeignKey(
        User,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='provisioning_records',
    )
    created_staff = models.ForeignKey(
        'staff.Staff',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='provisioning_records',
    )
    error_summary = models.TextField(blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'user_provisioning_operations'
        ordering = ['-created_at']

    def __str__(self):
        return f'UserProvisioningOperation({self.operation_id}, {self.status})'
