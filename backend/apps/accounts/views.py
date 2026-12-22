import hashlib
import logging

from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.utils import timezone
from rest_framework import permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.permissions import IsAdminRole, IsManagerOrAdmin, IsUserRoleOrAbove
from apps.staff.models import Staff
from .audit_service import record_audit_log
from .authentication import (
    FirebaseAuthentication,
    PasswordChangeFirebaseAuthentication,
    PendingOrActiveFirebaseAuthentication,
    RegistrationInitFirebaseAuthentication,
    SessionProfileFirebaseAuthentication,
)
from .firebase_service import (
    FirebaseNotConfiguredError,
    FirebaseServiceError,
    create_firebase_user,
    delete_firebase_user,
    generate_password_reset_link,
    get_firebase_user,
    revoke_firebase_refresh_tokens,
    set_firebase_user_disabled,
    sync_firebase_email_verified,
)
from .models import AuditLog, Notification, RegistrationRequest, User, UserProvisioningOperation
from .notifications_service import (
    notify_managers_and_admins_of_registration,
    notify_provisioned_user,
    notify_user_of_approval,
    notify_user_of_rejection,
)
from .otp_service import (
    EmailDeliveryFailedError,
    EmailDeliveryNotConfiguredError,
    OTPCooldownError,
    OTPRateLimitError,
    OTPServiceError,
    OTPVerificationError,
    is_email_delivery_configured,
    issue_email_otp,
    verify_email_otp,
)
from .serializers import (
    AdminUserCreateSerializer,
    AdminUserUpdateSerializer,
    AuditLogSerializer,
    EmailOTPVerifySerializer,
    ManagerCreateUserSerializer,
    NotificationSerializer,
    PhoneSyncSerializer,
    RegisterInitSerializer,
    RegistrationApproveSerializer,
    RegistrationRejectSerializer,
    RegistrationRequestSerializer,
    RoleUpdateSerializer,
    SelfProfileUpdateSerializer,
    UserSerializer,
    _generate_unique_username,
)
from .throttles import AuthRateThrottle, OTPRequestThrottle, OTPVerifyThrottle
from .validators import normalize_email, normalize_phone_e164, split_full_name

logger = logging.getLogger(__name__)


def _client_ip(request) -> str | None:
    xff = request.META.get('HTTP_X_FORWARDED_FOR')
    if xff:
        return xff.split(',')[0].strip()
    return request.META.get('REMOTE_ADDR')


def _error(message: str, http_status: int, code: str = '', errors: dict | None = None) -> Response:
    payload: dict = {
        'success': False,
        'message': message,
        'errors': errors or ({'code': code} if code else {}),
    }
    if code:
        payload['code'] = code
    return Response(payload, status=http_status)


def _success(message: str, data: dict | list | None = None, http_status: int = status.HTTP_200_OK) -> Response:
    return Response(
        {
            'success': True,
            'message': message,
            'data': data,
        },
        status=http_status,
    )


def _activate_if_fully_verified(user: User) -> bool:
    """Activates a PENDING_VERIFICATION user once both email and phone are verified."""
    if (
        user.account_status == User.AccountStatus.PENDING_VERIFICATION
        and user.email_verified
        and user.phone_verified
    ):
        user.account_status = User.AccountStatus.ACTIVE
        user.is_active = True
        user.save(update_fields=['account_status', 'is_active', 'updated_at'])
        return True
    return False


def _provisioning_payload_hash(data: dict) -> str:
    email = (data.get('email') or '').strip().lower()
    employee_code = (data.get('employee_code') or '').strip().upper()
    raw_phone = (data.get('phone') or '').strip()
    try:
        phone = normalize_phone_e164(raw_phone, default_country_code='+91') if raw_phone else ''
    except DjangoValidationError:
        phone = raw_phone
    full_name = ' '.join((data.get('full_name') or '').split())
    dept = str(data.get('department') or '')
    shift = str(data.get('shift') or '')
    designation = (data.get('designation') or '').strip()
    raw_str = f'{email}|{employee_code}|{phone}|{full_name}|{dept}|{shift}|{designation}'
    return hashlib.sha256(raw_str.encode('utf-8')).hexdigest()


class OnboardingRegisterView(APIView):
    """
    POST /api/auth/onboarding/
    Flow A (member-2): Verifies Firebase ID token and creates or updates a PENDING_APPROVAL
    user + RegistrationRequest linked to firebase_uid, then notifies Managers and Admins.
    """

    authentication_classes = [RegistrationInitFirebaseAuthentication]
    permission_classes = [permissions.AllowAny]
    throttle_classes = [AuthRateThrottle]

    def post(self, request):
        claims = getattr(request, 'firebase_claims', None)
        if not claims:
            return _error(
                'Authentication token is required.',
                status.HTTP_401_UNAUTHORIZED,
                code='authentication_required',
            )

        if 'role' in request.data:
            supplied_role = str(request.data.get('role') or '').strip().upper()
            if supplied_role and supplied_role != User.Role.USER:
                return _error(
                    'Role cannot be assigned during public registration.',
                    status.HTTP_400_BAD_REQUEST,
                    code='role_assignment_not_allowed',
                )

        firebase_uid = claims['uid']
        token_email_raw = claims.get('email') or ''
        try:
            token_email = normalize_email(token_email_raw) if token_email_raw else ''
        except DjangoValidationError:
            return _error('Invalid email address in authentication token.', status.HTTP_400_BAD_REQUEST)

        serializer = RegisterInitSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Please check your registration details.',
                status.HTTP_400_BAD_REQUEST,
                code='validation_error',
                errors=serializer.errors,
            )

        full_name = serializer.validated_data['full_name']
        phone = serializer.validated_data['phone']
        submitted_email = serializer.validated_data.get('email') or ''
        email = token_email or submitted_email
        if not email:
            return _error('A verified email address is required to register.', status.HTTP_400_BAD_REQUEST)
        if token_email and submitted_email and token_email != submitted_email:
            return _error(
                'Email address does not match your authenticated account.',
                status.HTTP_400_BAD_REQUEST,
                code='email_mismatch',
            )

        existing_by_uid = User.objects.filter(firebase_uid=firebase_uid).first()
        if existing_by_uid is not None:
            if existing_by_uid.account_status == User.AccountStatus.SUSPENDED:
                return _error('Your account has been suspended.', status.HTTP_403_FORBIDDEN, code='account_suspended')
            if existing_by_uid.account_status == User.AccountStatus.DISABLED:
                return _error('This account has been disabled.', status.HTTP_403_FORBIDDEN, code='account_disabled')
            if existing_by_uid.account_status == User.AccountStatus.REJECTED:
                return _error(
                    'Your registration request was not approved. Please contact your manager.',
                    status.HTTP_403_FORBIDDEN,
                    code='account_rejected',
                )
            if existing_by_uid.account_status == User.AccountStatus.ACTIVE:
                return _success(
                    'Account is already registered and active.',
                    data={'user': UserSerializer(existing_by_uid).data},
                )

        dup_email_qs = User.objects.filter(email=email)
        dup_phone_qs = User.objects.filter(phone=phone)
        if existing_by_uid is not None:
            dup_email_qs = dup_email_qs.exclude(pk=existing_by_uid.pk)
            dup_phone_qs = dup_phone_qs.exclude(pk=existing_by_uid.pk)
        if dup_email_qs.exists():
            return _error('Unable to complete registration with this email address.', status.HTTP_409_CONFLICT, code='email_already_registered')
        if dup_phone_qs.exists():
            return _error('This phone number is already associated with another account.', status.HTTP_409_CONFLICT, code='phone_already_registered')

        first_name, last_name = split_full_name(full_name)
        ip_addr = _client_ip(request)
        try:
            with transaction.atomic():
                if existing_by_uid is None:
                    user = User(
                        firebase_uid=firebase_uid,
                        username=_generate_unique_username(email),
                        email=email,
                        full_name=full_name,
                        first_name=first_name,
                        last_name=last_name,
                        phone=phone,
                        role=User.Role.USER,
                        email_verified=bool(claims.get('email_verified')),
                        phone_verified=bool(claims.get('phone_number')),
                        account_status=User.AccountStatus.PENDING_APPROVAL,
                        is_active=False,
                    )
                    user.set_unusable_password()
                    user.save()
                    record_audit_log(
                        action=AuditLog.Action.USER_REGISTERED,
                        actor=user,
                        target_user=user,
                        new_value={'role': User.Role.USER, 'account_status': user.account_status},
                        ip_address=ip_addr,
                    )
                else:
                    user = existing_by_uid
                    user.full_name = full_name
                    user.first_name = first_name
                    user.last_name = last_name
                    user.phone = phone
                    user.email = email
                    user.account_status = User.AccountStatus.PENDING_APPROVAL
                    user.is_active = False
                    user.save(update_fields=['full_name', 'first_name', 'last_name', 'phone', 'email', 'account_status', 'is_active', 'updated_at'])

                reg_req, created = RegistrationRequest.objects.get_or_create(
                    user=user,
                    status=RegistrationRequest.Status.PENDING,
                    defaults={
                        'firebase_uid': firebase_uid,
                        'full_name': full_name,
                        'email': email,
                        'phone': phone,
                    },
                )
                if not created:
                    reg_req.full_name = full_name
                    reg_req.email = email
                    reg_req.phone = phone
                    reg_req.save(update_fields=['full_name', 'email', 'phone', 'updated_at'])
                else:
                    notify_managers_and_admins_of_registration(reg_req)
        except IntegrityError:
            return _error('An account with these details already exists.', status.HTTP_409_CONFLICT, code='duplicate_account')

        return _success(
            'Registration submitted and awaiting manager approval.',
            data={
                'user': UserSerializer(user).data,
                'registration': RegistrationRequestSerializer(reg_req).data,
            },
            http_status=status.HTTP_201_CREATED if existing_by_uid is None else status.HTTP_200_OK,
        )


