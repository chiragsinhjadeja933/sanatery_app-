from rest_framework import serializers
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer
from apps.staff.models import Staff
from .models import User


class CustomTokenObtainPairSerializer(TokenObtainPairSerializer):
    def validate(self, attrs):
        data = super().validate(attrs)
        staff_profile = getattr(self.user, 'staff_profile', None)
        data['user'] = {
            'id': self.user.id,
            'username': self.user.username,
            'email': self.user.email,
            'first_name': self.user.first_name,
            'last_name': self.user.last_name,
            'role': self.user.role,
            'phone': self.user.phone,
            'staff_id': staff_profile.id if staff_profile else None,
        }
        return data


class UserSerializer(serializers.ModelSerializer):
    staff_id = serializers.IntegerField(
        source='staff_profile.id',
        read_only=True,
        allow_null=True,
    )

    class Meta:
        model = User
        fields = [
            'id', 'username', 'email', 'first_name', 'last_name',
            'role', 'phone', 'staff_id', 'is_active', 'date_joined',
        ]
        read_only_fields = ['id', 'staff_id', 'date_joined']


class UserCreateUpdateSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, required=False, min_length=6)
    staff_id = serializers.IntegerField(
        write_only=True,
        required=False,
        allow_null=True,
    )

    class Meta:
        model = User
        fields = [
            'id', 'username', 'password', 'email', 'first_name',
            'last_name', 'role', 'phone', 'staff_id', 'is_active',
        ]
        read_only_fields = ['id']

    def validate_staff_id(self, value):
        if value is None:
            return None
        staff = Staff.objects.filter(pk=value).first()
        if staff is None:
            raise serializers.ValidationError("Selected staff record does not exist.")
        if staff.user_id is not None and (not self.instance or staff.user_id != self.instance.id):
            raise serializers.ValidationError("This staff record is already linked to another user account.")
        return value

    def _apply_staff_link(self, user, staff_id, provided):
        if not provided:
            return
        # Unlink any previously linked staff if changing/clearing
        Staff.objects.filter(user=user).exclude(pk=staff_id).update(user=None)
        if staff_id is not None:
            Staff.objects.filter(pk=staff_id).update(user=user)

    def create(self, validated_data):
        password = validated_data.pop('password', None)
        has_staff_id = 'staff_id' in validated_data
        staff_id = validated_data.pop('staff_id', None)
        user = User(**validated_data)
        if password:
            user.set_password(password)
        else:
            user.set_unusable_password()
        user.save()
        self._apply_staff_link(user, staff_id, has_staff_id)
        return user

    def update(self, instance, validated_data):
        password = validated_data.pop('password', None)
        has_staff_id = 'staff_id' in validated_data
        staff_id = validated_data.pop('staff_id', None)
        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        if password:
            instance.set_password(password)
        instance.save()
        self._apply_staff_link(instance, staff_id, has_staff_id)
        return instance

    def to_representation(self, instance):
        return UserSerializer(instance, context=self.context).data
