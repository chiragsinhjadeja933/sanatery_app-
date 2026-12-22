import hashlib
import hmac
import json
import logging
import secrets
from datetime import timedelta
from urllib import error as urllib_error
from urllib import request as urllib_request

from django.conf import settings
from django.core.mail import send_mail
from django.db import transaction
from django.utils import timezone

from .models import EmailOTP, User

logger = logging.getLogger(__name__)


class OTPServiceError(Exception):
    """Base error for email OTP operations."""


class EmailDeliveryNotConfiguredError(OTPServiceError):
    """Raised when SMTP / email backend settings are not configured."""


class EmailDeliveryFailedError(OTPServiceError):
    """Raised when sending the OTP email fails at runtime."""


class OTPCooldownError(OTPServiceError):
    """Raised when OTP resend cooldown is active."""

    def __init__(self, message: str, retry_after: int):
        super().__init__(message)
        self.retry_after = retry_after


class OTPRateLimitError(OTPServiceError):
    """Raised when hourly OTP request limit is exceeded."""


class OTPVerificationError(OTPServiceError):
    """Raised when submitted OTP is invalid, expired, exhausted, or already used."""


def _generate_otp_code() -> str:
    return f'{secrets.randbelow(1_000_000):06d}'


def _hash_otp(otp_code: str, salt: str) -> str:
    key = settings.SECRET_KEY.encode('utf-8')
    message = f'{salt}:{otp_code}'.encode('utf-8')
    return hmac.new(key, message, hashlib.sha256).hexdigest()


def _clean_secret(value: str) -> str:
    """Strips accidental newlines, tabs, and spaces from pasted API keys."""
    return ''.join(str(value or '').split())


def _is_brevo_configured() -> bool:
    return bool(
        _clean_secret(getattr(settings, 'BREVO_API_KEY', ''))
        and getattr(settings, 'DEFAULT_FROM_EMAIL', '').strip()
    )


def is_email_delivery_configured() -> bool:
    if _is_brevo_configured():
        return True
    backend = getattr(settings, 'EMAIL_BACKEND', '')
    if backend in (
        'django.core.mail.backends.locmem.EmailBackend',
        'django.core.mail.backends.console.EmailBackend',
        'django.core.mail.backends.dummy.EmailBackend',
    ):
        return True
    return bool(
        getattr(settings, 'EMAIL_HOST', '')
        and getattr(settings, 'DEFAULT_FROM_EMAIL', '')
    )


def _send_via_brevo_api(
    recipient_email: str,
    subject: str,
    plain_message: str,
    full_name: str = '',
) -> None:
    api_key = _clean_secret(getattr(settings, 'BREVO_API_KEY', ''))
    api_url = _clean_secret(getattr(settings, 'BREVO_API_URL', 'https://api.brevo.com/v3/smtp/email'))
    sender_email = getattr(settings, 'DEFAULT_FROM_EMAIL', '').strip()
    timeout = getattr(settings, 'EMAIL_TIMEOUT', 15)

    payload = {
        'sender': {'name': 'Sanatery App', 'email': sender_email},
        'to': [{'email': recipient_email, **({'name': full_name} if full_name else {})}],
        'subject': subject,
        'textContent': plain_message,
    }
    req = urllib_request.Request(
        api_url,
        data=json.dumps(payload).encode('utf-8'),
        headers={
            'accept': 'application/json',
            'api-key': api_key,
            'content-type': 'application/json',
            'user-agent': 'sanatery-app-backend/1.0',
        },
        method='POST',
    )
    try:
        with urllib_request.urlopen(req, timeout=timeout) as resp:
            status_code = getattr(resp, 'status', 200)
            if status_code < 200 or status_code >= 300:
                logger.error(
                    'Brevo email API unexpected status for recipient domain=%s: HTTP %s',
                    recipient_email.split('@')[-1],
                    status_code,
                )
                raise EmailDeliveryFailedError(
                    'Unable to deliver verification email. Please try again later.'
                )
    except urllib_error.HTTPError as exc:
        detail = ''
        try:
            raw_body = exc.read().decode('utf-8', errors='replace')[:300]
            parsed = json.loads(raw_body)
            if isinstance(parsed, dict):
                detail = f"brevo_code={parsed.get('code', '')} msg={parsed.get('message', '')}"
        except Exception:
            detail = ''
        logger.error(
            'Brevo email API failed for recipient domain=%s sender=%s: HTTP %s %s',
            recipient_email.split('@')[-1],
            sender_email.split('@')[-1],
            exc.code,
            detail,
        )
        if exc.code == 401:
            raise EmailDeliveryFailedError(
                'Email service authentication failed (check BREVO_API_KEY in server settings).'
            ) from exc
        if exc.code == 400:
            raise EmailDeliveryFailedError(
                'Email sender is not authorized by the email provider (verify DEFAULT_FROM_EMAIL in Brevo).'
            ) from exc
        raise EmailDeliveryFailedError(
            'Unable to send verification email right now. Please try again shortly.'
        ) from exc
    except Exception as exc:
        logger.error(
            'Brevo email API failed for recipient domain=%s: %s',
            recipient_email.split('@')[-1],
            type(exc).__name__,
        )
        raise EmailDeliveryFailedError(
            'Unable to send verification email right now. Please try again shortly.'
        ) from exc


