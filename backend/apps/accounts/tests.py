import re
from datetime import timedelta
from unittest.mock import MagicMock, patch

from django.core import mail
from django.core.cache import cache
from django.core.management import call_command
from django.test import TestCase, override_settings
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.firebase_service import (
    InvalidFirebaseTokenError,
    RevokedFirebaseTokenError,
)
from apps.accounts.logging_filters import SensitiveDataFilter
from apps.accounts.models import EmailOTP, User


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
        self.supervisor = User.objects.create(
            username='sup_fb',
            email='supervisor@sanatery.test',
            full_name='Supervisor User',
            phone='+919800000003',
            firebase_uid='uid-sup-1',
            role=User.Role.SUPERVISOR,
            email_verified=True,
            phone_verified=True,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
        )

    def _auth_header(self, token='fake-valid-token'):
        return {'HTTP_AUTHORIZATION': f'Bearer {token}'}

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_valid_firebase_token_login_and_me(self, mock_verify):
        mock_verify.return_value = {
            'uid': 'uid-admin-1',
            'email': 'admin@sanatery.test',
            'email_verified': True,
        }
        res = self.client.post('/api/auth/login/', **self._auth_header('valid-tok'))
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        self.assertTrue(res.data['success'])
        self.assertEqual(res.data['data']['user']['role'], 'ADMIN')
        self.assertEqual(res.data['data']['user']['firebase_uid'], 'uid-admin-1')

        me_res = self.client.get('/api/auth/me/', **self._auth_header('valid-tok'))
        self.assertEqual(me_res.status_code, status.HTTP_200_OK)
        self.assertEqual(me_res.data['data']['email'], 'admin@sanatery.test')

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
        mock_verify.return_value = {
            'uid': 'uid-unknown-user',
            'email': 'nobody@sanatery.test',
        }
        res = self.client.post('/api/auth/login/', **self._auth_header('tok'))
        self.assertEqual(res.status_code, status.HTTP_404_NOT_FOUND)
        self.assertEqual(res.data.get('code'), 'profile_not_found')

    @patch('apps.accounts.views.sync_firebase_email_verified', return_value=True)
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_full_registration_email_and_phone_verification_flow(self, mock_verify, mock_sync):
        # Step 1: Register init with attempted privilege escalation (role=ADMIN must be ignored!)
        mock_verify.return_value = {
            'uid': 'uid-new-worker',
            'email': 'NewUser@Sanatery.Test',
            'email_verified': False,
        }
        init_res = self.client.post(
            '/api/auth/register/init/',
            {
                'full_name': '  Rajesh   Patel  ',
                'phone': '9876543219',
                'email': 'newuser@sanatery.test',
                'role': 'ADMIN',
            },
            format='json',
            **self._auth_header('tok-new'),
        )
        self.assertEqual(init_res.status_code, status.HTTP_201_CREATED)
        self.assertNotIn('otp', str(init_res.data).lower().replace('otp_sent', ''))
        user = User.objects.get(firebase_uid='uid-new-worker')
        self.assertEqual(user.role, User.Role.SUPERVISOR)
        self.assertEqual(user.full_name, 'Rajesh Patel')
        self.assertEqual(user.phone, '+919876543219')
        self.assertEqual(user.email, 'newuser@sanatery.test')
        self.assertEqual(user.account_status, User.AccountStatus.PENDING_VERIFICATION)
        self.assertFalse(user.is_active)

        # OTP must be hashed in DB, never stored plaintext
        self.assertEqual(len(mail.outbox), 1)
        otp_code = _extract_otp_from_mail(mail.outbox[0])
        otp_record = EmailOTP.objects.get(user=user)
        self.assertNotEqual(otp_record.otp_hash, otp_code)
        self.assertNotIn(otp_code, otp_record.otp_hash)

        # Pending user MUST be blocked from ERP endpoints
        blocked_res = self.client.get('/api/staff/', **self._auth_header('tok-new'))
        self.assertEqual(blocked_res.status_code, status.HTTP_403_FORBIDDEN)

        # Pending user MUST be blocked from login
        login_pending = self.client.post('/api/auth/login/', **self._auth_header('tok-new'))
        self.assertEqual(login_pending.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(login_pending.data.get('code'), 'account_pending_verification')

        # Step 2: Verify email OTP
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

        # Attempt phone sync BEFORE Firebase verifies phone number -> rejected!
        bad_phone_sync = self.client.post(
            '/api/auth/phone/sync/',
            {'phone': '+919876543219'},
            format='json',
            **self._auth_header('tok-new'),
        )
        self.assertEqual(bad_phone_sync.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(bad_phone_sync.data.get('code'), 'phone_not_verified_in_firebase')

        # Step 3: Phone verified in Firebase token -> sync succeeds and activates account!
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
        self.assertTrue(sync_res.data['data']['phone_verified'])
        self.assertTrue(sync_res.data['data']['activated'])

        user.refresh_from_db()
        self.assertEqual(user.account_status, User.AccountStatus.ACTIVE)
        self.assertTrue(user.is_active)

        # Now active user can login and access allowed endpoints
        login_ok = self.client.post('/api/auth/login/', **self._auth_header('tok-new-phone'))
        self.assertEqual(login_ok.status_code, status.HTTP_200_OK)

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_otp_expiry_attempt_limit_cooldown_and_reuse(self, mock_verify):
        mock_verify.return_value = {
            'uid': 'uid-otp-sec',
            'email': 'otpsec@sanatery.test',
        }
        self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'OTP Tester', 'phone': '9876543220'},
            format='json',
            **self._auth_header('tok-otp'),
        )
        user = User.objects.get(firebase_uid='uid-otp-sec')
        code1 = _extract_otp_from_mail(mail.outbox[0])

        # Resend within cooldown must return 429
        resend_early = self.client.post('/api/auth/email-otp/resend/', **self._auth_header('tok-otp'))
        self.assertEqual(resend_early.status_code, status.HTTP_429_TOO_MANY_REQUESTS)
        self.assertEqual(resend_early.data.get('code'), 'otp_cooldown')

        # Backdate last_sent_at to bypass cooldown; verify previous OTP is invalidated
        EmailOTP.objects.filter(user=user).update(last_sent_at=timezone.now() - timedelta(seconds=120))
        resend_ok = self.client.post('/api/auth/email-otp/resend/', **self._auth_header('tok-otp'))
        self.assertEqual(resend_ok.status_code, status.HTTP_200_OK)
        code2 = _extract_otp_from_mail(mail.outbox[1])

        if code1 != code2:
            old_res = self.client.post(
                '/api/auth/email-otp/verify/',
                {'otp': code1},
                format='json',
                **self._auth_header('tok-otp'),
            )
            self.assertEqual(old_res.status_code, status.HTTP_400_BAD_REQUEST)

        # Wrong OTP 5 times invalidates the active code
        wrong_code = '000000' if code2 != '000000' else '111111'
        for _ in range(5):
            r = self.client.post(
                '/api/auth/email-otp/verify/',
                {'otp': wrong_code},
                format='json',
                **self._auth_header('tok-otp'),
            )
            self.assertEqual(r.status_code, status.HTTP_400_BAD_REQUEST)

        # Even correct code must fail after max attempts exceeded
        after_exhaust = self.client.post(
            '/api/auth/email-otp/verify/',
            {'otp': code2},
            format='json',
            **self._auth_header('tok-otp'),
        )
        self.assertEqual(after_exhaust.status_code, status.HTTP_400_BAD_REQUEST)

        # Expired OTP must fail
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

    @override_settings(
        EMAIL_BACKEND='django.core.mail.backends.smtp.EmailBackend',
        EMAIL_HOST='',
        DEFAULT_FROM_EMAIL='',
    )
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_missing_email_config_reported_honestly(self, mock_verify):
        mock_verify.return_value = {
            'uid': 'uid-no-smtp',
            'email': 'nosmtp@sanatery.test',
        }
        res = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'No SMTP User', 'phone': '9876543225'},
            format='json',
            **self._auth_header('tok-nosmtp'),
        )
        self.assertEqual(res.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertEqual(res.data.get('code'), 'email_service_not_configured')

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_duplicate_email_and_phone_prevention(self, mock_verify):
        mock_verify.return_value = {
            'uid': 'uid-dup-1',
            'email': 'admin@sanatery.test',
        }
        res_email = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Dup Email', 'phone': '9876543230'},
            format='json',
            **self._auth_header('tok-dup'),
        )
        self.assertEqual(res_email.status_code, status.HTTP_409_CONFLICT)

        mock_verify.return_value = {
            'uid': 'uid-dup-2',
            'email': 'unique2@sanatery.test',
        }
        res_phone = self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Dup Phone', 'phone': '+919800000001'},
            format='json',
            **self._auth_header('tok-dup2'),
        )
        self.assertEqual(res_phone.status_code, status.HTTP_409_CONFLICT)

    @patch('apps.accounts.views.revoke_firebase_refresh_tokens', return_value=True)
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_role_enforcement_and_admin_management(self, mock_verify, mock_revoke):
        # Supervisor cannot list or manage users
        mock_verify.return_value = {'uid': 'uid-sup-1'}
        sup_res = self.client.get('/api/users/', **self._auth_header('tok-sup'))
        self.assertEqual(sup_res.status_code, status.HTTP_403_FORBIDDEN)

        # Manager cannot list or manage users
        mock_verify.return_value = {'uid': 'uid-manager-1'}
        mgr_res = self.client.get('/api/users/', **self._auth_header('tok-mgr'))
        self.assertEqual(mgr_res.status_code, status.HTTP_403_FORBIDDEN)

        # Admin can create Manager, assign role, deactivate & revoke tokens
        mock_verify.return_value = {'uid': 'uid-admin-1'}
        create_res = self.client.post(
            '/api/users/',
            {
                'full_name': 'Plant Manager',
                'email': 'newmgr@sanatery.test',
                'phone': '9876543240',
                'role': 'MANAGER',
            },
            format='json',
            **self._auth_header('tok-adm'),
        )
        self.assertEqual(create_res.status_code, status.HTTP_201_CREATED)
        new_id = create_res.json()['data']['id']

        role_res = self.client.post(
            f'/api/users/{new_id}/role/',
            {'role': 'SUPERVISOR'},
            format='json',
            **self._auth_header('tok-adm'),
        )
        self.assertEqual(role_res.status_code, status.HTTP_200_OK)
        self.assertEqual(role_res.data['data']['role'], 'SUPERVISOR')

        # Deactivate supervisor
        deact_res = self.client.post(
            f'/api/users/{self.supervisor.id}/deactivate/',
            **self._auth_header('tok-adm'),
        )
        self.assertEqual(deact_res.status_code, status.HTTP_200_OK)
        mock_revoke.assert_called_with('uid-sup-1')

        # Disabled supervisor blocked from login and API
        mock_verify.return_value = {'uid': 'uid-sup-1'}
        disabled_login = self.client.post('/api/auth/login/', **self._auth_header('tok-sup'))
        self.assertEqual(disabled_login.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(disabled_login.data.get('code'), 'account_disabled')

        disabled_api = self.client.get('/api/staff/', **self._auth_header('tok-sup'))
        self.assertEqual(disabled_api.status_code, status.HTTP_403_FORBIDDEN)

        # Admin cannot demote/deactivate/delete self
        mock_verify.return_value = {'uid': 'uid-admin-1'}
        self.assertEqual(
            self.client.post(f'/api/users/{self.admin.id}/deactivate/', **self._auth_header('tok-adm')).status_code,
            status.HTTP_400_BAD_REQUEST,
        )
        self.assertEqual(
            self.client.post(
                f'/api/users/{self.admin.id}/role/',
                {'role': 'MANAGER'},
                format='json',
                **self._auth_header('tok-adm'),
            ).status_code,
            status.HTTP_400_BAD_REQUEST,
        )
        self.assertEqual(
            self.client.delete(f'/api/users/{self.admin.id}/', **self._auth_header('tok-adm')).status_code,
            status.HTTP_400_BAD_REQUEST,
        )

    def test_provision_admin_management_command(self):
        call_command(
            'provision_admin',
            '--email', 'bootstrap@sanatery.test',
            '--full-name', 'Bootstrap Admin',
            '--phone', '9876543250',
        )
        user = User.objects.get(email='bootstrap@sanatery.test')
        self.assertEqual(user.role, User.Role.ADMIN)
        self.assertTrue(user.is_active)
        self.assertTrue(user.is_superuser)
        self.assertEqual(user.phone, '+919876543250')

    def test_sensitive_data_log_filter(self):
        import logging

        flt = SensitiveDataFilter()
        record = logging.LogRecord(
            name='test',
            level=logging.INFO,
            pathname=__file__,
            lineno=1,
            msg='Authorization: Bearer eyJhbGciOiJSUzI1NiJ9.secret otp="123456"',
            args=(),
            exc_info=None,
        )
        flt.filter(record)
        self.assertNotIn('eyJhbGciOiJSUzI1NiJ9', record.getMessage())
        self.assertNotIn('123456', record.getMessage())
