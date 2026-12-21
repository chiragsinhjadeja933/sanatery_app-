import logging
from typing import Any

from .models import AuditLog, User

logger = logging.getLogger(__name__)


def record_audit_log(
    *,
    action: str,
    actor: User | None = None,
    target_user: User | None = None,
    previous_value: dict[str, Any] | None = None,
    new_value: dict[str, Any] | None = None,
    ip_address: str | None = None,
    metadata: dict[str, Any] | None = None,
) -> AuditLog:
    """Writes an immutable administrative/authentication audit log record."""
    entry = AuditLog.objects.create(
        action=action,
        actor=actor if (actor is not None and getattr(actor, 'pk', None)) else None,
        target_user=target_user if (target_user is not None and getattr(target_user, 'pk', None)) else None,
        previous_value=previous_value or {},
        new_value=new_value or {},
        ip_address=ip_address,
        metadata=metadata or {},
    )
    logger.info(
        'AuditLog recorded: action=%s actor_id=%s target_user_id=%s',
        action,
        entry.actor_id,
        entry.target_user_id,
    )
    return entry