def _send_otp_email(recipient_email: str, otp_code: str, expiry_minutes: int, full_name: str = '') -> None:
    if not is_email_delivery_configured():
        raise EmailDeliveryNotConfiguredError(
            'Email delivery service is not configured on the server. '
            'Configure BREVO_API_KEY (or EMAIL_HOST/EMAIL_HOST_USER/EMAIL_HOST_PASSWORD) and DEFAULT_FROM_EMAIL.'
        )

    greeting = f'Hello {full_name},' if full_name else 'Hello,'
    subject = 'Sanatery App - Email Verification Code'
    plain_message = (
        f'{greeting}\n\n'
        f'Your email verification code for Sanitary Ware Management System (Sanatery App) is:\n\n'
        f'    {otp_code}\n\n'
        f'This code will expire in {expiry_minutes} minutes.\n'
        f'If you did not request this verification code, please ignore this email.\n\n'
        f'Regards,\n'
        f'Sanatery App Administration'
    )

    if _is_brevo_configured():
        _send_via_brevo_api(
            recipient_email=recipient_email,
            subject=subject,
            plain_message=plain_message,
            full_name=full_name,
        )
        return

    try:
        sent_count = send_mail(
            subject=subject,
            message=plain_message,
            from_email=settings.DEFAULT_FROM_EMAIL or None,
            recipient_list=[recipient_email],
            fail_silently=False,
        )
        if sent_count < 1:
            raise EmailDeliveryFailedError('Unable to deliver verification email. Please try again later.')
    except EmailDeliveryNotConfiguredError:
        raise
    except EmailDeliveryFailedError:
        raise
    except Exception as exc:
        logger.error(
            'Email OTP delivery failed for recipient domain=%s: %s',
            recipient_email.split('@')[-1],
            type(exc).__name__,
        )
        raise EmailDeliveryFailedError('Unable to send verification email right now. Please try again shortly.') from exc


