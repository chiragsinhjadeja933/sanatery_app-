from django.core.exceptions import ValidationError as DjangoValidationError
from rest_framework import serializers

from .models import AuditLog, User
from .validators import (
    normalize_email,
    normalize_full_name,
    normalize_phone_e164,
)


def _drf_error(exc: DjangoValidationError) -> serializers.ValidationError:
    msg = exc.messages[0] if hasattr(exc, 'messages') and exc.messages else str(exc)
    return serializers.ValidationError(msg)


class UserSerializer(serializers.ModelSerializer):
    full_name = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = [
            'id',
            'firebase_uid',
            'username',
            'email',
            'full_name',
            'first_name',
            'last_name',
            'role',
            'phone',
            'email_verified',
            'phone_verified',
            'account_status',
            'is_active',
            'date_joined',
            'last_login',
            'updated_at',
        ]
        read_only_fields = fields

    def get_full_name(self, obj: User) -> str:
        return obj.display_name


class AuditLogSerializer(serializers.ModelSerializer):
    actor_email = serializers.CharField(source='actor.email', read_only=True, default='')
    actor_name = serializers.SerializerMethodField()
    target_email = serializers.CharField(source='target_user.email', read_only=True, default='')
    target_name = serializers.SerializerMethodField()

    class Meta:
        model = AuditLog
        fields = [
            'id',
            'action',
            'actor',
            'actor_email',
            'actor_name',
            'target_user',
            'target_email',
            'target_name',
            'previous_value',
            'new_value',
            'ip_address',
            'metadata',
            'created_at',
        ]
        read_only_fields = fields

    def get_actor_name(self, obj: AuditLog) -> str:
        return obj.actor.display_name if obj.actor else 'System'

    def get_target_name(self, obj: AuditLog) -> str:
        return obj.target_user.display_name if obj.target_user else ''


class RegisterInitSerializer(serializers.Serializer):
    full_name = serializers.CharField(max_length=150)
    phone = serializers.CharField(max_length=25)
    email = serializers.EmailField(required=False, allow_blank=True)

    def validate_full_name(self, value: str) -> str:
        try:
            return normalize_full_name(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)

    def validate_phone(self, value: str) -> str:
        try:
            return normalize_phone_e164(value, default_country_code='+91')
        except DjangoValidationError as exc:
            raise _drf_error(exc)

    def validate_email(self, value: str) -> str:
        if not value:
            return ''
        try:
            return normalize_email(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)


class EmailOTPVerifySerializer(serializers.Serializer):
    otp = serializers.CharField(min_length=6, max_length=6)

    def validate_otp(self, value: str) -> str:
        cleaned = (value or '').strip()
        if len(cleaned) != 6 or not cleaned.isdigit():
            raise serializers.ValidationError('Please enter a valid 6-digit verification code.')
        return cleaned


class PhoneSyncSerializer(serializers.Serializer):
    phone = serializers.CharField(required=False, allow_blank=True, max_length=25)

    def validate_phone(self, value: str) -> str:
        if not value:
            return ''
        try:
            return normalize_phone_e164(value, default_country_code='+91')
        except DjangoValidationError as exc:
            raise _drf_error(exc)


class SelfProfileUpdateSerializer(serializers.Serializer):
    full_name = serializers.CharField(max_length=150)

    def validate_full_name(self, value: str) -> str:
        try:
            return normalize_full_name(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)


