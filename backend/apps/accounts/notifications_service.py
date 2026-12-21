from django.db import transaction

from .firebase_service import send_fcm_push_notification
from .models import Notification, RegistrationRequest, User


def _dispatch_push_after_commit(tokens: list[str], title: str, body: str, data: dict[str, str]):
    cleaned = [t.strip() for t in tokens if t and t.strip()]
    if not cleaned:
        return

    def _send():
        send_fcm_push_notification(cleaned, title=title, body=body, data=data)

    transaction.on_commit(_send)


def notify_managers_and_admins_of_registration(reg_request: RegistrationRequest) -> list[Notification]:
    """
    Creates durable in-app notifications for all operational ADMIN and MANAGER users
    when a new self-registration enters PENDING_APPROVAL. Best-effort FCM push runs only
    after transaction commit and never rolls back notification persistence.
    """
    recipients = list(
        User.objects.filter(
            role__in=[User.Role.ADMIN, User.Role.MANAGER],
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
            must_change_password=False,
        )
    )
    if not recipients:
        return []

    title = 'New Registration Request'
    message = f'{reg_request.full_name} ({reg_request.email}) requested account approval.'
    payload = {
        'registration_request_id': reg_request.id,
        'applicant_name': reg_request.full_name,
        'applicant_email': reg_request.email,
    }

    notifications = [
        Notification(
            recipient=recipient,
            notification_type=Notification.Type.REGISTRATION_PENDING,
            title=title,
            message=message,
            payload=payload,
            related_user=reg_request.user,
            related_request=reg_request,
        )
        for recipient in recipients
    ]
    created = Notification.objects.bulk_create(notifications)

    tokens = [r.fcm_token for r in recipients if r.fcm_token]
    _dispatch_push_after_commit(
        tokens,
        title=title,
        body=message,
        data={
            'type': Notification.Type.REGISTRATION_PENDING,
            'registration_request_id': str(reg_request.id),
        },
    )
    return created


def notify_user_of_approval(user: User, staff, reg_request: RegistrationRequest) -> Notification:
    title = 'Account Approved'
    message = f'Your account has been approved and linked to employee code {staff.employee_code}.'
    notif = Notification.objects.create(
        recipient=user,
        notification_type=Notification.Type.REGISTRATION_APPROVED,
        title=title,
        message=message,
        payload={
            'registration_request_id': reg_request.id,
            'staff_id': staff.id,
            'employee_code': staff.employee_code,
        },
        related_user=user,
        related_request=reg_request,
    )
    if user.fcm_token:
        _dispatch_push_after_commit(
            [user.fcm_token],
            title=title,
            body=message,
            data={'type': Notification.Type.REGISTRATION_APPROVED, 'staff_id': str(staff.id)},
        )
    return notif


def notify_user_of_rejection(user: User, reg_request: RegistrationRequest) -> Notification:
    """Persists safe user notification without exposing internal manager_notes."""
    title = 'Registration Update'
    message = 'Your registration request could not be approved. Please contact your manager or plant administrator.'
    notif = Notification.objects.create(
        recipient=user,
        notification_type=Notification.Type.REGISTRATION_REJECTED,
        title=title,
        message=message,
        payload={'registration_request_id': reg_request.id},
        related_user=user,
        related_request=reg_request,
    )
    if user.fcm_token:
        _dispatch_push_after_commit(
            [user.fcm_token],
            title=title,
            body=message,
            data={'type': Notification.Type.REGISTRATION_REJECTED},
        )
    return notif


def notify_provisioned_user(user: User, staff) -> Notification:
    """Never mentions or embeds temporary password in notification text or payload."""
    title = 'Welcome to Sanatery ERP'
    message = f'Your employee profile ({staff.employee_code}) is ready. Update your temporary password on first sign-in.'
    notif = Notification.objects.create(
        recipient=user,
        notification_type=Notification.Type.USER_PROVISIONED,
        title=title,
        message=message,
        payload={'staff_id': staff.id, 'employee_code': staff.employee_code},
        related_user=user,
    )
    return notif