def issue_email_otp(user: User, ip_address: str | None = None) -> dict:
    """
    Generates a cryptographically secure 6-digit OTP, stores only its salted HMAC hash,
    invalidates any previous active OTPs for the user, and dispatches it via email.
    Never returns the plaintext OTP.
    """
    if not user.email:
        raise OTPServiceError('No email address is associated with this account.')

    if not is_email_delivery_configured():
        raise EmailDeliveryNotConfiguredError(
            'Email delivery service is not configured on the server. '
            'Configure BREVO_API_KEY (or EMAIL_HOST/EMAIL_HOST_USER/EMAIL_HOST_PASSWORD) and DEFAULT_FROM_EMAIL.'
        )

    now = timezone.now()
    cooldown_seconds = getattr(settings, 'EMAIL_OTP_RESEND_COOLDOWN_SECONDS', 60)
    max_per_hour = getattr(settings, 'EMAIL_OTP_MAX_PER_HOUR', 5)
    expiry_minutes = getattr(settings, 'EMAIL_OTP_EXPIRY_MINUTES', 5)

    latest_otp = EmailOTP.objects.filter(user=user).order_by('-created_at').first()
    if latest_otp is not None:
        elapsed = (now - latest_otp.last_sent_at).total_seconds()
        if elapsed < cooldown_seconds:
            remaining = int(cooldown_seconds - elapsed) + 1
            raise OTPCooldownError(
                f'Please wait {remaining} seconds before requesting another verification code.',
                retry_after=remaining,
            )

    one_hour_ago = now - timedelta(hours=1)
    recent_count = EmailOTP.objects.filter(user=user, created_at__gte=one_hour_ago).count()
    if recent_count >= max_per_hour:
        raise OTPRateLimitError('Too many verification code requests. Please try again later.')

    otp_code = _generate_otp_code()
    salt = secrets.token_hex(16)
    otp_hash = _hash_otp(otp_code, salt)
    expires_at = now + timedelta(minutes=expiry_minutes)

    with transaction.atomic():
        EmailOTP.objects.filter(
            user=user,
            is_used=False,
            is_invalidated=False,
        ).update(is_invalidated=True)

        otp_record = EmailOTP.objects.create(
            user=user,
            email=user.email,
            otp_hash=otp_hash,
            salt=salt,
            expires_at=expires_at,
            ip_address=ip_address,
        )

    try:
        _send_otp_email(
            recipient_email=user.email,
            otp_code=otp_code,
            expiry_minutes=expiry_minutes,
            full_name=user.display_name,
        )
    except Exception:
        # Remove undelivered record so a provider outage does not trigger a false 60s lockout.
        EmailOTP.objects.filter(pk=otp_record.pk).delete()
        raise

    logger.info('Issued email OTP record_id=%s for user_id=%s', otp_record.pk, user.pk)
    return {
        'expires_in_seconds': expiry_minutes * 60,
        'resend_cooldown_seconds': cooldown_seconds,
    }


def verify_email_otp(user: User, submitted_otp: str) -> None:
    """
    Verifies a 6-digit OTP using constant-time HMAC comparison.
    Enforces expiry (5 min), single-use, invalidation, and maximum attempt limit (5).
    Error message is returned out of the transaction block so attempt increments and
    invalidation flags ALWAYS commit.
    """
    cleaned = (submitted_otp or '').strip()
    if len(cleaned) != 6 or not cleaned.isdigit():
        raise OTPVerificationError('Please enter a valid 6-digit verification code.')

    max_attempts = getattr(settings, 'EMAIL_OTP_MAX_ATTEMPTS', 5)
    now = timezone.now()
    error_message: str | None = None

    with transaction.atomic():
        otp_record = (
            EmailOTP.objects.select_for_update()
            .filter(user=user, is_used=False, is_invalidated=False)
            .order_by('-created_at')
            .first()
        )
        if otp_record is None:
            error_message = 'No active verification code found. Please request a new code.'
        elif otp_record.expires_at <= now:
            otp_record.is_invalidated = True
            otp_record.save(update_fields=['is_invalidated'])
            error_message = 'This verification code has expired. Please request a new code.'
        elif otp_record.attempts >= max_attempts:
            otp_record.is_invalidated = True
            otp_record.save(update_fields=['is_invalidated'])
            error_message = 'Maximum verification attempts exceeded. Please request a new code.'
        else:
            expected_hash = _hash_otp(cleaned, otp_record.salt)
            if not hmac.compare_digest(expected_hash, otp_record.otp_hash):
                otp_record.attempts += 1
                update_fields = ['attempts']
                if otp_record.attempts >= max_attempts:
                    otp_record.is_invalidated = True
                    update_fields.append('is_invalidated')
                otp_record.save(update_fields=update_fields)
                remaining = max(0, max_attempts - otp_record.attempts)
                if remaining == 0:
                    error_message = 'Maximum verification attempts exceeded. Please request a new code.'
                else:
                    error_message = f'Incorrect verification code. {remaining} attempt(s) remaining.'
            else:
                otp_record.is_used = True
                otp_record.save(update_fields=['is_used'])
                EmailOTP.objects.filter(
                    user=user,
                    is_used=False,
                    is_invalidated=False,
                ).update(is_invalidated=True)

    if error_message is not None:
        raise OTPVerificationError(error_message)

    logger.info('Verified email OTP for user_id=%s', user.pk)