class PasswordChangedView(APIView):
    """
    POST /api/auth/password-changed/
    Clears must_change_password after the user updates their password via Firebase Auth client SDK.
    """

    authentication_classes = [PasswordChangeFirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [AuthRateThrottle]

    def post(self, request):
        user: User = request.user
        if any(k in request.data for k in ('password', 'new_password', 'temporary_password')):
            return _error(
                'Passwords must never be sent to the backend. Complete the update with Firebase first.',
                status.HTTP_400_BAD_REQUEST,
                code='password_must_not_be_submitted',
            )

        now = timezone.now()
        user.must_change_password = False
        user.password_changed_at = now
        user.save(update_fields=['must_change_password', 'password_changed_at', 'updated_at'])
        record_audit_log(
            action=AuditLog.Action.PASSWORD_CHANGED,
            actor=user,
            target_user=user,
            ip_address=_client_ip(request),
        )
        return _success(
            'Password change confirmed. You now have access to your workspace.',
            data=UserSerializer(user).data,
        )


class RegisterInitView(APIView):
    """
    POST /api/auth/register/init/
    Initializes or resumes a pending user profile linked to the verified Firebase UID
    and sends a 6-digit email verification OTP via Django email backend.

    CRITICAL BUSINESS RULE:
    - Public registration ALWAYS assigns role = USER.
    - Any client-supplied role (ADMIN, MANAGER, SUPERVISOR, etc.) is explicitly rejected.
    """

    authentication_classes = [RegistrationInitFirebaseAuthentication]
    permission_classes = [permissions.AllowAny]
    throttle_classes = [AuthRateThrottle, OTPRequestThrottle]

    def post(self, request):
        claims = getattr(request, 'firebase_claims', None)
        if not claims:
            return _error(
                'Authentication token is required.',
                status.HTTP_401_UNAUTHORIZED,
                code='authentication_required',
            )

        # Explicitly reject any client-supplied role during public registration
        if 'role' in request.data:
            supplied_role = str(request.data.get('role') or '').strip().upper()
            if supplied_role and supplied_role != User.Role.USER:
                return _error(
                    'Role cannot be assigned during public registration. All new accounts receive the User role.',
                    status.HTTP_400_BAD_REQUEST,
                    code='role_assignment_not_allowed',
                    errors={'role': ['Public registration always assigns the USER role.']},
                )

        firebase_uid = claims['uid']
        token_email_raw = claims.get('email') or ''
        try:
            token_email = normalize_email(token_email_raw) if token_email_raw else ''
        except DjangoValidationError:
            return _error('Invalid email address in authentication token.', status.HTTP_400_BAD_REQUEST)

        serializer = RegisterInitSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Please check your registration details.',
                status.HTTP_400_BAD_REQUEST,
                code='validation_error',
                errors=serializer.errors,
            )

        full_name = serializer.validated_data['full_name']
        phone = serializer.validated_data['phone']
        submitted_email = serializer.validated_data.get('email') or ''

        email = token_email or submitted_email
        if not email:
            return _error('A verified email address is required to register.', status.HTTP_400_BAD_REQUEST)
        if token_email and submitted_email and token_email != submitted_email:
            return _error(
                'Email address does not match your authenticated account.',
                status.HTTP_400_BAD_REQUEST,
                code='email_mismatch',
            )

        existing_by_uid = User.objects.filter(firebase_uid=firebase_uid).first()
        if existing_by_uid is not None:
            if existing_by_uid.account_status == User.AccountStatus.SUSPENDED:
                return _error(
                    'Your account has been suspended. Please contact your administrator.',
                    status.HTTP_403_FORBIDDEN,
                    code='account_suspended',
                )
            if existing_by_uid.account_status == User.AccountStatus.DISABLED:
                return _error(
                    'This account has been disabled. Please contact your administrator.',
                    status.HTTP_403_FORBIDDEN,
                    code='account_disabled',
                )
            if existing_by_uid.account_status == User.AccountStatus.ACTIVE:
                return _success(
                    'Account is already registered and active.',
                    data={'user': UserSerializer(existing_by_uid).data, 'otp_sent': False},
                )

        dup_email_qs = User.objects.filter(email=email)
        dup_phone_qs = User.objects.filter(phone=phone)
        if existing_by_uid is not None:
            dup_email_qs = dup_email_qs.exclude(pk=existing_by_uid.pk)
            dup_phone_qs = dup_phone_qs.exclude(pk=existing_by_uid.pk)

        if dup_email_qs.exists():
            return _error(
                'Unable to complete registration with this email address. Try signing in instead.',
                status.HTTP_409_CONFLICT,
                code='email_already_registered',
            )
        if dup_phone_qs.exists():
            return _error(
                'This phone number is already associated with another account.',
                status.HTTP_409_CONFLICT,
                code='phone_already_registered',
            )

        first_name, last_name = split_full_name(full_name)
        ip_addr = _client_ip(request)

        try:
            with transaction.atomic():
                if existing_by_uid is None:
                    user = User(
                        firebase_uid=firebase_uid,
                        username=_generate_unique_username(email),
                        email=email,
                        full_name=full_name,
                        first_name=first_name,
                        last_name=last_name,
                        phone=phone,
                        # Public registration ALWAYS receives USER role
                        role=User.Role.USER,
                        email_verified=False,
                        phone_verified=False,
                        account_status=User.AccountStatus.PENDING_VERIFICATION,
                        is_active=False,
                    )
                    user.set_unusable_password()
                    user.save()
                    record_audit_log(
                        action=AuditLog.Action.USER_REGISTERED,
                        actor=user,
                        target_user=user,
                        new_value={'role': User.Role.USER, 'account_status': user.account_status},
                        ip_address=ip_addr,
                    )
                else:
                    user = existing_by_uid
                    user.full_name = full_name
                    user.first_name = first_name
                    user.last_name = last_name
                    if not user.phone_verified:
                        user.phone = phone
                    user.email = email
                    user.save(update_fields=['full_name', 'first_name', 'last_name', 'phone', 'email', 'updated_at'])
        except IntegrityError:
            return _error(
                'An account with these details already exists.',
                status.HTTP_409_CONFLICT,
                code='duplicate_account',
            )

        otp_sent = False
        otp_meta: dict = {}
        otp_message = 'Registration initialized. Please verify your email address.'
        http_status = status.HTTP_201_CREATED if existing_by_uid is None else status.HTTP_200_OK

        if not user.email_verified:
            try:
                otp_meta = issue_email_otp(user, ip_address=ip_addr)
                otp_sent = True
                otp_message = 'Registration initialized. A 6-digit verification code has been sent to your email.'
            except EmailDeliveryNotConfiguredError as exc:
                return Response(
                    {
                        'success': False,
                        'code': 'email_service_not_configured',
                        'message': str(exc),
                        'data': {
                            'user': UserSerializer(user).data,
                            'otp_sent': False,
                            'email_service_configured': False,
                        },
                        'errors': {'email': [str(exc)]},
                    },
                    status=status.HTTP_503_SERVICE_UNAVAILABLE,
                )
            except OTPCooldownError as exc:
                otp_meta = {'retry_after_seconds': exc.retry_after}
                otp_message = str(exc)
            except OTPRateLimitError as exc:
                return _error(str(exc), status.HTTP_429_TOO_MANY_REQUESTS, code='otp_rate_limited')
            except EmailDeliveryFailedError as exc:
                return Response(
                    {
                        'success': False,
                        'code': 'email_delivery_failed',
                        'message': str(exc),
                        'data': {
                            'user': UserSerializer(user).data,
                            'otp_sent': False,
                            'email_service_configured': is_email_delivery_configured(),
                        },
                        'errors': {'email': [str(exc)], 'user_status': user.account_status},
                    },
                    status=status.HTTP_503_SERVICE_UNAVAILABLE,
                )

        return _success(
            otp_message,
            data={
                'user': UserSerializer(user).data,
                'otp_sent': otp_sent,
                'email_service_configured': is_email_delivery_configured(),
                **otp_meta,
            },
            http_status=http_status,
        )


