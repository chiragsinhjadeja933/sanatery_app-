import re
from datetime import timedelta
from unittest.mock import MagicMock, patch

from django.core import mail
from django.core.cache import cache
from django.core.management import CommandError, call_command
from django.test import TestCase, override_settings
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.firebase_service import (
    InvalidFirebaseTokenError,
    RevokedFirebaseTokenError,
)
from apps.accounts.logging_filters import SensitiveDataFilter
from apps.accounts.models import AuditLog, EmailOTP, User


TEST_EMAIL_SETTINGS = {
    'EMAIL_BACKEND': 'django.core.mail.backends.locmem.EmailBackend',
    'DEFAULT_FROM_EMAIL': 'noreply@sanatery.test',
    'EMAIL_OTP_EXPIRY_MINUTES': 5,
    'EMAIL_OTP_MAX_ATTEMPTS': 5,
    'EMAIL_OTP_RESEND_COOLDOWN_SECONDS': 60,
    'EMAIL_OTP_MAX_PER_HOUR': 5,
    'REST_FRAMEWORK': {
        'DEFAULT_AUTHENTICATION_CLASSES': (
            'apps.accounts.authentication.FirebaseAuthentication',
        ),
        'DEFAULT_PERMISSION_CLASSES': (
            'rest_framework.permissions.IsAuthenticated',
        ),
        'DEFAULT_RENDERER_CLASSES': (
            'apps.core.renderers.StandardJSONRenderer',
        ),
        'EXCEPTION_HANDLER': 'apps.core.exceptions.custom_exception_handler',
        'DEFAULT_PAGINATION_CLASS': 'apps.core.pagination.StandardResultsSetPagination',
        'PAGE_SIZE': 20,
        'DEFAULT_THROTTLE_RATES': {
            'auth': '1000/min',
            'otp_request': '1000/hour',
            'otp_verify': '1000/hour',
        },
    },
}


def _extract_otp_from_mail(mail_obj) -> str:
    match = re.search(r'\b(\d{6})\b', mail_obj.body)
    if not match:
        raise AssertionError('No 6-digit OTP found in email body')
    return match.group(1)


