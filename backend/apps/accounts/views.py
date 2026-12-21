import hashlib
import logging

from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.permissions import IsAdminRole, IsManagerOrAdmin, IsUserRoleOrAbove, is_operational_user
from apps.staff.models import Staff
from .authentication import (
    FirebaseAuthentication,
    PasswordChangeFirebaseAuthentication,
    RegistrationInitFirebaseAuthentication,
    SessionProfileFirebaseAuthentication,
)
from .firebase_service import (
    FirebaseNotConfiguredError,
    FirebaseServiceError,
    create_firebase_user,
    delete_firebase_user,
    revoke_firebase_refresh_tokens,
    set_firebase_user_disabled,
)
from .models import Notification, RegistrationRequest, User, UserProvisioningOperation
from .notifications_service import (
    notify_managers_and_admins_of_registration,
    notify_provisioned_user,
    notify_user_of_approval,
    notify_user_of_rejection,
)
from .serializers import (
    AdminUserCreateSerializer,
    AdminUserUpdateSerializer,
    ManagerCreateUserSerializer,
    NotificationSerializer,
    RegisterInitSerializer,
    RegistrationApproveSerializer,
    RegistrationRejectSerializer,
    RegistrationRequestSerializer,
    RoleUpdateSerializer,
    SelfProfileUpdateSerializer,
    UserSerializer,
    _generate_unique_username,
)
from .throttles import AuthRateThrottle
from .validators import normalize_email, normalize_phone_e164, split_full_name

logger = logging.getLogger(__name__)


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


class RegisterInitView(APIView):
    """
    POST /api/auth/register/init/ (or /api/auth/onboarding/)
    Flow A: Verifies Firebase ID token and creates or updates a PENDING_APPROVAL user
    and RegistrationRequest linked to firebase_uid, then notifies managers/admins.
    Never trusts client-supplied role or status and never accepts/stores passwords.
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
            return _error('An authenticated email address is required.', status.HTTP_400_BAD_REQUEST)
        if token_email and submitted_email and token_email != submitted_email:
            return _error(
                'Email address does not match your authenticated Firebase account.',
                status.HTTP_400_BAD_REQUEST,
                code='email_mismatch',
            )

        existing_by_uid = User.objects.filter(firebase_uid=firebase_uid).first()
        if existing_by_uid is not None:
            if existing_by_uid.account_status == User.AccountStatus.DISABLED:
                return _error(
                    'This account has been disabled. Please contact your administrator.',
                    status.HTTP_403_FORBIDDEN,
                    code='account_disabled',
                )
            if existing_by_uid.account_status == User.AccountStatus.REJECTED:
                return _error(
                    'Your registration request was not approved. Please contact your manager or administrator.',
                    status.HTTP_403_FORBIDDEN,
                    code='account_rejected',
                )
            if existing_by_uid.account_status == User.AccountStatus.ACTIVE:
                return _success(
                    'Account is already approved and active.',
                    data={
                        'status': existing_by_uid.account_status,
                        'user': UserSerializer(existing_by_uid).data,
                    },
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
                        account_status=User.AccountStatus.PENDING_APPROVAL,
                        is_active=False,
                        must_change_password=False,
                    )
                    user.set_unusable_password()
                    user.save()
                else:
                    user = existing_by_uid
                    user.full_name = full_name
                    user.first_name = first_name
                    user.last_name = last_name
                    user.phone = phone
                    user.email = email
                    user.role = User.Role.USER
                    user.account_status = User.AccountStatus.PENDING_APPROVAL
                    user.is_active = False
                    user.save(
                        update_fields=[
                            'full_name',
                            'first_name',
                            'last_name',
                            'phone',
                            'email',
                            'role',
                            'account_status',
                            'is_active',
                            'updated_at',
                        ]
                    )

                reg_req, created_req = RegistrationRequest.objects.update_or_create(
                    user=user,
                    defaults={
                        'firebase_uid': firebase_uid,
                        'full_name': full_name,
                        'email': email,
                        'phone': phone,
                        'status': RegistrationRequest.Status.PENDING,
                    },
                )
                if created_req:
                    notify_managers_and_admins_of_registration(reg_req)
        except IntegrityError:
            return _error(
                'An account with these details already exists.',
                status.HTTP_409_CONFLICT,
                code='duplicate_account',
            )

        http_status = status.HTTP_201_CREATED if existing_by_uid is None else status.HTTP_200_OK
        return _success(
            'Registration submitted and awaiting manager approval.',
            data={
                'status': user.account_status,
                'registration_request_id': reg_req.id,
                'user': UserSerializer(user).data,
            },
            http_status=http_status,
        )


class AuthStatusView(APIView):
    """
    GET /api/auth/status/
    Returns authoritative Firebase onboarding/account lifecycle status.
    Never exposes manager_notes or grants business data access.
    """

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
                    'must_change_password': False,
                    'user': None,
                },
            )

        return _success(
            'Account status retrieved.',
            data={
                'status': user.account_status,
                'must_change_password': user.must_change_password,
                'is_active': user.is_active,
                'user': UserSerializer(user).data,
            },
        )


class FirebaseLoginView(APIView):
    """
    POST /api/auth/login/ (or /api/login/)
    Verifies Firebase ID token against authoritative Django account state.
    Allows ACTIVE users (including first-login must_change_password=True so they
    can be routed to the mandatory password-change screen), while blocking
    PENDING_APPROVAL, REJECTED, and DISABLED accounts.
    """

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
                'Your registration request was not approved. Please contact your manager or administrator for assistance.',
                status.HTTP_403_FORBIDDEN,
                code='account_rejected',
            )

        if user.account_status in (User.AccountStatus.PENDING_APPROVAL, 'PENDING_VERIFICATION'):
            return Response(
                {
                    'success': False,
                    'code': 'account_pending_approval',
                    'message': 'Your registration is awaiting manager approval.',
                    'data': {
                        'status': user.account_status,
                        'user': UserSerializer(user).data,
                    },
                    'errors': {'account': ['Awaiting manager approval.']},
                },
                status=status.HTTP_403_FORBIDDEN,
            )

        user.last_login = timezone.now()
        user.save(update_fields=['last_login'])

        return _success(
            'Signed in successfully.',
            data={'user': UserSerializer(user).data},
        )


class PasswordChangedView(APIView):
    """
    POST /api/auth/password-changed/
    Clears must_change_password after the user updates their password via Firebase Auth client SDK.
    Never accepts or stores password values.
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
        return _success(
            'Password change confirmed. You now have access to your workspace.',
            data=UserSerializer(user).data,
        )