class AdminUserCreateSerializer(serializers.ModelSerializer):
    full_name = serializers.CharField(max_length=150)
    email = serializers.EmailField(max_length=254)
    phone = serializers.CharField(max_length=25, required=False, allow_blank=True, default='')
    firebase_uid = serializers.CharField(max_length=128, required=False, allow_blank=True, allow_null=True)
    role = serializers.ChoiceField(choices=User.Role.choices, default=User.Role.USER)

    class Meta:
        model = User
        fields = [
            'id',
            'firebase_uid',
            'username',
            'email',
            'full_name',
            'first_name',
            'last_name',
            'role',
            'phone',
            'email_verified',
            'phone_verified',
            'account_status',
            'is_active',
        ]
        read_only_fields = ['id']
        extra_kwargs = {
            'username': {'required': False},
        }

    def validate_full_name(self, value: str) -> str:
        try:
            return normalize_full_name(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)

    def validate_email(self, value: str) -> str:
        try:
            normalized = normalize_email(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)
        if User.objects.filter(email=normalized).exists():
            raise serializers.ValidationError('A user with this email address already exists.')
        return normalized

    def validate_phone(self, value: str) -> str:
        if not value or not value.strip():
            return ''
        try:
            normalized = normalize_phone_e164(value, default_country_code='+91')
        except DjangoValidationError as exc:
            raise _drf_error(exc)
        if User.objects.filter(phone=normalized).exists():
            raise serializers.ValidationError('A user with this phone number already exists.')
        return normalized

    def validate_firebase_uid(self, value: str | None) -> str | None:
        if value is None or not value.strip():
            return None
        cleaned = value.strip()
        if User.objects.filter(firebase_uid=cleaned).exists():
            raise serializers.ValidationError('A user with this Firebase UID already exists.')
        return cleaned

    def create(self, validated_data):
        full_name = validated_data['full_name']
        email = validated_data['email']
        parts = full_name.split(' ', 1)
        validated_data.setdefault('first_name', parts[0][:150])
        validated_data.setdefault('last_name', parts[1][:150] if len(parts) > 1 else '')
        validated_data.setdefault('username', _generate_unique_username(email))

        is_active = validated_data.get('is_active', True)
        if 'account_status' not in validated_data:
            validated_data['account_status'] = (
                User.AccountStatus.ACTIVE if is_active else User.AccountStatus.DISABLED
            )

        user = User(**validated_data)
        user.set_unusable_password()
        user.save()
        return user


class AdminUserUpdateSerializer(serializers.ModelSerializer):
    full_name = serializers.CharField(max_length=150, required=False)
    email = serializers.EmailField(max_length=254, required=False)
    phone = serializers.CharField(max_length=25, required=False, allow_blank=True)

    class Meta:
        model = User
        fields = [
            'full_name',
            'email',
            'phone',
            'role',
            'account_status',
            'is_active',
        ]

    def validate_full_name(self, value: str) -> str:
        try:
            return normalize_full_name(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)

    def validate_email(self, value: str) -> str:
        try:
            normalized = normalize_email(value)
        except DjangoValidationError as exc:
            raise _drf_error(exc)
        qs = User.objects.filter(email=normalized)
        if self.instance is not None:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError('A user with this email address already exists.')
        return normalized

    def validate_phone(self, value: str) -> str:
        if not value or not value.strip():
            return ''
        try:
            normalized = normalize_phone_e164(value, default_country_code='+91')
        except DjangoValidationError as exc:
            raise _drf_error(exc)
        qs = User.objects.filter(phone=normalized)
        if self.instance is not None:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError('A user with this phone number already exists.')
        return normalized

    def update(self, instance: User, validated_data):
        if 'full_name' in validated_data:
            full_name = validated_data['full_name']
            parts = full_name.split(' ', 1)
            instance.full_name = full_name
            instance.first_name = parts[0][:150]
            instance.last_name = parts[1][:150] if len(parts) > 1 else ''
            validated_data.pop('full_name')

        if 'account_status' in validated_data:
            status_val = validated_data['account_status']
            if status_val in (User.AccountStatus.DISABLED, User.AccountStatus.SUSPENDED):
                validated_data['is_active'] = False
            elif status_val == User.AccountStatus.ACTIVE:
                validated_data['is_active'] = True
        elif 'is_active' in validated_data:
            if not validated_data['is_active']:
                validated_data['account_status'] = User.AccountStatus.DISABLED
            elif instance.account_status in (User.AccountStatus.DISABLED, User.AccountStatus.SUSPENDED):
                validated_data['account_status'] = User.AccountStatus.ACTIVE

        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        instance.save()
        return instance


class RoleUpdateSerializer(serializers.Serializer):
    role = serializers.ChoiceField(choices=User.Role.choices)


def _generate_unique_username(email: str) -> str:
    base = email.split('@')[0]
    cleaned = ''.join(ch for ch in base if ch.isalnum() or ch in ('_', '.')).lower()[:120] or 'user'
    candidate = cleaned
    counter = 1
    while User.objects.filter(username=candidate).exists():
        candidate = f'{cleaned}_{counter}'
        counter += 1
    return candidate
