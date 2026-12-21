from django.contrib.auth.models import AbstractUser
from django.db import models
from django.db.models import Q


class User(AbstractUser):
    class Role(models.TextChoices):
        ADMIN = 'ADMIN', 'Admin'
        MANAGER = 'MANAGER', 'Manager'
        SUPERVISOR = 'SUPERVISOR', 'Supervisor'

    class AccountStatus(models.TextChoices):
        PENDING_VERIFICATION = 'PENDING_VERIFICATION', 'Pending Verification'
        ACTIVE = 'ACTIVE', 'Active'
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
        default=Role.SUPERVISOR,
        db_index=True,
        help_text='Designates the system role and permission level.',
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
        ]

    def __str__(self):
        label = self.display_name
        return f'{label} ({self.get_role_display()})'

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
        return bool(self.is_active and self.account_status == self.AccountStatus.ACTIVE)

    @property
    def is_admin(self):
        return self.role == self.Role.ADMIN or self.is_superuser

    @property
    def is_manager(self):
        return self.role == self.Role.MANAGER

    @property
    def is_supervisor(self):
        return self.role == self.Role.SUPERVISOR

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