class LogoutView(APIView):
    """
    POST /api/auth/logout/
    Revokes Firebase refresh tokens when Admin SDK is configured.
    """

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
    """
    GET /api/me/ or /api/auth/me/ - returns the authenticated user's authoritative role & account status
    for the post-Firebase status router (PENDING_APPROVAL, REJECTED, DISABLED, must_change_password, ACTIVE).
    PATCH /api/me/ - requires operational ACTIVE account.
    """

    authentication_classes = [SessionProfileFirebaseAuthentication]
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        return _success('User profile retrieved.', data=UserSerializer(request.user).data)

    def patch(self, request):
        user: User = request.user
        if not is_operational_user(user):
            return _error(
                'Your account is not active for profile edits.',
                status.HTTP_403_FORBIDDEN,
                code='account_not_operational',
            )
        serializer = SelfProfileUpdateSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Invalid profile details.',
                status.HTTP_400_BAD_REQUEST,
                errors=serializer.errors,
            )

        full_name = serializer.validated_data['full_name']
        first_name, last_name = split_full_name(full_name)
        user.full_name = full_name
        user.first_name = first_name
        user.last_name = last_name
        user.save(update_fields=['full_name', 'first_name', 'last_name', 'updated_at'])
        return _success('Profile updated successfully.', data=UserSerializer(user).data)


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
    Idempotent by operation_id / Idempotency-Key and executes compensating Firebase deletion on DB failure.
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
                return _error(
                    str(exc),
                    status.HTTP_503_SERVICE_UNAVAILABLE,
                    code='firebase_not_configured',
                )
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
    Strictly scoped to request.user (IDOR protected).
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


class UserViewSet(viewsets.ModelViewSet):
    """
    Admin-only User & Role Management ViewSet.
    Only active ADMIN users can list, create, update, assign roles, or activate/deactivate accounts.
    """

    queryset = User.objects.all().order_by('-date_joined')
    permission_classes = [IsAdminRole]

    def get_serializer_class(self):
        if self.action == 'create':
            return AdminUserCreateSerializer
        if self.action in ['update', 'partial_update']:
            return AdminUserUpdateSerializer
        return UserSerializer

    def destroy(self, request, *args, **kwargs):
        target = self.get_object()
        if target.pk == request.user.pk:
            return _error(
                'You cannot delete your own administrator account.',
                status.HTTP_400_BAD_REQUEST,
                code='cannot_delete_self',
            )
        return super().destroy(request, *args, **kwargs)

    @action(detail=True, methods=['post'], permission_classes=[IsAdminRole])
    def activate(self, request, pk=None):
        user = self.get_object()
        user.account_status = User.AccountStatus.ACTIVE
        user.is_active = True
        user.save(update_fields=['account_status', 'is_active', 'updated_at'])
        if user.firebase_uid:
            try:
                set_firebase_user_disabled(user.firebase_uid, disabled=False)
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                pass
        return _success(
            f'{user.display_name} has been activated.',
            data=UserSerializer(user).data,
        )

    @action(detail=True, methods=['post'], permission_classes=[IsAdminRole])
    def deactivate(self, request, pk=None):
        user = self.get_object()
        if user.pk == request.user.pk:
            return _error(
                'You cannot deactivate your own administrator account.',
                status.HTTP_400_BAD_REQUEST,
                code='cannot_deactivate_self',
            )
        user.account_status = User.AccountStatus.DISABLED
        user.is_active = False
        user.save(update_fields=['account_status', 'is_active', 'updated_at'])

        if user.firebase_uid:
            try:
                revoke_firebase_refresh_tokens(user.firebase_uid)
                set_firebase_user_disabled(user.firebase_uid, disabled=True)
            except (FirebaseNotConfiguredError, FirebaseServiceError):
                pass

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

        user.role = new_role
        user.save(update_fields=['role', 'updated_at'])
        return _success(
            f'Role updated to {user.get_role_display()}.',
            data=UserSerializer(user).data,
        )
