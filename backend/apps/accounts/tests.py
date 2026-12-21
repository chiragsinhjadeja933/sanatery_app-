import logging
from datetime import date, time
from decimal import Decimal
from types import SimpleNamespace
from unittest.mock import patch

from django.core.cache import cache
from django.core.management import call_command
from django.db import IntegrityError
from django.test import TestCase, override_settings
from rest_framework import status
from rest_framework.test import APIClient

from apps.accounts.firebase_service import (
    InvalidFirebaseTokenError,
    RevokedFirebaseTokenError,
)
from apps.accounts.logging_filters import SensitiveDataFilter
from apps.accounts.models import Notification, RegistrationRequest, User, UserProvisioningOperation
from apps.attendance.models import Attendance
from apps.departments.models import Department
from apps.payroll.models import Payroll
from apps.shifts.models import Shift
from apps.staff.models import Staff


TEST_AUTH_SETTINGS = {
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


@override_settings(**TEST_AUTH_SETTINGS)
class FirebaseOnboardingAndProvisioningTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

        self.dept = Department.objects.create(name='Ceramics', description='Kiln & Casting')
        self.shift = Shift.objects.create(
            name='Morning',
            start_time=time(8, 0),
            end_time=time(16, 0),
        )

        self.admin = User.objects.create(
            username='admin_fb',
            email='admin@sanatery.test',
            full_name='Admin Operator',
            phone='+919800000001',
            firebase_uid='uid-admin-1',
            role=User.Role.ADMIN,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
            email_verified=True,
            phone_verified=True,
        )
        self.manager = User.objects.create(
            username='manager_fb',
            email='manager@sanatery.test',
            full_name='Plant Manager',
            phone='+919800000002',
            firebase_uid='uid-manager-1',
            role=User.Role.MANAGER,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
            email_verified=True,
            phone_verified=True,
        )
        self.worker_user = User.objects.create(
            username='worker_fb',
            email='worker1@sanatery.test',
            full_name='Worker One',
            phone='+919800000003',
            firebase_uid='uid-worker-1',
            role=User.Role.USER,
            account_status=User.AccountStatus.ACTIVE,
            is_active=True,
            email_verified=True,
            phone_verified=True,
        )
        self.worker_staff = Staff.objects.create(
            user=self.worker_user,
            employee_code='EMP101',
            full_name='Worker One',
            phone='+919800000003',
            joining_date=date(2026, 1, 10),
            department=self.dept,
            designation='Caster',
            shift=self.shift,
            monthly_salary=Decimal('18000.00'),
        )
        self.other_staff = Staff.objects.create(
            employee_code='EMP102',
            full_name='Worker Two',
            phone='+919800000004',
            joining_date=date(2026, 1, 11),
            department=self.dept,
            designation='Polisher',
            shift=self.shift,
            monthly_salary=Decimal('20000.00'),
        )

    def _auth_header(self, token='valid-token'):
        return {'HTTP_AUTHORIZATION': f'Bearer {token}'}

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_invalid_and_revoked_tokens_are_rejected(self, mock_verify):
        mock_verify.side_effect = InvalidFirebaseTokenError('Invalid authentication token.')
        res = self.client.get('/api/me/', **self._auth_header('bad-tok'))
        self.assertEqual(res.status_code, status.HTTP_401_UNAUTHORIZED)

        mock_verify.side_effect = RevokedFirebaseTokenError('Session revoked.')
        res2 = self.client.get('/api/me/', **self._auth_header('revoked-tok'))
        self.assertEqual(res2.status_code, status.HTTP_401_UNAUTHORIZED)

    @patch('apps.accounts.notifications_service.send_fcm_push_notification', side_effect=RuntimeError('Push offline'))
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_flow_a_self_registration_pending_blocks_apis_and_creates_durable_manager_notifications(
        self, mock_verify, _mock_push
    ):
        mock_verify.return_value = {
            'uid': 'uid-applicant-1',
            'email': 'Applicant@Sanatery.Test',
        }
        # Privilege escalation via client role field must be ignored
        with self.captureOnCommitCallbacks(execute=True):
            res = self.client.post(
                '/api/auth/register/init/',
                {
                    'full_name': '  Kiran   Patel ',
                    'phone': '9876543219',
                    'email': 'applicant@sanatery.test',
                    'role': 'ADMIN',
                    'account_status': 'ACTIVE',
                },
                format='json',
                **self._auth_header('tok-applicant'),
            )

        self.assertEqual(res.status_code, status.HTTP_201_CREATED)
        applicant = User.objects.get(firebase_uid='uid-applicant-1')
        self.assertEqual(applicant.role, User.Role.USER)
        self.assertEqual(applicant.account_status, User.AccountStatus.PENDING_APPROVAL)
        self.assertFalse(applicant.is_active)
        self.assertEqual(applicant.email, 'applicant@sanatery.test')
        self.assertEqual(applicant.phone, '+919876543219')
        self.assertIsNone(getattr(applicant, 'staff_profile', None))

        reg_req = RegistrationRequest.objects.get(user=applicant)
        self.assertEqual(reg_req.status, RegistrationRequest.Status.PENDING)

        # Durable notifications exist for both Manager and Admin even though FCM push failed
        mgr_notif = Notification.objects.filter(
            recipient=self.manager,
            notification_type=Notification.Type.REGISTRATION_PENDING,
            related_request=reg_req,
        )
        adm_notif = Notification.objects.filter(
            recipient=self.admin,
            notification_type=Notification.Type.REGISTRATION_PENDING,
            related_request=reg_req,
        )
        self.assertTrue(mgr_notif.exists())
        self.assertTrue(adm_notif.exists())

        # /api/me/ tells client the pending state so router shows awaiting approval screen
        me_res = self.client.get('/api/me/', **self._auth_header('tok-applicant'))
        self.assertEqual(me_res.status_code, status.HTTP_200_OK)
        self.assertEqual(me_res.data['data']['account_status'], 'PENDING_APPROVAL')

        # ALL protected business APIs must reject PENDING_APPROVAL users with 403
        for protected_url in [
            '/api/staff/',
            '/api/staff/me/',
            '/api/attendance/',
            '/api/attendance/me/',
            '/api/payroll/',
            '/api/payroll/me/',
            '/api/advances/',
            '/api/advances/me/',
            '/api/dashboard/kpi/',
            '/api/dashboard/me/',
            '/api/departments/',
            '/api/shifts/',
        ]:
            blocked = self.client.get(protected_url, **self._auth_header('tok-applicant'))
            self.assertEqual(blocked.status_code, status.HTTP_403_FORBIDDEN, msg=f'{protected_url} was not blocked')

    @patch('apps.accounts.notifications_service.send_fcm_push_notification', return_value=0)
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_flow_a_manager_approval_creates_staff_activates_user_and_enforces_self_only_access(
        self, mock_verify, _mock_push
    ):
        # Create pending registration
        mock_verify.return_value = {'uid': 'uid-applicant-approve', 'email': 'newemp@sanatery.test'}
        self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Suresh Verma', 'phone': '9876543288', 'email': 'newemp@sanatery.test'},
            format='json',
            **self._auth_header('tok-app'),
        )
        reg_req = RegistrationRequest.objects.get(email='newemp@sanatery.test')

        # Normal USER cannot list or approve registrations
        mock_verify.return_value = {'uid': 'uid-worker-1'}
        self.assertEqual(
            self.client.get('/api/onboarding/registrations/', **self._auth_header('tok-u')).status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(
            self.client.post(
                f'/api/onboarding/registrations/{reg_req.id}/approve/',
                {'employee_code': 'EMP900', 'department': self.dept.id, 'designation': 'Fitter'},
                format='json',
                **self._auth_header('tok-u'),
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )

        # Manager lists pending registrations and approves
        mock_verify.return_value = {'uid': 'uid-manager-1'}
        list_res = self.client.get('/api/onboarding/registrations/?status=PENDING', **self._auth_header('tok-mgr'))
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        req_items = list_res.json()['data'].get('results', list_res.json()['data'])
        self.assertEqual(len(req_items), 1)

        approve_res = self.client.post(
            f'/api/onboarding/registrations/{reg_req.id}/approve/',
            {
                'employee_code': 'EMP555',
                'department': self.dept.id,
                'shift': self.shift.id,
                'designation': 'Kiln Operator',
                'monthly_salary': '22000.00',
                'manager_notes': 'Verified Aadhaar in office',
            },
            format='json',
            **self._auth_header('tok-mgr'),
        )
        self.assertEqual(approve_res.status_code, status.HTTP_200_OK)

        applicant = User.objects.get(email='newemp@sanatery.test')
        reg_req.refresh_from_db()
        self.assertEqual(applicant.account_status, User.AccountStatus.ACTIVE)
        self.assertTrue(applicant.is_active)
        self.assertEqual(applicant.role, User.Role.USER)
        self.assertEqual(applicant.approved_by, self.manager)
        self.assertIsNotNone(applicant.approved_at)
        self.assertEqual(reg_req.status, RegistrationRequest.Status.APPROVED)

        linked_staff = Staff.objects.get(user=applicant)
        self.assertEqual(linked_staff.employee_code, 'EMP555')
        self.assertEqual(linked_staff.department_id, self.dept.id)
        self.assertEqual(linked_staff.monthly_salary, Decimal('22000.00'))

        # Approval notification exists for user
        self.assertTrue(
            Notification.objects.filter(
                recipient=applicant,
                notification_type=Notification.Type.REGISTRATION_APPROVED,
            ).exists()
        )

        # Approved user now signs in and accesses ONLY own data
        mock_verify.return_value = {'uid': 'uid-applicant-approve'}
        login_res = self.client.post('/api/auth/login/', **self._auth_header('tok-app'))
        self.assertEqual(login_res.status_code, status.HTTP_200_OK)
        self.assertEqual(login_res.data['data']['user']['staff_id'], linked_staff.id)

        own_staff = self.client.get('/api/staff/', **self._auth_header('tok-app'))
        self.assertEqual(own_staff.status_code, status.HTTP_200_OK)
        own_data = own_staff.json()['data']
        results = own_data.get('results', own_data)
        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]['id'], linked_staff.id)

        coworker_detail = self.client.get(f'/api/staff/{self.other_staff.id}/', **self._auth_header('tok-app'))
        self.assertEqual(coworker_detail.status_code, status.HTTP_404_NOT_FOUND)

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_rejected_and_disabled_users_blocked_and_manager_notes_hidden(self, mock_verify):
        mock_verify.return_value = {'uid': 'uid-app-rej', 'email': 'rej@sanatery.test'}
        self.client.post(
            '/api/auth/register/init/',
            {'full_name': 'Reject Candidate', 'phone': '9876543277', 'email': 'rej@sanatery.test'},
            format='json',
            **self._auth_header('tok-rej'),
        )
        reg_req = RegistrationRequest.objects.get(email='rej@sanatery.test')

        secret_note = 'CONFIDENTIAL_HR_NOTE_123'
        mock_verify.return_value = {'uid': 'uid-manager-1'}
        rej_res = self.client.post(
            f'/api/onboarding/registrations/{reg_req.id}/reject/',
            {'manager_notes': secret_note},
            format='json',
            **self._auth_header('tok-mgr'),
        )
        self.assertEqual(rej_res.status_code, status.HTTP_200_OK)

        # Rejected user /me and /auth/login do NOT expose manager_notes and business APIs remain blocked
        mock_verify.return_value = {'uid': 'uid-app-rej'}
        me_res = self.client.get('/api/me/', **self._auth_header('tok-rej'))
        self.assertEqual(me_res.status_code, status.HTTP_200_OK)
        self.assertEqual(me_res.data['data']['account_status'], 'REJECTED')
        self.assertNotIn(secret_note, str(me_res.data))

        login_res = self.client.post('/api/auth/login/', **self._auth_header('tok-rej'))
        self.assertEqual(login_res.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(login_res.data.get('code'), 'account_rejected')
        self.assertNotIn(secret_note, str(login_res.data))

        self.assertEqual(
            self.client.get('/api/staff/me/', **self._auth_header('tok-rej')).status_code,
            status.HTTP_403_FORBIDDEN,
        )

        # Disabled user also blocked
        self.worker_user.account_status = User.AccountStatus.DISABLED
        self.worker_user.is_active = False
        self.worker_user.save(update_fields=['account_status', 'is_active'])
        mock_verify.return_value = {'uid': 'uid-worker-1'}
        self.assertEqual(
            self.client.get('/api/attendance/me/', **self._auth_header('tok-dis')).status_code,
            status.HTTP_403_FORBIDDEN,
        )

    @patch('apps.accounts.notifications_service.send_fcm_push_notification', return_value=0)
    @patch('apps.accounts.views.create_firebase_user')
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_flow_b_manager_direct_provisioning_idempotency_password_safety_and_forced_reset(
        self, mock_verify, mock_fb_create, _mock_push
    ):
        mock_fb_create.return_value = SimpleNamespace(uid='uid-provisioned-1')
        temp_pw = 'TempPass@2026!'

        # Normal USER cannot provision users
        mock_verify.return_value = {'uid': 'uid-worker-1'}
        self.assertEqual(
            self.client.post(
                '/api/onboarding/users/create/',
                {
                    'full_name': 'Blocked Create',
                    'phone': '9876500111',
                    'employee_code': 'EMP700',
                    'email': 'blocked@sanatery.test',
                    'department': self.dept.id,
                    'designation': 'Helper',
                    'temporary_password': temp_pw,
                    'operation_id': 'op-unauth-1',
                },
                format='json',
                **self._auth_header('tok-u'),
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(mock_fb_create.call_count, 0)

        # Manager provisions user + staff cleanly with Idempotency-Key / operation_id
        mock_verify.return_value = {'uid': 'uid-manager-1'}
        payload = {
            'full_name': 'Ramesh Chauhan',
            'phone': '9876543266',
            'employee_code': 'EMP601',
            'email': 'Ramesh@Sanatery.Test',
            'department': self.dept.id,
            'shift': self.shift.id,
            'designation': 'Glaze Operator',
            'joining_date': '2026-12-20',
            'monthly_salary': '25000.00',
            'temporary_password': temp_pw,
            'operation_id': 'op-mgr-create-601',
        }
        create_res = self.client.post(
            '/api/onboarding/users/create/',
            payload,
            format='json',
            **self._auth_header('tok-mgr'),
        )
        self.assertEqual(create_res.status_code, status.HTTP_201_CREATED)
        self.assertEqual(mock_fb_create.call_count, 1)

        # Temporary password must NEVER be stored or returned
        self.assertNotIn(temp_pw, str(create_res.data))
        created_user = User.objects.get(email='ramesh@sanatery.test')
        self.assertEqual(created_user.firebase_uid, 'uid-provisioned-1')
        self.assertEqual(created_user.role, User.Role.USER)
        self.assertEqual(created_user.account_status, User.AccountStatus.ACTIVE)
        self.assertTrue(created_user.must_change_password)
        self.assertFalse(created_user.has_usable_password())
        self.assertNotIn(temp_pw, created_user.password)

        created_staff = Staff.objects.get(user=created_user)
        self.assertEqual(created_staff.employee_code, 'EMP601')
        self.assertEqual(created_staff.monthly_salary, Decimal('25000.00'))

        # Network retry with SAME operation_id replays response WITHOUT second Firebase create or Staff duplicate
        retry_res = self.client.post(
            '/api/onboarding/users/create/',
            payload,
            format='json',
            **self._auth_header('tok-mgr'),
        )
        self.assertIn(retry_res.status_code, [status.HTTP_200_OK, status.HTTP_201_CREATED])
        self.assertEqual(mock_fb_create.call_count, 1)
        self.assertEqual(Staff.objects.filter(employee_code='EMP601').count(), 1)
        self.assertEqual(User.objects.filter(email='ramesh@sanatery.test').count(), 1)

        # Duplicate email or employee_code with NEW operation_id must be rejected cleanly
        dup_code_res = self.client.post(
            '/api/onboarding/users/create/',
            {**payload, 'email': 'other@sanatery.test', 'phone': '9876543267', 'operation_id': 'op-dup-code'},
            format='json',
            **self._auth_header('tok-mgr'),
        )
        self.assertEqual(dup_code_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(mock_fb_create.call_count, 1)

        # First login of provisioned user: /api/auth/login/ and /api/me/ work & report must_change_password=True
        mock_verify.return_value = {'uid': 'uid-provisioned-1'}
        first_login = self.client.post('/api/auth/login/', **self._auth_header('tok-prov'))
        self.assertEqual(first_login.status_code, status.HTTP_200_OK)
        self.assertTrue(first_login.data['data']['user']['must_change_password'])

        # Business APIs MUST remain blocked while must_change_password=True
        for blocked_url in ['/api/staff/me/', '/api/attendance/me/', '/api/payroll/me/', '/api/dashboard/me/']:
            res_blocked = self.client.get(blocked_url, **self._auth_header('tok-prov'))
            self.assertEqual(res_blocked.status_code, status.HTTP_403_FORBIDDEN)
            self.assertEqual(res_blocked.data.get('code'), 'password_change_required')

        # Complete password change (after client Firebase updatePassword)
        pw_done = self.client.post('/api/auth/password-changed/', **self._auth_header('tok-prov-fresh'))
        self.assertEqual(pw_done.status_code, status.HTTP_200_OK)
        self.assertFalse(pw_done.data['data']['must_change_password'])

        created_user.refresh_from_db()
        self.assertFalse(created_user.must_change_password)
        self.assertIsNotNone(created_user.password_changed_at)

        # Now user can access ONLY own staff data
        own_after = self.client.get('/api/staff/me/', **self._auth_header('tok-prov-fresh'))
        self.assertEqual(own_after.status_code, status.HTTP_200_OK)
        self.assertEqual(own_after.json()['data']['employee_code'], 'EMP601')

    @patch('apps.accounts.views.delete_firebase_user', return_value=True)
    @patch('apps.accounts.views.create_firebase_user')
    @patch('apps.accounts.views.Staff.save', side_effect=IntegrityError('simulated db failure'))
    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_flow_b_db_failure_compensates_by_deleting_created_firebase_user(
        self, mock_verify, _mock_staff_save, mock_fb_create, mock_fb_delete
    ):
        mock_verify.return_value = {'uid': 'uid-manager-1'}
        mock_fb_create.return_value = SimpleNamespace(uid='uid-orphan-999')

        res = self.client.post(
            '/api/onboarding/users/create/',
            {
                'full_name': 'Rollback Test',
                'phone': '9876543255',
                'employee_code': 'EMP699',
                'email': 'rollback@sanatery.test',
                'department': self.dept.id,
                'designation': 'Tester',
                'monthly_salary': '15000.00',
                'temporary_password': 'TempPass@2026!',
                'operation_id': 'op-rollback-999',
            },
            format='json',
            **self._auth_header('tok-mgr'),
        )
        self.assertIn(res.status_code, [status.HTTP_400_BAD_REQUEST, status.HTTP_409_CONFLICT, status.HTTP_500_INTERNAL_SERVER_ERROR])
        mock_fb_delete.assert_called_once_with('uid-orphan-999')
        self.assertFalse(User.objects.filter(email='rollback@sanatery.test').exists())
        op = UserProvisioningOperation.objects.get(operation_id='op-rollback-999')
        self.assertEqual(op.status, UserProvisioningOperation.Status.COMPENSATED)

    @patch('apps.accounts.authentication.verify_firebase_id_token')
    def test_notifications_are_recipient_scoped_and_mark_read(self, mock_verify):
        n_mgr = Notification.objects.create(
            recipient=self.manager,
            notification_type=Notification.Type.SYSTEM,
            title='Manager Alert',
            message='For manager only',
        )
        n_usr = Notification.objects.create(
            recipient=self.worker_user,
            notification_type=Notification.Type.REGISTRATION_APPROVED,
            title='Approved',
            message='Welcome',
        )

        mock_verify.return_value = {'uid': 'uid-worker-1'}
        list_res = self.client.get('/api/notifications/', **self._auth_header('tok-u'))
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        ids = [item['id'] for item in list_res.json()['data']['results']]
        self.assertEqual(ids, [n_usr.id])

        # IDOR protection: worker cannot mark manager's notification read
        idor_res = self.client.post(f'/api/notifications/{n_mgr.id}/read/', **self._auth_header('tok-u'))
        self.assertEqual(idor_res.status_code, status.HTTP_404_NOT_FOUND)

        read_res = self.client.post(f'/api/notifications/{n_usr.id}/read/', **self._auth_header('tok-u'))
        self.assertEqual(read_res.status_code, status.HTTP_200_OK)
        n_usr.refresh_from_db()
        self.assertTrue(n_usr.is_read)
        self.assertIsNotNone(n_usr.read_at)

    def test_sensitive_data_filter_redacts_tokens_passwords_and_temp_passwords(self):
        flt = SensitiveDataFilter()
        record = logging.LogRecord(
            name='test',
            level=logging.INFO,
            pathname=__file__,
            lineno=1,
            msg='Bearer eyJhbGciOiJSUzI1NiJ9.secret temporary_password="TempPass@2026!"',
            args=(),
            exc_info=None,
        )
        flt.filter(record)
        self.assertNotIn('eyJhbGciOiJSUzI1NiJ9', record.getMessage())
        self.assertNotIn('TempPass@2026!', record.getMessage())
