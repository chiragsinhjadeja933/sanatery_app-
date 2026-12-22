import json
import logging
import os
import threading
from typing import Any

import firebase_admin
from firebase_admin import auth as firebase_auth
from firebase_admin import credentials
from firebase_admin import messaging as firebase_messaging
from django.conf import settings

logger = logging.getLogger(__name__)

_init_lock = threading.Lock()
_initialized_app = None


class FirebaseServiceError(Exception):
    """Base exception for Firebase Admin SDK operations."""


class FirebaseNotConfiguredError(FirebaseServiceError):
    """Raised when Firebase Admin credentials are missing or invalid."""


class InvalidFirebaseTokenError(FirebaseServiceError):
    """Raised when a Firebase ID token fails signature, expiry, audience, or issuer verification."""


class RevokedFirebaseTokenError(InvalidFirebaseTokenError):
    """Raised when a Firebase ID token has been revoked or user is disabled in Firebase."""


def _load_credential():
    cred_json = getattr(settings, 'FIREBASE_CREDENTIALS_JSON', '')
    cred_path = getattr(settings, 'FIREBASE_SERVICE_ACCOUNT_PATH', '')
    gac_path = os.getenv('GOOGLE_APPLICATION_CREDENTIALS', '').strip()

    if cred_json:
        try:
            data = json.loads(cred_json)
        except json.JSONDecodeError as exc:
            raise FirebaseNotConfiguredError('FIREBASE_CREDENTIALS_JSON contains invalid JSON.') from exc
        return credentials.Certificate(data)

    resolved_path = cred_path or gac_path
    if resolved_path:
        if not os.path.isfile(resolved_path):
            raise FirebaseNotConfiguredError(
                'Firebase service account credential file was not found at the configured path.'
            )
        return credentials.Certificate(resolved_path)

    raise FirebaseNotConfiguredError(
        'Firebase Admin SDK credentials are not configured. Set FIREBASE_SERVICE_ACCOUNT_PATH '
        'or FIREBASE_CREDENTIALS_JSON on the backend.'
    )


def get_firebase_app():
    """Returns the initialized Firebase Admin app singleton, raising if unconfigured."""
    global _initialized_app
    if _initialized_app is not None:
        return _initialized_app

    with _init_lock:
        if _initialized_app is not None:
            return _initialized_app
        try:
            _initialized_app = firebase_admin.get_app()
            return _initialized_app
        except ValueError:
            pass

        cred = _load_credential()
        project_id = getattr(settings, 'FIREBASE_PROJECT_ID', 'sanatery-app')
        options = {'projectId': project_id} if project_id else None
        _initialized_app = firebase_admin.initialize_app(cred, options=options)
        logger.info('Firebase Admin SDK initialized for project %s', project_id)
        return _initialized_app


def is_firebase_configured() -> bool:
    try:
        get_firebase_app()
        return True
    except FirebaseNotConfiguredError:
        return False


def verify_firebase_id_token(id_token: str, check_revoked: bool | None = None) -> dict[str, Any]:
    """
    Verifies a Firebase ID token signature, expiry, audience/project, issuer, and revocation status.
    Returns decoded claims dictionary containing at least 'uid'.
    """
    if not id_token or not isinstance(id_token, str):
        raise InvalidFirebaseTokenError('Missing Firebase authentication token.')

    app = get_firebase_app()
    should_check_revoked = (
        getattr(settings, 'FIREBASE_CHECK_REVOKED', True)
        if check_revoked is None
        else check_revoked
    )
    expected_project = getattr(settings, 'FIREBASE_PROJECT_ID', 'sanatery-app')

    try:
        claims = firebase_auth.verify_id_token(
            id_token,
            app=app,
            check_revoked=should_check_revoked,
        )
    except firebase_auth.RevokedIdTokenError as exc:
        raise RevokedFirebaseTokenError('Your session has been revoked. Please sign in again.') from exc
    except firebase_auth.UserDisabledError as exc:
        raise RevokedFirebaseTokenError('This authentication account has been disabled.') from exc
    except firebase_auth.ExpiredIdTokenError as exc:
        raise InvalidFirebaseTokenError('Your session has expired. Please sign in again.') from exc
    except (firebase_auth.InvalidIdTokenError, ValueError) as exc:
        raise InvalidFirebaseTokenError('Invalid authentication token.') from exc
    except Exception as exc:
        logger.warning('Unexpected error verifying Firebase ID token: %s', type(exc).__name__)
        raise FirebaseServiceError('Authentication service is temporarily unavailable.') from exc

    uid = claims.get('uid') or claims.get('sub')
    if not uid:
        raise InvalidFirebaseTokenError('Authentication token missing user identifier.')

    if expected_project:
        expected_issuer = f'https://securetoken.google.com/{expected_project}'
        if claims.get('aud') != expected_project or claims.get('iss') != expected_issuer:
            raise InvalidFirebaseTokenError('Authentication token does not match this project.')

    claims['uid'] = uid
    return claims


