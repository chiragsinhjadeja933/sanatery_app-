import logging
import re

_REDACT_PATTERNS = [
    (re.compile(r'(Bearer\s+)[A-Za-z0-9\-._~+/]+=*', re.IGNORECASE), r'\1[REDACTED]'),
    (re.compile(r'xkeysib-[A-Za-z0-9\-_]+', re.IGNORECASE), 'xkeysib-[REDACTED]'),
    (re.compile(r'("?(?:otp|code|password|token|id_token|secret|api_key|api-key)"?\s*[:=]\s*"?)[^"\s,&}]+', re.IGNORECASE), r'\1[REDACTED]'),
]


class SensitiveDataFilter(logging.Filter):
    """Prevents tokens, OTP codes, passwords, and secrets from leaking into logs."""

    def filter(self, record: logging.LogRecord) -> bool:
        try:
            msg = record.getMessage()
            redacted = msg
            for pattern, replacement in _REDACT_PATTERNS:
                redacted = pattern.sub(replacement, redacted)
            if redacted != msg:
                record.msg = redacted
                record.args = ()
        except Exception:
            pass
        return True
