import logging

from django.db import IntegrityError
from django.db.models import ProtectedError
from rest_framework import status
from rest_framework.exceptions import (
    AuthenticationFailed,
    NotAuthenticated,
    PermissionDenied,
    Throttled,
    ValidationError,
)
from rest_framework.response import Response
from rest_framework.views import exception_handler

logger = logging.getLogger(__name__)


def custom_exception_handler(exc, context):
    """
    Standardized custom exception handler returning consistent JSON responses:
    {
        "success": False,
        "message": "...",
        "code": "...",
        "errors": { ... }
    }
    Never exposes raw SQL errors, stack traces, or internal secrets.
    """
    response = exception_handler(exc, context)

    if response is not None:
        code = ''
        if isinstance(exc, (NotAuthenticated, AuthenticationFailed)):
            detail_code = getattr(exc, 'get_codes', lambda: None)()
            code = detail_code if isinstance(detail_code, str) else 'authentication_failed'
            message = (
                str(exc.detail)
                if isinstance(exc.detail, str)
                else 'Authentication credentials were not provided or are invalid.'
            )
        elif isinstance(exc, PermissionDenied):
            detail_code = getattr(exc, 'get_codes', lambda: None)()
            code = detail_code if isinstance(detail_code, str) else 'permission_denied'
            message = (
                str(exc.detail)
                if isinstance(exc.detail, str)
                else 'You do not have permission to perform this action.'
            )
        elif isinstance(exc, Throttled):
            code = 'rate_limited'
            wait = getattr(exc, 'wait', None)
            if wait:
                message = f'Too many requests. Please wait {int(wait) + 1} seconds and try again.'
            else:
                message = 'Too many requests. Please try again later.'
        elif isinstance(exc, ValidationError):
            code = 'validation_error'
            message = 'Input validation failed. Please review your entries.'
        else:
            detail_code = getattr(exc, 'default_code', '')
            code = detail_code if isinstance(detail_code, str) else ''
            message = str(getattr(exc, 'detail', 'Validation or request processing error.'))

        custom_data = {
            'success': False,
            'message': message,
            'errors': response.data,
        }
        if code:
            custom_data['code'] = code
        response.data = custom_data
        return response

    # ProtectedError is a subclass of IntegrityError; check it first for a clear message
    if isinstance(exc, ProtectedError):
        logger.warning('Protected relation delete blocked at API boundary.')
        user_message = (
            'Cannot delete this record because it is assigned to existing records. '
            'Please reassign or deactivate it instead.'
        )
        return Response(
            {
                'success': False,
                'code': 'protected_error',
                'message': user_message,
                'errors': {'detail': user_message},
            },
            status=status.HTTP_400_BAD_REQUEST,
        )

    # Handle database integrity errors gracefully without leaking internal DB schema details
    if isinstance(exc, IntegrityError):
        logger.warning('Database integrity error handled at API boundary: %s', type(exc).__name__)
        err_msg = str(exc).lower()
        user_message = 'A database constraint violation occurred.'
        if 'unique' in err_msg or 'duplicate' in err_msg:
            user_message = 'A record with these details already exists.'

        return Response(
            {
                'success': False,
                'code': 'integrity_error',
                'message': user_message,
                'errors': {'detail': user_message},
            },
            status=status.HTTP_400_BAD_REQUEST,
        )

    return None
