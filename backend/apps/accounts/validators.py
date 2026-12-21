import re
from django.core.exceptions import ValidationError
from django.core.validators import validate_email as django_validate_email

_E164_REGEX = re.compile(r'^\+[1-9]\d{7,14}$')
_INDIA_10_REGEX = re.compile(r'^[6-9]\d{9}$')


def normalize_email(email: str) -> str:
    cleaned = (email or '').strip().lower()
    if not cleaned:
        raise ValidationError('Email address is required.')
    try:
        django_validate_email(cleaned)
    except ValidationError:
        raise ValidationError('Enter a valid email address.')
    if len(cleaned) > 254:
        raise ValidationError('Email address is too long.')
    return cleaned


def normalize_full_name(name: str) -> str:
    cleaned = re.sub(r'\s+', ' ', (name or '').strip())
    if not cleaned:
        raise ValidationError('Full name is required.')
    if len(cleaned) < 2:
        raise ValidationError('Full name must be at least 2 characters.')
    if len(cleaned) > 150:
        raise ValidationError('Full name cannot exceed 150 characters.')
    return cleaned


def split_full_name(full_name: str) -> tuple[str, str]:
    parts = full_name.strip().split(' ', 1)
    first = parts[0][:150]
    last = parts[1][:150] if len(parts) > 1 else ''
    return first, last


def normalize_phone_e164(phone: str, default_country_code: str = '+91') -> str:
    """
    Normalizes phone numbers into E.164 format.
    Defaults to India (+91) for 10-digit local numbers.
    """
    raw = (phone or '').strip()
    if not raw:
        raise ValidationError('Phone number is required.')

    # Remove spaces, hyphens, parentheses
    compact = re.sub(r'[\s\-().]+', '', raw)

    # Handle leading 00 international prefix
    if compact.startswith('00'):
        compact = '+' + compact[2:]

    if not compact.startswith('+'):
        digits = re.sub(r'\D', '', compact)
        # Strip single leading 0 on Indian 11-digit local numbers (09876543210)
        if len(digits) == 11 and digits.startswith('0') and default_country_code == '+91':
            digits = digits[1:]
        if default_country_code == '+91' and len(digits) == 10:
            if not _INDIA_10_REGEX.match(digits):
                raise ValidationError('Enter a valid 10-digit Indian mobile number.')
            compact = f'+91{digits}'
        elif 10 <= len(digits) <= 15:
            compact = f'{default_country_code}{digits}' if len(digits) == 10 else f'+{digits}'
        else:
            raise ValidationError('Enter a valid phone number in international format (e.g., +919876543210).')

    if not _E164_REGEX.match(compact):
        raise ValidationError('Enter a valid phone number in E.164 format (e.g., +919876543210).')

    # Extra check for Indian numbers
    if compact.startswith('+91') and (len(compact) != 13 or not _INDIA_10_REGEX.match(compact[3:])):
        raise ValidationError('Enter a valid 10-digit Indian mobile number.')

    return compact