def get_firebase_user(uid: str):
    """Fetches authoritative user record from Firebase Authentication."""
    app = get_firebase_app()
    try:
        return firebase_auth.get_user(uid, app=app)
    except firebase_auth.UserNotFoundError:
        return None
    except Exception as exc:
        logger.warning('Failed to fetch Firebase user record: %s', type(exc).__name__)
        raise FirebaseServiceError('Unable to verify identity with authentication provider.') from exc


def sync_firebase_email_verified(uid: str, email_verified: bool = True) -> bool:
    """Updates email_verified flag on the Firebase Auth user via Admin SDK."""
    app = get_firebase_app()
    try:
        firebase_auth.update_user(uid, email_verified=email_verified, app=app)
        return True
    except Exception as exc:
        logger.warning('Failed to sync email_verified to Firebase for uid=%s: %s', uid, type(exc).__name__)
        return False


def revoke_firebase_refresh_tokens(uid: str) -> bool:
    """Revokes all refresh tokens for a Firebase user (logout / account deactivation)."""
    app = get_firebase_app()
    try:
        firebase_auth.revoke_refresh_tokens(uid, app=app)
        return True
    except Exception as exc:
        logger.warning('Failed to revoke Firebase refresh tokens for uid=%s: %s', uid, type(exc).__name__)
        return False


def create_firebase_user(email: str, password: str, display_name: str = '', phone_number: str | None = None):
    """Creates a Firebase Auth user (used by server-side provisioning commands)."""
    app = get_firebase_app()
    kwargs: dict[str, Any] = {
        'email': email,
        'password': password,
        'email_verified': True,
        'app': app,
    }
    if display_name:
        kwargs['display_name'] = display_name
    if phone_number:
        kwargs['phone_number'] = phone_number
    return firebase_auth.create_user(**kwargs)


def get_firebase_user_by_email(email: str):
    """Fetches a Firebase Auth user by email, returning None if not found."""
    app = get_firebase_app()
    try:
        return firebase_auth.get_user_by_email(email, app=app)
    except firebase_auth.UserNotFoundError:
        return None
    except Exception as exc:
        logger.warning('Failed to lookup Firebase user by email: %s', type(exc).__name__)
        raise FirebaseServiceError('Unable to verify identity with authentication provider.') from exc


def generate_password_reset_link(email: str) -> str:
    """Generates a Firebase password reset link via Admin SDK. Caller must never log the link."""
    app = get_firebase_app()
    try:
        return firebase_auth.generate_password_reset_link(email, app=app)
    except Exception as exc:
        logger.warning('Failed to generate password reset link: %s', type(exc).__name__)
        raise FirebaseServiceError('Unable to generate password recovery link.') from exc


def delete_firebase_user(uid: str) -> bool:
    """Safely deletes a newly provisioned Firebase user during compensating rollback."""
    if not uid:
        return True
    app = get_firebase_app()
    try:
        firebase_auth.delete_user(uid, app=app)
        return True
    except firebase_auth.UserNotFoundError:
        return True
    except Exception as exc:
        logger.warning('Failed to delete Firebase user uid=%s: %s', uid, type(exc).__name__)
        return False


def set_firebase_user_disabled(uid: str, disabled: bool) -> bool:
    """Synchronizes disabled flag on Firebase Auth account when toggled by admin/manager."""
    if not uid:
        return False
    app = get_firebase_app()
    try:
        firebase_auth.update_user(uid, disabled=disabled, app=app)
        return True
    except Exception as exc:
        logger.warning('Failed to update Firebase disabled=%s for uid=%s: %s', disabled, uid, type(exc).__name__)
        return False


def send_fcm_push_notification(
    tokens: list[str],
    title: str,
    body: str,
    data: dict[str, str] | None = None,
) -> int:
    """Best-effort FCM multicast push notification; never raises out."""
    cleaned_tokens = [t.strip() for t in (tokens or []) if t and t.strip()]
    if not cleaned_tokens:
        return 0
    try:
        app = get_firebase_app()
        msg = firebase_messaging.MulticastMessage(
            notification=firebase_messaging.Notification(title=title, body=body),
            data={str(k): str(v) for k, v in (data or {}).items()},
            tokens=cleaned_tokens[:500],
        )
        batch_res = firebase_messaging.send_each_for_multicast(msg, app=app)
        return int(getattr(batch_res, 'success_count', 0))
    except Exception as exc:
        logger.warning('FCM push delivery skipped/failed: %s', type(exc).__name__)
        return 0