class EmailOTPResendView(APIView):
    """POST /api/auth/email-otp/resend/"""

    authentication_classes = [PendingOrActiveFirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [OTPRequestThrottle]

    def post(self, request):
        user: User = request.user
        if user.email_verified:
            return _success(
                'Your email address is already verified.',
                data={'user': UserSerializer(user).data, 'email_verified': True},
            )

        try:
            otp_meta = issue_email_otp(user, ip_address=_client_ip(request))
        except EmailDeliveryNotConfiguredError as exc:
            return _error(str(exc), status.HTTP_503_SERVICE_UNAVAILABLE, code='email_service_not_configured')
        except OTPCooldownError as exc:
            return Response(
                {
                    'success': False,
                    'code': 'otp_cooldown',
                    'message': str(exc),
                    'data': {'retry_after_seconds': exc.retry_after},
                    'errors': {'otp': [str(exc)]},
                },
                status=status.HTTP_429_TOO_MANY_REQUESTS,
            )
        except OTPRateLimitError as exc:
            return _error(str(exc), status.HTTP_429_TOO_MANY_REQUESTS, code='otp_rate_limited')
        except EmailDeliveryFailedError as exc:
            return Response(
                {
                    'success': False,
                    'code': 'email_delivery_failed',
                    'message': str(exc),
                    'data': {
                        'otp_sent': False,
                        'email_service_configured': is_email_delivery_configured(),
                    },
                    'errors': {'email': [str(exc)]},
                },
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        except OTPServiceError as exc:
            return _error(str(exc), status.HTTP_400_BAD_REQUEST, code='otp_error')

        return _success(
            'A new 6-digit verification code has been sent to your email address.',
            data={'otp_sent': True, **otp_meta},
        )


class EmailOTPVerifyView(APIView):
    """POST /api/auth/email-otp/verify/"""

    authentication_classes = [PendingOrActiveFirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [OTPVerifyThrottle]

    def post(self, request):
        user: User = request.user
        if user.email_verified:
            activated = _activate_if_fully_verified(user)
            return _success(
                'Email address is already verified.',
                data={
                    'user': UserSerializer(user).data,
                    'email_verified': True,
                    'activated': activated,
                },
            )

        serializer = EmailOTPVerifySerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Please enter a valid 6-digit verification code.',
                status.HTTP_400_BAD_REQUEST,
                code='invalid_otp_format',
                errors=serializer.errors,
            )

        try:
            verify_email_otp(user, serializer.validated_data['otp'])
        except OTPVerificationError as exc:
            return _error(str(exc), status.HTTP_400_BAD_REQUEST, code='invalid_otp')

        user.email_verified = True
        user.email_verified_at = timezone.now()
        user.save(update_fields=['email_verified', 'email_verified_at', 'updated_at'])

        firebase_synced = False
        if user.firebase_uid:
            try:
                firebase_synced = sync_firebase_email_verified(user.firebase_uid, email_verified=True)
            except FirebaseNotConfiguredError:
                firebase_synced = False

        activated = _activate_if_fully_verified(user)
        if activated:
            record_audit_log(
                action=AuditLog.Action.ACCOUNT_ACTIVATED,
                actor=user,
                target_user=user,
                previous_value={'account_status': User.AccountStatus.PENDING_VERIFICATION},
                new_value={'account_status': User.AccountStatus.ACTIVE},
                ip_address=_client_ip(request),
                metadata={'reason': 'verification_completed'},
            )

        message = (
            'Email verified and your account is now active.'
            if activated
            else 'Email verified successfully. Please complete phone number verification.'
        )

        return _success(
            message,
            data={
                'user': UserSerializer(user).data,
                'email_verified': True,
                'firebase_synced': firebase_synced,
                'activated': activated,
            },
        )


class PhoneSyncView(APIView):
    """POST /api/auth/phone/sync/"""

    authentication_classes = [PendingOrActiveFirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [AuthRateThrottle]

    def post(self, request):
        user: User = request.user
        claims = getattr(request, 'firebase_claims', {}) or {}
        verified_phone = claims.get('phone_number') or ''

        if not verified_phone and user.firebase_uid:
            try:
                fb_user = get_firebase_user(user.firebase_uid)
                if fb_user and fb_user.phone_number:
                    verified_phone = fb_user.phone_number
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                pass

        if not verified_phone:
            return _error(
                'Phone number has not been verified with Firebase yet. Please complete SMS OTP verification.',
                status.HTTP_400_BAD_REQUEST,
                code='phone_not_verified_in_firebase',
            )

        try:
            normalized_phone = normalize_phone_e164(verified_phone, default_country_code='+91')
        except DjangoValidationError:
            return _error('Invalid verified phone number format.', status.HTTP_400_BAD_REQUEST)

        serializer = PhoneSyncSerializer(data=request.data)
        if serializer.is_valid():
            requested_phone = serializer.validated_data.get('phone')
            if requested_phone and requested_phone != normalized_phone:
                return _error(
                    'Submitted phone number does not match the verified Firebase phone number.',
                    status.HTTP_400_BAD_REQUEST,
                    code='phone_mismatch',
                )

        if User.objects.filter(phone=normalized_phone).exclude(pk=user.pk).exists():
            return _error(
                'This phone number is already registered to another account.',
                status.HTTP_409_CONFLICT,
                code='phone_already_registered',
            )

        try:
            user.phone = normalized_phone
            user.phone_verified = True
            user.phone_verified_at = timezone.now()
            user.save(update_fields=['phone', 'phone_verified', 'phone_verified_at', 'updated_at'])
        except IntegrityError:
            return _error(
                'This phone number is already registered to another account.',
                status.HTTP_409_CONFLICT,
                code='phone_already_registered',
            )

        activated = _activate_if_fully_verified(user)
        if activated:
            record_audit_log(
                action=AuditLog.Action.ACCOUNT_ACTIVATED,
                actor=user,
                target_user=user,
                previous_value={'account_status': User.AccountStatus.PENDING_VERIFICATION},
                new_value={'account_status': User.AccountStatus.ACTIVE},
                ip_address=_client_ip(request),
                metadata={'reason': 'verification_completed'},
            )

        message = (
            'Phone number verified and your account is now active.'
            if activated
            else 'Phone number verified successfully. Please verify your email address.'
        )

        return _success(
            message,
            data={
                'user': UserSerializer(user).data,
                'phone_verified': True,
                'activated': activated,
            },
        )


class AuthStatusView(APIView):
    """GET /api/auth/status/"""

    authentication_classes = [RegistrationInitFirebaseAuthentication]
    permission_classes = [permissions.AllowAny]
    throttle_classes = [AuthRateThrottle]

    def get(self, request):
        claims = getattr(request, 'firebase_claims', None)
        if not claims:
            return _error(
                'Authentication token is required.',
                status.HTTP_401_UNAUTHORIZED,
                code='authentication_required',
            )

        user = request.user if request.user and request.user.is_authenticated else None
        if user is None:
            return _success(
                'Profile initialization required.',
                data={
                    'status': 'MISSING_PROFILE',
                    'email': claims.get('email', ''),
                    'email_verified': False,
                    'phone_verified': False,
                    'user': None,
                },
            )

        return _success(
            'Account status retrieved.',
            data={
                'status': user.account_status,
                'email_verified': user.email_verified,
                'phone_verified': user.phone_verified,
                'is_active': user.is_active,
                'user': UserSerializer(user).data,
            },
        )


class FirebaseLoginView(APIView):
    """POST /api/auth/login/"""

    authentication_classes = [RegistrationInitFirebaseAuthentication]
    permission_classes = [permissions.AllowAny]
    throttle_classes = [AuthRateThrottle]

    def post(self, request):
        claims = getattr(request, 'firebase_claims', None)
        if not claims:
            return _error(
                'A valid Firebase authentication token is required.',
                status.HTTP_401_UNAUTHORIZED,
                code='authentication_required',
            )

        user = request.user if request.user and request.user.is_authenticated else None
        if user is None:
            return _error(
                'No application profile was found for this account. Please complete registration.',
                status.HTTP_404_NOT_FOUND,
                code='profile_not_found',
            )

        if user.account_status == User.AccountStatus.SUSPENDED:
            return _error(
                'Your account has been suspended. Please contact your administrator.',
                status.HTTP_403_FORBIDDEN,
                code='account_suspended',
            )

        if user.account_status == User.AccountStatus.DISABLED or (
            user.account_status == User.AccountStatus.ACTIVE and not user.is_active
        ):
            return _error(
                'Your account has been disabled. Please contact your administrator.',
                status.HTTP_403_FORBIDDEN,
                code='account_disabled',
            )

        if user.account_status == User.AccountStatus.REJECTED:
            return _error(
                'Your registration request was not approved. Please contact your manager or administrator.',
                status.HTTP_403_FORBIDDEN,
                code='account_rejected',
            )

        if user.account_status == User.AccountStatus.PENDING_APPROVAL:
            return Response(
                {
                    'success': False,
                    'code': 'account_pending_approval',
                    'message': 'Your account is awaiting manager approval.',
                    'data': {
                        'status': user.account_status,
                        'user': UserSerializer(user).data,
                    },
                    'errors': {'account': ['Awaiting manager approval.']},
                },
                status=status.HTTP_403_FORBIDDEN,
            )

        if user.account_status == User.AccountStatus.PENDING_VERIFICATION:
            otp_sent = False
            otp_meta: dict = {}
            message = 'Please complete email and phone verification before signing in.'
            email_configured = is_email_delivery_configured()

            if not user.email_verified and email_configured:
                try:
                    otp_meta = issue_email_otp(user, ip_address=_client_ip(request))
                    otp_sent = True
                    message = 'A 6-digit verification code has been sent to your email. Enter it below to continue.'
                except OTPCooldownError as exc:
                    otp_meta = {'retry_after_seconds': exc.retry_after}
                    message = str(exc)
                except OTPRateLimitError as exc:
                    message = str(exc)
                except (EmailDeliveryNotConfiguredError, EmailDeliveryFailedError) as exc:
                    message = str(exc)

            return Response(
                {
                    'success': False,
                    'code': 'account_pending_verification',
                    'message': message,
                    'data': {
                        'status': user.account_status,
                        'email_verified': user.email_verified,
                        'phone_verified': user.phone_verified,
                        'otp_sent': otp_sent,
                        'email_service_configured': email_configured,
                        **otp_meta,
                        'user': UserSerializer(user).data,
                    },
                    'errors': {'account': ['Verification incomplete.']},
                },
                status=status.HTTP_403_FORBIDDEN,
            )

        user.last_login = timezone.now()
        user.save(update_fields=['last_login'])

        if user.must_change_password:
            return _success(
                'Password change required before accessing your workspace.',
                data={'user': UserSerializer(user).data, 'must_change_password': True},
            )

        return _success(
            'Signed in successfully.',
            data={'user': UserSerializer(user).data},
        )


class LogoutView(APIView):
    """POST /api/auth/logout/"""

    authentication_classes = [SessionProfileFirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]

    def post(self, request):
        revoked = False
        firebase_uid = getattr(request, 'firebase_uid', None) or request.user.firebase_uid
        if firebase_uid:
            try:
                revoked = revoke_firebase_refresh_tokens(firebase_uid)
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                revoked = False

        return _success('Signed out successfully.', data={'tokens_revoked': revoked})


class CurrentUserView(APIView):
    """GET/PATCH /api/auth/me/"""

    authentication_classes = [FirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        return _success('User profile retrieved.', data=UserSerializer(request.user).data)

    def patch(self, request):
        serializer = SelfProfileUpdateSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Invalid profile details.',
                status.HTTP_400_BAD_REQUEST,
                errors=serializer.errors,
            )

        full_name = serializer.validated_data['full_name']
        first_name, last_name = split_full_name(full_name)
        user: User = request.user
        previous_name = user.display_name
        user.full_name = full_name
        user.first_name = first_name
        user.last_name = last_name
        user.save(update_fields=['full_name', 'first_name', 'last_name', 'updated_at'])
        record_audit_log(
            action=AuditLog.Action.USER_UPDATED,
            actor=user,
            target_user=user,
            previous_value={'full_name': previous_name},
            new_value={'full_name': full_name},
            ip_address=_client_ip(request),
        )
        return _success('Profile updated successfully.', data=UserSerializer(user).data)


class UserViewSet(viewsets.ModelViewSet):
    """
    User, Account Status, Password Reset, and Audit Log Management ViewSet.
    - Admin & Manager: list, retrieve, search, summary, managers, audit logs,
      link/unlink staff profile, activate, suspend, deactivate, reset password
      (Managers can only mutate standard USER accounts, never ADMIN/MANAGER accounts).
    - Admin ONLY: create, destroy, promote, demote, and role assignment.
    """

    queryset = User.objects.all().order_by('-date_joined')
    permission_classes = [IsManagerOrAdmin]

    def get_permissions(self):
        if self.action in ['create', 'destroy', 'promote', 'demote', 'role']:
            return [IsAdminRole()]
        return [IsManagerOrAdmin()]

    @staticmethod
    def _is_admin_actor(user: User) -> bool:
        return bool(user.is_superuser or user.role == User.Role.ADMIN)

    def _ensure_can_manage_target(self, actor: User, target: User) -> Response | None:
        if self._is_admin_actor(actor):
            return None
        if target.role != User.Role.USER:
            return _error(
                'Managers can only manage standard User accounts.',
                status.HTTP_403_FORBIDDEN,
                code='permission_denied',
            )
        return None

    def get_serializer_class(self):
        if self.action == 'create':
            return AdminUserCreateSerializer
        if self.action in ['update', 'partial_update']:
            return AdminUserUpdateSerializer
        return UserSerializer

    def get_queryset(self):
        qs = super().get_queryset()
        search = self.request.query_params.get('search', '').strip()
        if search:
            qs = qs.filter(
                Q(full_name__icontains=search)
                | Q(first_name__icontains=search)
                | Q(last_name__icontains=search)
                | Q(email__icontains=search)
                | Q(phone__icontains=search)
                | Q(username__icontains=search)
            )

        role = self.request.query_params.get('role', '').strip().upper()
        if role in dict(User.Role.choices):
            qs = qs.filter(role=role)

        account_status = self.request.query_params.get('account_status', '').strip().upper()
        if account_status in dict(User.AccountStatus.choices):
            qs = qs.filter(account_status=account_status)

        return qs

    def perform_create(self, serializer):
        user = serializer.save()
        record_audit_log(
            action=AuditLog.Action.USER_CREATED,
            actor=self.request.user,
            target_user=user,
            new_value={'role': user.role, 'account_status': user.account_status, 'email': user.email},
            ip_address=_client_ip(self.request),
        )

    def update(self, request, *args, **kwargs):
        target = self.get_object()
        denied = self._ensure_can_manage_target(request.user, target)
        if denied is not None:
            return denied

        if not self._is_admin_actor(request.user) and 'role' in request.data:
            requested_role = str(request.data.get('role') or '').strip().upper()
            if requested_role and requested_role != target.role:
                return _error(
                    'Only Admins can change user roles.',
                    status.HTTP_403_FORBIDDEN,
                    code='permission_denied',
                )
        return super().update(request, *args, **kwargs)

    def perform_update(self, serializer):
        instance = self.get_object()
        prev_staff_id = getattr(getattr(instance, 'staff_profile', None), 'id', None)
        prev = {
            'role': instance.role,
            'account_status': instance.account_status,
            'full_name': instance.display_name,
        }
        has_staff_link = 'staff_id' in serializer.validated_data
        new_staff_id = serializer.validated_data.get('staff_id') if has_staff_link else prev_staff_id
        user = serializer.save()
        new = {
            'role': user.role,
            'account_status': user.account_status,
            'full_name': user.display_name,
        }
        if has_staff_link and prev_staff_id != new_staff_id:
            prev['staff_id'] = prev_staff_id
            new['staff_id'] = new_staff_id
        if prev['role'] != new['role']:
            action_name = (
                AuditLog.Action.MANAGER_PROMOTED
                if prev['role'] == User.Role.USER and new['role'] == User.Role.MANAGER
                else AuditLog.Action.MANAGER_DEMOTED
                if prev['role'] == User.Role.MANAGER and new['role'] == User.Role.USER
                else AuditLog.Action.ROLE_CHANGED
            )
        else:
            action_name = AuditLog.Action.USER_UPDATED

        record_audit_log(
            action=action_name,
            actor=self.request.user,
            target_user=user,
            previous_value=prev,
            new_value=new,
            ip_address=_client_ip(self.request),
        )

    def destroy(self, request, *args, **kwargs):
        target = self.get_object()
        if target.pk == request.user.pk:
            return _error(
                'You cannot delete your own administrator account.',
                status.HTTP_400_BAD_REQUEST,
                code='cannot_delete_self',
            )
        return super().destroy(request, *args, **kwargs)

    @action(detail=False, methods=['get'], permission_classes=[IsManagerOrAdmin])
    def summary(self, request):
        qs = User.objects.all()
        return _success(
            'User statistics retrieved.',
            data={
                'total_users': qs.filter(role=User.Role.USER).count(),
                'total_managers': qs.filter(role=User.Role.MANAGER).count(),
                'total_admins': qs.filter(role=User.Role.ADMIN).count(),
                'total_accounts': qs.count(),
                'active_accounts': qs.filter(account_status=User.AccountStatus.ACTIVE, is_active=True).count(),
                'suspended_accounts': qs.filter(account_status=User.AccountStatus.SUSPENDED).count(),
                'disabled_accounts': qs.filter(account_status=User.AccountStatus.DISABLED).count(),
                'pending_accounts': qs.filter(account_status=User.AccountStatus.PENDING_VERIFICATION).count(),
            },
        )

    @action(detail=False, methods=['get'], permission_classes=[IsManagerOrAdmin])
    def managers(self, request):
        qs = self.get_queryset().filter(role=User.Role.MANAGER)
        serializer = UserSerializer(qs, many=True)
        return _success('Managers retrieved.', data=serializer.data)

    @action(detail=False, methods=['get'], url_path='audit-logs', permission_classes=[IsManagerOrAdmin])
    def audit_logs(self, request):
        qs = AuditLog.objects.select_related('actor', 'target_user').all()
        action_filter = request.query_params.get('action', '').strip().upper()
        if action_filter:
            qs = qs.filter(action=action_filter)
        page = self.paginate_queryset(qs)
        if page is not None:
            serializer = AuditLogSerializer(page, many=True)
            return self.get_paginated_response(serializer.data)
        return _success('Audit logs retrieved.', data=AuditLogSerializer(qs[:100], many=True).data)

    @action(detail=True, methods=['get'], url_path='audit-logs', permission_classes=[IsManagerOrAdmin])
    def user_audit_logs(self, request, pk=None):
        user = self.get_object()
        qs = AuditLog.objects.select_related('actor', 'target_user').filter(target_user=user)
        return _success('User audit history retrieved.', data=AuditLogSerializer(qs[:100], many=True).data)

    @action(detail=True, methods=['post'], permission_classes=[IsAdminRole])
    def promote(self, request, pk=None):
        """Promotes an existing USER to MANAGER."""
        user = self.get_object()
        if user.role == User.Role.ADMIN:
            return _error('Cannot promote an Admin account to Manager.', status.HTTP_400_BAD_REQUEST)
        if user.role == User.Role.MANAGER:
            return _success('User is already a Manager.', data=UserSerializer(user).data)

        prev_role = user.role
        user.role = User.Role.MANAGER
        user.save(update_fields=['role', 'updated_at'])
        record_audit_log(
            action=AuditLog.Action.MANAGER_PROMOTED,
            actor=request.user,
            target_user=user,
            previous_value={'role': prev_role},
            new_value={'role': user.role},
            ip_address=_client_ip(request),
        )
        return _success(
            f'{user.display_name} has been promoted to Manager.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], permission_classes=[IsAdminRole])
    def demote(self, request, pk=None):
        """Demotes an existing MANAGER to USER."""
        user = self.get_object()
        if user.role == User.Role.ADMIN:
            return _error('Cannot demote an Admin account using this action.', status.HTTP_400_BAD_REQUEST)
        if user.role == User.Role.USER:
            return _success('Account is already a standard User.', data=UserSerializer(user).data)

        prev_role = user.role
        user.role = User.Role.USER
        user.save(update_fields=['role', 'updated_at'])
        record_audit_log(
            action=AuditLog.Action.MANAGER_DEMOTED,
            actor=request.user,
            target_user=user,
            previous_value={'role': prev_role},
            new_value={'role': user.role},
            ip_address=_client_ip(request),
        )
        return _success(
            f'{user.display_name} has been demoted to User.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def activate(self, request, pk=None):
        user = self.get_object()
        denied = self._ensure_can_manage_target(request.user, user)
        if denied is not None:
            return denied
        prev_status = user.account_status
        user.account_status = User.AccountStatus.ACTIVE
        user.is_active = True
        user.save(update_fields=['account_status', 'is_active', 'updated_at'])
        record_audit_log(
            action=AuditLog.Action.ACCOUNT_ACTIVATED,
            actor=request.user,
            target_user=user,
            previous_value={'account_status': prev_status},
            new_value={'account_status': user.account_status},
            ip_address=_client_ip(request),
        )
        return _success(
            f'{user.display_name} has been activated.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def suspend(self, request, pk=None):
        user = self.get_object()
        denied = self._ensure_can_manage_target(request.user, user)
        if denied is not None:
            return denied
        if user.pk == request.user.pk:
            return _error(
                'You cannot suspend your own administrator account.',
                status.HTTP_400_BAD_REQUEST,
                code='cannot_suspend_self',
            )
        prev_status = user.account_status
        user.account_status = User.AccountStatus.SUSPENDED
        user.is_active = False
        user.save(update_fields=['account_status', 'is_active', 'updated_at'])

        if user.firebase_uid:
            try:
                revoke_firebase_refresh_tokens(user.firebase_uid)
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                pass

        record_audit_log(
            action=AuditLog.Action.ACCOUNT_SUSPENDED,
            actor=request.user,
            target_user=user,
            previous_value={'account_status': prev_status},
            new_value={'account_status': user.account_status},
            ip_address=_client_ip(request),
        )
        return _success(
            f'{user.display_name} has been suspended.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def deactivate(self, request, pk=None):
        user = self.get_object()
        denied = self._ensure_can_manage_target(request.user, user)
        if denied is not None:
            return denied
        if user.pk == request.user.pk:
            return _error(
                'You cannot deactivate your own administrator account.',
                status.HTTP_400_BAD_REQUEST,
                code='cannot_deactivate_self',
            )
        prev_status = user.account_status
        user.account_status = User.AccountStatus.DISABLED
        user.is_active = False
        user.save(update_fields=['account_status', 'is_active', 'updated_at'])

        if user.firebase_uid:
            try:
                revoke_firebase_refresh_tokens(user.firebase_uid)
                set_firebase_user_disabled(user.firebase_uid, disabled=True)
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                pass

        record_audit_log(
            action=AuditLog.Action.ACCOUNT_DEACTIVATED,
            actor=request.user,
            target_user=user,
            previous_value={'account_status': prev_status},
            new_value={'account_status': user.account_status},
            ip_address=_client_ip(request),
        )
        return _success(
            f'{user.display_name} has been deactivated.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], permission_classes=[IsAdminRole])
    def role(self, request, pk=None):
        user = self.get_object()
        serializer = RoleUpdateSerializer(data=request.data)
        if not serializer.is_valid():
            return _error('Invalid role specified.', status.HTTP_400_BAD_REQUEST, errors=serializer.errors)

        new_role = serializer.validated_data['role']
        if user.pk == request.user.pk and new_role != User.Role.ADMIN:
            return _error(
                'You cannot remove your own Administrator role.',
                status.HTTP_400_BAD_REQUEST,
                code='cannot_demote_self',
            )

        prev_role = user.role
        if prev_role == new_role:
            return _success(f'User already has the {user.get_role_display()} role.', data=UserSerializer(user).data)

        user.role = new_role
        user.save(update_fields=['role', 'updated_at'])

        action_name = (
            AuditLog.Action.MANAGER_PROMOTED
            if prev_role == User.Role.USER and new_role == User.Role.MANAGER
            else AuditLog.Action.MANAGER_DEMOTED
            if prev_role == User.Role.MANAGER and new_role == User.Role.USER
            else AuditLog.Action.ROLE_CHANGED
        )
        record_audit_log(
            action=action_name,
            actor=request.user,
            target_user=user,
            previous_value={'role': prev_role},
            new_value={'role': new_role},
            ip_address=_client_ip(request),
        )
        return _success(
            f'Role updated to {user.get_role_display()}.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], url_path='reset-password', permission_classes=[IsManagerOrAdmin])
    def reset_password(self, request, pk=None):
        """Initiates Firebase password recovery for a user (never logs tokens or reset links)."""
        user = self.get_object()
        denied = self._ensure_can_manage_target(request.user, user)
        if denied is not None:
            return denied
        if not user.email:
            return _error('This account does not have an email address.', status.HTTP_400_BAD_REQUEST)

        try:
            generate_password_reset_link(user.email)
        except FirebaseNotConfiguredError as exc:
            return _error(str(exc), status.HTTP_503_SERVICE_UNAVAILABLE, code='firebase_not_configured')
        except FirebaseServiceError as exc:
            return _error(str(exc), status.HTTP_503_SERVICE_UNAVAILABLE, code='firebase_unavailable')

        record_audit_log(
            action=AuditLog.Action.PASSWORD_RESET_INITIATED,
            actor=request.user,
            target_user=user,
            ip_address=_client_ip(request),
            metadata={'email': user.email},
        )
        return _success(
            f'Password recovery initiated for {user.email}. The user can also reset their password from the Sign In screen.',
            data={'email': user.email},
        )


class RegistrationRequestViewSet(viewsets.ReadOnlyModelViewSet):
    """
    Manager/Admin registration review queue:
    - GET /api/onboarding/registrations/ (?status=PENDING|APPROVED|REJECTED)
    - GET /api/onboarding/registrations/{id}/
    - POST /api/onboarding/registrations/{id}/approve/
    - POST /api/onboarding/registrations/{id}/reject/
    """

    queryset = RegistrationRequest.objects.select_related(
        'user',
        'approved_department',
        'approved_shift',
        'staff',
        'reviewed_by',
    ).all()
    serializer_class = RegistrationRequestSerializer
    permission_classes = [IsManagerOrAdmin]

    def get_queryset(self):
        qs = super().get_queryset()
        status_param = (self.request.query_params.get('status') or '').strip().upper()
        if status_param:
            qs = qs.filter(status=status_param)
        return qs

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def approve(self, request, pk=None):
        serializer = RegistrationApproveSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Please check the approval staff details.',
                status.HTTP_400_BAD_REQUEST,
                code='validation_error',
                errors=serializer.errors,
            )

        v = serializer.validated_data
        now = timezone.now()

        with transaction.atomic():
            reg_req = (
                RegistrationRequest.objects.select_for_update()
                .select_related('user')
                .get(pk=pk)
            )
            if reg_req.status != RegistrationRequest.Status.PENDING:
                return _error(
                    f'Registration request has already been {reg_req.status.lower()}.',
                    status.HTTP_400_BAD_REQUEST,
                    code='already_reviewed',
                )

            applicant = User.objects.select_for_update().get(pk=reg_req.user_id)
            if Staff.objects.filter(user=applicant).exists():
                return _error(
                    'A staff record is already linked to this user account.',
                    status.HTTP_409_CONFLICT,
                    code='staff_already_linked',
                )

            staff = Staff(
                user=applicant,
                employee_code=v['employee_code'],
                full_name=reg_req.full_name,
                phone=v.get('phone') or reg_req.phone,
                joining_date=v.get('joining_date') or timezone.localdate(),
                department=v['department'],
                designation=v['designation'],
                shift=v.get('shift'),
                salary_type=v.get('salary_type', Staff.SalaryType.MONTHLY),
                monthly_salary=v.get('monthly_salary', 0),
                status=Staff.Status.ACTIVE,
            )
            staff._changed_by = request.user
            staff._initial_salary_reason = 'Registration approval'
            staff.save()

            applicant.role = User.Role.USER
            applicant.account_status = User.AccountStatus.ACTIVE
            applicant.is_active = True
            applicant.must_change_password = False
            applicant.approved_by = request.user
            applicant.approved_at = now
            applicant.save(
                update_fields=[
                    'role',
                    'account_status',
                    'is_active',
                    'must_change_password',
                    'approved_by',
                    'approved_at',
                    'updated_at',
                ]
            )

            reg_req.status = RegistrationRequest.Status.APPROVED
            reg_req.approved_employee_code = staff.employee_code
            reg_req.approved_department = staff.department
            reg_req.approved_shift = staff.shift
            reg_req.approved_designation = staff.designation
            reg_req.staff = staff
            reg_req.reviewed_by = request.user
            reg_req.reviewed_at = now
            reg_req.manager_notes = v.get('manager_notes', '')
            reg_req.save()

            Notification.objects.filter(
                related_request=reg_req,
                notification_type=Notification.Type.REGISTRATION_PENDING,
                is_read=False,
            ).update(is_read=True, read_at=now)

            record_audit_log(
                action=AuditLog.Action.REGISTRATION_APPROVED,
                actor=request.user,
                target_user=applicant,
                new_value={'account_status': applicant.account_status, 'staff_id': staff.id},
                ip_address=_client_ip(request),
            )
            notify_user_of_approval(applicant, staff, reg_req)

        return _success(
            f'{applicant.display_name} approved and linked to staff {staff.employee_code}.',
            data={
                'registration': RegistrationRequestSerializer(reg_req).data,
                'user': UserSerializer(applicant).data,
                'staff_id': staff.id,
                'employee_code': staff.employee_code,
            },
        )

    @action(detail=True, methods=['post'], permission_classes=[IsManagerOrAdmin])
    def reject(self, request, pk=None):
        serializer = RegistrationRejectSerializer(data=request.data)
        if not serializer.is_valid():
            return _error('Invalid rejection request.', status.HTTP_400_BAD_REQUEST, errors=serializer.errors)

        notes = serializer.validated_data.get('manager_notes', '')
        now = timezone.now()

        with transaction.atomic():
            reg_req = (
                RegistrationRequest.objects.select_for_update()
                .select_related('user')
                .get(pk=pk)
            )
            if reg_req.status != RegistrationRequest.Status.PENDING:
                return _error(
                    f'Registration request has already been {reg_req.status.lower()}.',
                    status.HTTP_400_BAD_REQUEST,
                    code='already_reviewed',
                )

            applicant = User.objects.select_for_update().get(pk=reg_req.user_id)
            applicant.account_status = User.AccountStatus.REJECTED
            applicant.is_active = False
            applicant.rejected_by = request.user
            applicant.rejected_at = now
            applicant.save(update_fields=['account_status', 'is_active', 'rejected_by', 'rejected_at', 'updated_at'])

            reg_req.status = RegistrationRequest.Status.REJECTED
            reg_req.reviewed_by = request.user
            reg_req.reviewed_at = now
            reg_req.manager_notes = notes
            reg_req.save()

            Notification.objects.filter(
                related_request=reg_req,
                notification_type=Notification.Type.REGISTRATION_PENDING,
                is_read=False,
            ).update(is_read=True, read_at=now)

            record_audit_log(
                action=AuditLog.Action.REGISTRATION_REJECTED,
                actor=request.user,
                target_user=applicant,
                new_value={'account_status': applicant.account_status},
                ip_address=_client_ip(request),
            )
            notify_user_of_rejection(applicant, reg_req)

        if applicant.firebase_uid:
            try:
                revoke_firebase_refresh_tokens(applicant.firebase_uid)
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                pass

        return _success(
            f'Registration request for {applicant.display_name} rejected.',
            data={'registration': RegistrationRequestSerializer(reg_req).data},
        )


class ManagerProvisionUserView(APIView):
    """
    POST /api/onboarding/users/create/
    Flow B: Manager/Admin directly provisions a Firebase email/password user (with temporary password)
    plus linked Django User (role=USER, account_status=ACTIVE, must_change_password=True) and Staff record.
    Idempotent by operation_id / Idempotency-Key and performs compensating Firebase deletion on DB failure.
    """

    permission_classes = [IsManagerOrAdmin]

    def post(self, request):
        operation_id = (
            request.headers.get('Idempotency-Key')
            or request.data.get('operation_id')
            or ''
        ).strip()
        payload_hash = _provisioning_payload_hash(request.data)

        if operation_id:
            existing_op = (
                UserProvisioningOperation.objects.select_related('created_user', 'created_staff')
                .filter(operation_id=operation_id)
                .first()
            )
            if existing_op is not None:
                if existing_op.payload_hash != payload_hash:
                    return _error(
                        'Idempotency key already used for a different user creation request.',
                        status.HTTP_409_CONFLICT,
                        code='idempotency_conflict',
                    )
                if (
                    existing_op.status == UserProvisioningOperation.Status.SUCCEEDED
                    and existing_op.created_user is not None
                    and existing_op.created_staff is not None
                ):
                    return _success(
                        'User and staff record already created.',
                        data={
                            'user': UserSerializer(existing_op.created_user).data,
                            'staff_id': existing_op.created_staff.id,
                            'employee_code': existing_op.created_staff.employee_code,
                            'idempotent_replay': True,
                        },
                        http_status=status.HTTP_200_OK,
                    )
                if existing_op.status == UserProvisioningOperation.Status.STARTED:
                    return _error(
                        'This provisioning request is currently in progress. Please wait and try again.',
                        status.HTTP_409_CONFLICT,
                        code='operation_in_progress',
                    )
                return _error(
                    'This operation ID failed previously and was rolled back. Please submit with a new attempt.',
                    status.HTTP_409_CONFLICT,
                    code='operation_previously_failed',
                )

        serializer = ManagerCreateUserSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Please check the user and staff details.',
                status.HTTP_400_BAD_REQUEST,
                code='validation_error',
                errors=serializer.errors,
            )

        v = serializer.validated_data
        op_record: UserProvisioningOperation | None = None
        if operation_id:
            try:
                op_record = UserProvisioningOperation.objects.create(
                    operation_id=operation_id,
                    initiated_by=request.user,
                    payload_hash=payload_hash,
                    email=v['email'],
                    employee_code=v['employee_code'],
                    status=UserProvisioningOperation.Status.STARTED,
                )
            except IntegrityError:
                return _error(
                    'A concurrent request with this operation ID is already running.',
                    status.HTTP_409_CONFLICT,
                    code='operation_in_progress',
                )

        temp_password = v.pop('temporary_password')
        try:
            fb_user = create_firebase_user(
                email=v['email'],
                password=temp_password,
                display_name=v['full_name'],
                phone_number=v['phone'],
            )
        except Exception as exc:
            err_type = type(exc).__name__
            if op_record is not None:
                op_record.status = UserProvisioningOperation.Status.COMPENSATED
                op_record.error_summary = f'Firebase create error: {err_type}'
                op_record.save(update_fields=['status', 'error_summary', 'updated_at'])
            if 'EmailAlreadyExists' in err_type or 'PhoneNumberAlreadyExists' in err_type:
                return _error(
                    'An authentication account with this email or phone already exists in Firebase.',
                    status.HTTP_409_CONFLICT,
                    code='firebase_duplicate_identity',
                )
            if isinstance(exc, FirebaseNotConfiguredError):
                return _error(str(exc), status.HTTP_503_SERVICE_UNAVAILABLE, code='firebase_not_configured')
            logger.warning('Firebase user provisioning failed: %s', err_type)
            return _error(
                'Unable to create Firebase authentication account. Please verify configuration and retry.',
                status.HTTP_503_SERVICE_UNAVAILABLE,
                code='firebase_create_failed',
            )
        finally:
            temp_password = ''

        fb_uid = fb_user.uid
        now = timezone.now()
        first_name, last_name = split_full_name(v['full_name'])

        try:
            with transaction.atomic():
                user = User(
                    firebase_uid=fb_uid,
                    username=_generate_unique_username(v['email']),
                    email=v['email'],
                    full_name=v['full_name'],
                    first_name=first_name,
                    last_name=last_name,
                    phone=v['phone'],
                    role=User.Role.USER,
                    account_status=User.AccountStatus.ACTIVE,
                    is_active=True,
                    must_change_password=True,
                    email_verified=True,
                    email_verified_at=now,
                    phone_verified=bool(v['phone']),
                    phone_verified_at=now if v['phone'] else None,
                    approved_by=request.user,
                    approved_at=now,
                )
                user.set_unusable_password()
                user.save()

                staff = Staff(
                    user=user,
                    employee_code=v['employee_code'],
                    full_name=v['full_name'],
                    phone=v['phone'],
                    joining_date=v.get('joining_date') or timezone.localdate(),
                    department=v['department'],
                    designation=v['designation'],
                    shift=v.get('shift'),
                    salary_type=v.get('salary_type', Staff.SalaryType.MONTHLY),
                    monthly_salary=v.get('monthly_salary', 0),
                    status=Staff.Status.ACTIVE,
                )
                staff._changed_by = request.user
                staff._initial_salary_reason = 'Initial user provisioning'
                staff.save()

                if op_record is not None:
                    op_record.status = UserProvisioningOperation.Status.SUCCEEDED
                    op_record.firebase_uid = fb_uid
                    op_record.created_user = user
                    op_record.created_staff = staff
                    op_record.save(
                        update_fields=[
                            'status',
                            'firebase_uid',
                            'created_user',
                            'created_staff',
                            'updated_at',
                        ]
                    )

                record_audit_log(
                    action=AuditLog.Action.USER_CREATED,
                    actor=request.user,
                    target_user=user,
                    new_value={'role': user.role, 'staff_id': staff.id, 'must_change_password': True},
                    ip_address=_client_ip(request),
                )
                notify_provisioned_user(user, staff)
        except Exception as exc:
            deleted = delete_firebase_user(fb_uid)
            comp_status = (
                UserProvisioningOperation.Status.COMPENSATED
                if deleted
                else UserProvisioningOperation.Status.COMPENSATION_FAILED
            )
            err_summary = f'DB persistence failed ({type(exc).__name__}); Firebase cleanup={deleted}'
            if op_record is not None:
                op_record.status = comp_status
                op_record.firebase_uid = fb_uid
                op_record.error_summary = err_summary
                op_record.save(update_fields=['status', 'firebase_uid', 'error_summary', 'updated_at'])
            else:
                UserProvisioningOperation.objects.create(
                    operation_id=f'auto-comp-{fb_uid}',
                    initiated_by=request.user,
                    payload_hash=payload_hash,
                    email=v['email'],
                    employee_code=v['employee_code'],
                    status=comp_status,
                    firebase_uid=fb_uid,
                    error_summary=err_summary,
                )
            logger.error('Provisioning DB rollback executed: %s', err_summary)
            return _error(
                'Failed to save employee record after authentication setup; changes were safely rolled back.',
                status.HTTP_409_CONFLICT if isinstance(exc, IntegrityError) else status.HTTP_500_INTERNAL_SERVER_ERROR,
                code='provisioning_rolled_back',
            )

        return _success(
            f'User and staff profile created for {staff.full_name} ({staff.employee_code}).',
            data={
                'user': UserSerializer(user).data,
                'staff_id': staff.id,
                'employee_code': staff.employee_code,
                'idempotent_replay': False,
            },
            http_status=status.HTTP_201_CREATED,
        )


class NotificationViewSet(viewsets.ReadOnlyModelViewSet):
    """
    Durable recipient-scoped notifications:
    - GET /api/notifications/
    - POST /api/notifications/{id}/read/
    - POST /api/notifications/mark_all_read/
    """

    serializer_class = NotificationSerializer
    permission_classes = [IsUserRoleOrAbove]

    def get_queryset(self):
        qs = Notification.objects.filter(recipient=self.request.user).order_by('-created_at')
        unread_only = (self.request.query_params.get('unread_only') or '').lower() in ('true', '1')
        if unread_only:
            qs = qs.filter(is_read=False)
        return qs

    @action(detail=True, methods=['post'], permission_classes=[IsUserRoleOrAbove])
    def read(self, request, pk=None):
        notif = self.get_object()
        if not notif.is_read:
            notif.is_read = True
            notif.read_at = timezone.now()
            notif.save(update_fields=['is_read', 'read_at'])
        return _success('Notification marked as read.', data=NotificationSerializer(notif).data)

    @action(detail=False, methods=['post'], permission_classes=[IsUserRoleOrAbove])
    def mark_all_read(self, request):
        now = timezone.now()
        updated = Notification.objects.filter(recipient=request.user, is_read=False).update(
            is_read=True,
            read_at=now,
        )
        return _success('All notifications marked as read.', data={'updated_count': updated})
