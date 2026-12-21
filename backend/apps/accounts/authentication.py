import logging

from django.contrib.auth.models import AnonymousUser
from rest_framework import authentication, exceptions

from .firebase_service import (
    FirebaseNotConfiguredError,
    FirebaseServiceError,
    InvalidFirebaseTokenError,
    verify_firebase_id_token,
)
from .models import User

logger = logging.getLogger(__name__)


def _extract_bearer_token(request) -> str | None:
    auth_header = authentication.get_authorization_header(request).split()
    if not auth_header:
        return None
    if auth_header[0].lower() != b'bearer':
        return None
    if len(auth_header) != 2:
        raise exceptions.AuthenticationFailed('Invalid Authorization header format.')
    try:
        return auth_header[1].decode('utf-8')
    except UnicodeDecodeError as exc:
        raise exceptions.AuthenticationFailed('Invalid Authorization header encoding.') from exc


class FirebaseAuthentication(authentication.BaseAuthentication):
    """
    DRF authentication class verifying Firebase ID tokens via Firebase Admin SDK
    and resolving the active PostgreSQL/Django User record by firebase_uid.
    """

    keyword = 'Bearer'
    allow_pending_user = False
    allow_missing_profile = False

    def authenticate_header(self, request):
        return self.keyword

    def authenticate(self, request):
        token = _extract_bearer_token(request)
        if token is None:
            return None

        try:
            claims = verify_firebase_id_token(token)
        except FirebaseNotConfiguredError as exc:
            logger.error('Firebase auth requested while Admin SDK is unconfigured.')
            raise exceptions.APIException(str(exc), code='firebase_not_configured') from exc
        except InvalidFirebaseTokenError as exc:
            raise exceptions.AuthenticationFailed(str(exc), code='invalid_firebase_token') from exc
        except FirebaseServiceError as exc:
            raise exceptions.APIException(str(exc), code='firebase_unavailable') from exc

        firebase_uid = claims['uid']
        request.firebase_claims = claims
        request.firebase_uid = firebase_uid

        user = User.objects.filter(firebase_uid=firebase_uid).first()
        if user is None:
            if self.allow_missing_profile:
                return (AnonymousUser(), claims)
            raise exceptions.AuthenticationFailed(
                'No application profile found for this account. Please complete registration.',
                code='profile_not_found',
            )

        if user.account_status == User.AccountStatus.SUSPENDED:
            raise exceptions.PermissionDenied(
                'Your account has been suspended. Please contact your administrator.',
                code='account_suspended',
            )

        if user.account_status == User.AccountStatus.DISABLED:
            raise exceptions.PermissionDenied(
                'This account has been disabled. Please contact your administrator.',
                code='account_disabled',
            )

        if user.account_status == User.AccountStatus.PENDING_VERIFICATION:
            if not self.allow_pending_user:
                raise exceptions.PermissionDenied(
                    'Account verification is incomplete. Please verify your email and phone number.',
                    code='account_pending_verification',
                )
            return (user, claims)

        if not user.is_active:
            raise exceptions.PermissionDenied(
                'This account is inactive. Please contact your administrator.',
                code='account_disabled',
            )

        return (user, claims)


class PendingOrActiveFirebaseAuthentication(FirebaseAuthentication):
    """
    Allows authenticated Firebase users whose profile is still PENDING_VERIFICATION
    to access ONLY onboarding endpoints (email OTP verify/resend, phone sync, auth status).
    Still strictly blocks DISABLED accounts.
    """

    allow_pending_user = True
    allow_missing_profile = False


class RegistrationInitFirebaseAuthentication(FirebaseAuthentication):
    """
    Used exclusively by /api/auth/register/init/ and /api/auth/status/ so a freshly
    created Firebase email/password user can initialize or check their Django profile.
    """

    allow_pending_user = True
    allow_missing_profile = True