@override_settings(**TEST_EMAIL_SETTINGS)
class FirebaseAuthenticationSystemTests(TestCase):
    def setUp(self):
        cache.clear()
        mail.outbox.clear()
        self.client = APIClient()

        self.admin = User.objects.create(
            username='admin_fb',
            email='admin@sanatery.test',
            full_name='Admin User',
            phone='+919800000001',
            firebase_uid='uid-admin-1',
            role=User.Role.ADMIN,
            email_verified=True,
            phone_verified=True,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
        )
        self.manager = User.objects.create(
            username='manager_fb',
            email='manager@sanatery.test',
            full_name='Manager User',
            phone='+919800000002',
            firebase_uid='uid-manager-1',
            role=User.Role.MANAGER,
            email_verified=True,
            phone_verified=True,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
        )
        self.regular_user = User.objects.create(
            username='user_fb',
            email='user@sanatery.test',
            full_name='Standard User',
            phone='+919800000003',
            firebase_uid='uid-user-1',
            role=User.Role.USER,
            email_verified=True,
            phone_verified=True,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
        )

    def _auth_header(self, token='fake-valid-token'):
        return {'HTTP_AUTHORIZATION': f'Bearer {token}'}

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_valid_firebase_token_login_for_all_three_roles(self, mock_verify):
        for uid, expected_role in [
            ('uid-admin-1', 'ADMIN'),
            ('uid-manager-1', 'MANAGER'),
            ('uid-user-1', 'USER'),
        ]:
            mock_verify.return_value = {'uid': uid}
            res = self.client.post('/api/auth/login/', **self._auth_header('valid-tok'))
            self.assertEqual(res.status_code, status.HTTP_200_OK)
            self.assertEqual(res.data['data']['user']['role'], expected_role)

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_invalid_and_revoked_tokens_rejected(self, mock_verify):
        mock_verify.side_effect = InvalidFirebaseTokenError('Invalid authentication token.')
        res = self.client.get('/api/auth/me/', **self._auth_header('bad-tok'))
        self.assertEqual(res.status_code, status.HTTP_401_UNAUTHORIZED)

        mock_verify.side_effect = RevokedFirebaseTokenError('Your session has been revoked.')
        res2 = self.client.get('/api/auth/me/', **self._auth_header('revoked-tok'))
        self.assertEqual(res2.status_code, status.HTTP_401_UNAUTHORIZED)

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_login_missing_profile_returns_404(self, mock_verify):
        mock_verify.return_value = {'uid': 'uid-unknown-user', 'email': 'nobody@sanatery.test'}
        res = self.client.post('/api/auth/login/', **self._auth_header('tok'))
        self.assertEqual(res.status_code, status.HTTP_404_NOT_FOUND)
        self.assertEqual(res.data.get('code'), 'profile_not_found')

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_public_registration_rejects_client_supplied_roles(self, mock_verify):
        mock_verify.return_value = {'uid': 'uid-attacker', 'email': 'att@sanatery.test'}
        for forbidden_role in ('ADMIN', 'MANAGER', 'SUPERVISOR'):
            res = self.client.post(
                '/api/auth/register/init/',
                {
                    'full_name': 'Sneaky User',
                    'phone': '9876543299',
                    'email': 'att@sanatery.test',
                    'role': forbidden_role,
                },
                format='json',
                **self._auth_header('tok'),
            )
            self.assertEqual(res.status_code, status.HTTP_400_BAD_REQUEST)
            self.assertEqual(res.data.get('code'), 'role_assignment_not_allowed')
        self.assertFalse(User.objects.filter(firebase_uid='uid-attacker').exists())

    @patch('apps.accounts.views.sync_firebase_email_verified', return_value=True)
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_full_registration_assigns_user_role_and_activates(self, mock_verify, mock_sync):
        mock_verify.return_value = {
            'uid': 'uid-new-worker',
            'email': 'NewUser@Sanatery.Test',
            'email_verified': False,
        }
        init_res = self.client.post(
            '/api/auth/register/init/',
            {'full_name': '  Rajesh   Patel  ', 'phone': '9876543219', 'email': 'newuser@sanatery.test'},
            format='json',
            **self._auth_header('tok-new'),
        )
        self.assertEqual(init_res.status_code, status.HTTP_201_CREATED)
        user = User.objects.get(firebase_uid='uid-new-worker')
        self.assertEqual(user.role, User.Role.USER)
        self.assertEqual(user.full_name, 'Rajesh Patel')
        self.assertEqual(user.phone, '+919876543219')
        self.assertEqual(user.email, 'newuser@sanatery.test')
        self.assertEqual(user.account_status, User.AccountStatus.PENDING_VERIFICATION)
        self.assertFalse(user.is_active)
        self.assertTrue(
            AuditLog.objects.filter(action=AuditLog.Action.USER_REGISTERED, target_user=user).exists()
        )

        # OTP hashed, never plaintext
        otp_code = _extract_otp_from_mail(mail.outbox[0])
        otp_record = EmailOTP.objects.get(user=user)
        self.assertNotEqual(otp_record.otp_hash, otp_code)

        # Pending user blocked from ERP & login
        self.assertEqual(self.client.get('/api/staff/', **self._auth_header('tok-new')).status_code, 403)
        self.assertEqual(self.client.post('/api/auth/login/', **self._auth_header('tok-new')).status_code, 403)

        # Email OTP verification
        verify_res = self.client.post(
            '/api/auth/email-otp/verify/',
            {'otp': otp_code},
            format='json',
            **self._auth_header('tok-new'),
        )
        self.assertEqual(verify_res.status_code, status.HTTP_200_OK)
        self.assertTrue(verify_res.data['data']['email_verified'])
        self.assertFalse(verify_res.data['data']['activated'])
        mock_sync.assert_called_once_with('uid-new-worker', email_verified=True)

        # Phone sync fails if Firebase lacks phone_number
        bad_sync = self.client.post(
            '/api/auth/phone/sync/',
            {'phone': '+919876543219'},
            format='json',
            **self._auth_header('tok-new'),
        )
        self.assertEqual(bad_sync.status_code, status.HTTP_400_BAD_REQUEST)

        # Phone sync succeeds -> account activated as USER
        mock_verify.return_value = {
            'uid': 'uid-new-worker',
            'email': 'newuser@sanatery.test',
            'email_verified': True,
            'phone_number': '+919876543219',
        }
        sync_res = self.client.post(
            '/api/auth/phone/sync/',
            {'phone': '+919876543219'},
            format='json',
            **self._auth_header('tok-new-phone'),
        )
        self.assertEqual(sync_res.status_code, status.HTTP_200_OK)
        self.assertTrue(sync_res.data['data']['activated'])

        user.refresh_from_db()
        self.assertEqual(user.account_status, User.AccountStatus.ACTIVE)
        self.assertEqual(user.role, User.Role.USER)
        self.assertTrue(user.is_active)
        self.assertTrue(
            AuditLog.objects.filter(action=AuditLog.Action.ACCOUNT_ACTIVATED, target_user=user).exists()
        )

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_otp_expiry_attempt_limit_cooldown_and_invalidation(self, mock_verify):
        mock_verify.return_value = {'uid': 'uid-otp-sec', 'email': 'otpsec@sanatery.test'}
        self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'OTP Tester', 'phone': '9876543220'},
            format='json',
            **self._auth_header('tok-otp'),
        )
        user = User.objects.get(firebase_uid='uid-otp-sec')
        code1 = _extract_otp_from_mail(mail.outbox[0])

        # Cooldown enforced
        resend_early = self.client.post('/api/auth/email-otp/resend/', **self._auth_header('tok-otp'))
        self.assertEqual(resend_early.status_code, status.HTTP_429_TOO_MANY_REQUESTS)

        # Resend invalidates previous OTP
        EmailOTP.objects.filter(user=user).update(last_sent_at=timezone.now() - timedelta(seconds=120))
        self.assertEqual(
            self.client.post('/api/auth/email-otp/resend/', **self._auth_header('tok-otp')).status_code,
            status.HTTP_200_OK,
        )
        code2 = _extract_otp_from_mail(mail.outbox[1])

        if code1 != code2:
            self.assertEqual(
                self.client.post('/api/auth/email-otp/verify/', {'otp': code1}, format='json', **self._auth_header('tok-otp')).status_code,
                status.HTTP_400_BAD_REQUEST,
            )

        wrong_code = '000000' if code2 != '000000' else '111111'
        for _ in range(5):
            self.assertEqual(
                self.client.post('/api/auth/email-otp/verify/', {'otp': wrong_code}, format='json', **self._auth_header('tok-otp')).status_code,
                status.HTTP_400_BAD_REQUEST,
            )

        # Attempt exhaustion locks code even for correct OTP
        self.assertEqual(
            self.client.post('/api/auth/email-otp/verify/', {'otp': code2}, format='json', **self._auth_header('tok-otp')).status_code,
            status.HTTP_400_BAD_REQUEST,
        )

        # Expiry enforced
        EmailOTP.objects.filter(user=user).update(last_sent_at=timezone.now() - timedelta(seconds=120))
        self.client.post('/api/auth/email-otp/resend/', **self._auth_header('tok-otp'))
        code3 = _extract_otp_from_mail(mail.outbox[2])
        EmailOTP.objects.filter(user=user, is_used=False, is_invalidated=False).update(
            expires_at=timezone.now() - timedelta(seconds=5)
        )
        expired_res = self.client.post(
            '/api/auth/email-otp/verify/',
            {'otp': code3},
            format='json',
            **self._auth_header('tok-otp'),
        )
        self.assertEqual(expired_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn('expired', expired_res.data['message'].lower())

    @patch('apps.accounts.views.generate_password_reset_link', return_value='https://example.test/reset?oob=secret')
    @patch('apps.accounts.views.revoke_firebase_refresh_tokens', return_value=True)
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_admin_promote_demote_suspend_audit_and_unauthorized_rejection(
        self, mock_verify, mock_revoke, mock_reset_link
    ):
        # USER cannot access admin endpoints or promote themselves
        mock_verify.return_value = {'uid': 'uid-user-1'}
        self.assertEqual(self.client.get('/api/users/', **self._auth_header('tok')).status_code, 403)
        self.assertEqual(
            self.client.post(f'/api/users/{self.regular_user.id}/promote/', **self._auth_header('tok')).status_code,
            403,
        )

        # MANAGER CAN list/search/summary/audit & manage standard USER accounts,
        # but CANNOT promote/demote, change roles, create/delete, or modify ADMIN/MANAGER accounts.
        mock_verify.return_value = {'uid': 'uid-manager-1'}
        self.assertEqual(self.client.get('/api/users/', **self._auth_header('tok')).status_code, 200)
        self.assertEqual(self.client.get('/api/users/summary/', **self._auth_header('tok')).status_code, 200)
        self.assertEqual(self.client.get('/api/users/managers/', **self._auth_header('tok')).status_code, 200)
        self.assertEqual(self.client.get('/api/users/audit-logs/', **self._auth_header('tok')).status_code, 200)
        self.assertEqual(
            self.client.get(f'/api/users/{self.regular_user.id}/audit-logs/', **self._auth_header('tok')).status_code,
            200,
        )
        # Forbidden privilege escalation / Admin-target actions for MANAGER
        self.assertEqual(
            self.client.post(f'/api/users/{self.regular_user.id}/promote/', **self._auth_header('tok')).status_code,
            403,
        )
        self.assertEqual(
            self.client.post(f'/api/users/{self.manager.id}/demote/', **self._auth_header('tok')).status_code,
            403,
        )
        self.assertEqual(
            self.client.post(
                f'/api/users/{self.regular_user.id}/role/',
                {'role': 'ADMIN'},
                format='json',
                **self._auth_header('tok'),
            ).status_code,
            403,
        )
        self.assertEqual(
            self.client.patch(
                f'/api/users/{self.regular_user.id}/',
                {'role': 'ADMIN'},
                format='json',
                **self._auth_header('tok'),
            ).status_code,
            403,
        )
        self.assertEqual(
            self.client.post(f'/api/users/{self.admin.id}/suspend/', **self._auth_header('tok')).status_code,
            403,
        )
        self.assertEqual(
            self.client.post(f'/api/users/{self.admin.id}/deactivate/', **self._auth_header('tok')).status_code,
            403,
        )
        self.assertEqual(
            self.client.post(f'/api/users/{self.admin.id}/reset-password/', **self._auth_header('tok')).status_code,
            403,
        )
        # MANAGER CAN suspend -> activate -> reset-password on a standard USER
        self.assertEqual(
            self.client.post(f'/api/users/{self.regular_user.id}/suspend/', **self._auth_header('tok')).status_code,
            200,
        )
        self.assertEqual(
            self.client.post(f'/api/users/{self.regular_user.id}/activate/', **self._auth_header('tok')).status_code,
            200,
        )
        self.assertEqual(
            self.client.post(
                f'/api/users/{self.regular_user.id}/reset-password/',
                **self._auth_header('tok'),
            ).status_code,
            200,
        )
        mock_reset_link.reset_mock()

        # ADMIN promotes USER -> MANAGER
        mock_verify.return_value = {'uid': 'uid-admin-1'}
        prom = self.client.post(
            f'/api/users/{self.regular_user.id}/promote/',
            **self._auth_header('tok'),
        )
        self.assertEqual(prom.status_code, status.HTTP_200_OK)
        self.assertEqual(prom.data['data']['role'], 'MANAGER')
        self.assertTrue(
            AuditLog.objects.filter(
                action=AuditLog.Action.MANAGER_PROMOTED,
                actor=self.admin,
                target_user=self.regular_user,
            ).exists()
        )

        # Managers list & summary reflect change
        summary = self.client.get('/api/users/summary/', **self._auth_header('tok'))
        self.assertEqual(summary.status_code, status.HTTP_200_OK)
        self.assertEqual(summary.data['data']['total_managers'], 2)

        mgrs = self.client.get('/api/users/managers/', **self._auth_header('tok'))
        self.assertEqual(mgrs.status_code, status.HTTP_200_OK)
        self.assertEqual(len(mgrs.data['data']), 2)

        # Search users by email/phone/name
        search = self.client.get('/api/users/?search=user@sanatery.test', **self._auth_header('tok'))
        self.assertEqual(search.status_code, status.HTTP_200_OK)
        self.assertEqual(len(search.json()['data']['results']), 1)

        # ADMIN demotes MANAGER -> USER
        dem = self.client.post(f'/api/users/{self.regular_user.id}/demote/', **self._auth_header('tok'))
        self.assertEqual(dem.status_code, status.HTTP_200_OK)
        self.assertEqual(dem.data['data']['role'], 'USER')
        self.assertTrue(
            AuditLog.objects.filter(action=AuditLog.Action.MANAGER_DEMOTED, target_user=self.regular_user).exists()
        )

        # ADMIN initiates password recovery (link not leaked in response)
        reset_res = self.client.post(
            f'/api/users/{self.regular_user.id}/reset-password/',
            **self._auth_header('tok'),
        )
        self.assertEqual(reset_res.status_code, status.HTTP_200_OK)
        self.assertNotIn('oob=secret', str(reset_res.data))
        mock_reset_link.assert_called_once_with('user@sanatery.test')

        # ADMIN suspends USER -> revokes tokens & blocks login/API
        susp = self.client.post(f'/api/users/{self.regular_user.id}/suspend/', **self._auth_header('tok'))
        self.assertEqual(susp.status_code, status.HTTP_200_OK)
        self.assertEqual(susp.data['data']['account_status'], 'SUSPENDED')
        mock_revoke.assert_called_with('uid-user-1')

        mock_verify.return_value = {'uid': 'uid-user-1'}
        susp_login = self.client.post('/api/auth/login/', **self._auth_header('tok'))
        self.assertEqual(susp_login.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(susp_login.data.get('code'), 'account_suspended')
        self.assertEqual(self.client.get('/api/staff/', **self._auth_header('tok')).status_code, 403)

        # Audit logs endpoint returns recorded history & rejects mutation
        mock_verify.return_value = {'uid': 'uid-admin-1'}
        hist = self.client.get(
            f'/api/users/{self.regular_user.id}/audit-logs/',
            **self._auth_header('tok'),
        )
        self.assertEqual(hist.status_code, status.HTTP_200_OK)
        actions = [e['action'] for e in hist.data['data']]
        self.assertIn('MANAGER_PROMOTED', actions)
        self.assertIn('MANAGER_DEMOTED', actions)
        self.assertIn('ACCOUNT_SUSPENDED', actions)
        self.assertIn('PASSWORD_RESET_INITIATED', actions)

    @patch('apps.accounts.management.commands.create_admin.get_firebase_user')
    @patch('apps.accounts.management.commands.create_admin.create_firebase_user')
    @patch('apps.accounts.management.commands.create_admin.get_firebase_user_by_email', return_value=None)
    @patch('apps.accounts.management.commands.create_admin.getpass.getpass', return_value='Strong@Admin1')
    def test_create_admin_command_and_duplicate_prevention(
        self, mock_getpass, mock_lookup, mock_create_fb, mock_get_fb
    ):
        # Remove existing Firebase-linked admin so we test initial bootstrap cleanly
        User.objects.filter(role=User.Role.ADMIN).delete()
        fb_mock = MagicMock()
        fb_mock.uid = 'fb-initial-admin-uid'
        mock_create_fb.return_value = fb_mock
        mock_get_fb.return_value = fb_mock

        call_command(
            'create_admin',
            '--full-name', 'Plant Admin',
            '--email', 'boss@sanatery.test',
            '--phone', '+919876543250',
        )
        admin = User.objects.get(email='boss@sanatery.test')
        self.assertEqual(admin.role, User.Role.ADMIN)
        self.assertEqual(admin.firebase_uid, 'fb-initial-admin-uid')
        self.assertTrue(admin.is_active)
        self.assertTrue(admin.is_superuser)
        self.assertTrue(AuditLog.objects.filter(action=AuditLog.Action.ADMIN_CREATED, target_user=admin).exists())

        # Running again for same email must raise CommandError (prevent duplicate)
        with self.assertRaises(CommandError):
            call_command(
                'create_admin',
                '--full-name', 'Plant Admin',
                '--email', 'boss@sanatery.test',
                '--phone', '+919876543250',
            )

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_duplicate_email_and_phone_prevention(self, mock_verify):
        mock_verify.return_value = {'uid': 'uid-dup-1', 'email': 'admin@sanatery.test'}
        res_email = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Dup Email', 'phone': '9876543230'},
            format='json',
            **self._auth_header('tok'),
        )
        self.assertEqual(res_email.status_code, status.HTTP_409_CONFLICT)

        mock_verify.return_value = {'uid': 'uid-dup-2', 'email': 'unique2@sanatery.test'}
        res_phone = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Dup Phone', 'phone': '+919800000001'},
            format='json',
            **self._auth_header('tok'),
        )
        self.assertEqual(res_phone.status_code, status.HTTP_409_CONFLICT)

    @override_settings(
        EMAIL_BACKEND='django.core.mail.backends.smtp.EmailBackend',
        EMAIL_HOST='',
        BREVO_API_KEY='',
        DEFAULT_FROM_EMAIL='',
    )
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_missing_email_config_reported_honestly(self, mock_verify):
        mock_verify.return_value = {'uid': 'uid-no-smtp', 'email': 'nosmtp@sanatery.test'}
        res = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'No SMTP User', 'phone': '9876543225'},
            format='json',
            **self._auth_header('tok'),
        )
        self.assertEqual(res.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertEqual(res.data.get('code'), 'email_service_not_configured')

    @override_settings(
        EMAIL_BACKEND='django.core.mail.backends.smtp.EmailBackend',
        EMAIL_HOST='',
        BREVO_API_KEY='xkeysib-\ntest-brevo-key  \r\n',
        DEFAULT_FROM_EMAIL='sender@sanatery.test',
    )
    @patch('apps.accounts.otp_service.urllib_request.urlopen')
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_brevo_https_email_otp_delivery(self, mock_verify, mock_urlopen):
        mock_resp = mock_urlopen.return_value.__enter__.return_value
        mock_resp.status = 201
        mock_verify.return_value = {'uid': 'uid-brevo-ok', 'email': 'brevo@sanatery.test'}

        res = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Brevo User', 'phone': '9876543226'},
            format='json',
            **self._auth_header('tok'),
        )
        self.assertEqual(res.status_code, status.HTTP_201_CREATED)
        self.assertTrue(res.data.get('data', {}).get('otp_sent'))
        self.assertTrue(mock_urlopen.called)
        sent_req = mock_urlopen.call_args.args[0]
        # Newlines/spaces pasted into Render env vars must be stripped before sending HTTP header
        self.assertEqual(sent_req.get_header('Api-key'), 'xkeysib-test-brevo-key')
        self.assertNotIn('otp', str(res.data).lower().replace('otp_sent', ''))

    @override_settings(
        EMAIL_BACKEND='django.core.mail.backends.smtp.EmailBackend',
        EMAIL_HOST='',
        BREVO_API_KEY='xkeysib-bad-key',
        DEFAULT_FROM_EMAIL='sender@sanatery.test',
    )
    @patch('apps.accounts.otp_service.urllib_request.urlopen')
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_brevo_delivery_failure_returns_user_for_resend_screen(self, mock_verify, mock_urlopen):
        from io import BytesIO
        from urllib.error import HTTPError

        mock_urlopen.side_effect = HTTPError(
            url='https://api.brevo.com/v3/smtp/email',
            code=401,
            msg='Unauthorized',
            hdrs=None,
            fp=BytesIO(b'{"code":"unauthorized","message":"Key not found"}'),
        )
        mock_verify.return_value = {'uid': 'uid-brevo-fail', 'email': 'brevofail@sanatery.test'}

        res = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Brevo Fail User', 'phone': '9876543227'},
            format='json',
            **self._auth_header('tok'),
        )
        self.assertEqual(res.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertEqual(res.data.get('code'), 'email_delivery_failed')
        self.assertIn('user', res.data.get('data', {}))
        self.assertFalse(res.data['data'].get('otp_sent'))
        self.assertTrue(res.data['data'].get('email_service_configured'))
        self.assertEqual(EmailOTP.objects.filter(email='brevofail@sanatery.test').count(), 0)

    @override_settings(
        EMAIL_BACKEND='django.core.mail.backends.smtp.EmailBackend',
        EMAIL_HOST='',
        BREVO_API_KEY='xkeysib-login-test-key',
        DEFAULT_FROM_EMAIL='sender@sanatery.test',
    )
    @patch('apps.accounts.otp_service.urllib_request.urlopen')
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_login_pending_unverified_email_auto_sends_brevo_otp(self, mock_verify, mock_urlopen):
        mock_resp = mock_urlopen.return_value.__enter__.return_value
        mock_resp.status = 201
        pending = User.objects.create_user(
            username='pending_login_user',
            email='pendinglogin@sanatery.test',
            phone='+919876543228',
            firebase_uid='uid-pending-login',
            role=User.Role.USER,
            email_verified=False,
            phone_verified=False,
            account_status=User.AccountStatus.PENDING_VERIFICATION,
            is_active=False,
        )
        mock_verify.return_value = {'uid': pending.firebase_uid, 'email': pending.email}

        res = self.client.post('/api/auth/login/', **self._auth_header('tok'))
        self.assertEqual(res.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(res.data.get('code'), 'account_pending_verification')
        self.assertTrue(res.data.get('data', {}).get('otp_sent'))
        self.assertTrue(mock_urlopen.called)

        # Second immediate login hits cooldown safely (still returns 403 pending, no crash)
        res2 = self.client.post('/api/auth/login/', **self._auth_header('tok'))
        self.assertEqual(res2.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(res2.data.get('code'), 'account_pending_verification')
        self.assertFalse(res2.data.get('data', {}).get('otp_sent'))
        self.assertIn('retry_after_seconds', res2.data.get('data', {}))

    def test_sensitive_data_log_filter(self):
        import logging

        flt = SensitiveDataFilter()
        record = logging.LogRecord(
            name='test',
            level=logging.INFO,
            pathname=__file__,
            lineno=1,
            msg='Authorization: Bearer eyJhbGciOiJSUzI1NiJ9.secret otp="123456" key=xkeysib-abcdef123456',
            args=(),
            exc_info=None,
        )
        flt.filter(record)
        self.assertNotIn('eyJhbGciOiJSUzI1NiJ9', record.getMessage())
        self.assertNotIn('123456', record.getMessage())
        self.assertNotIn('abcdef123456', record.getMessage())
