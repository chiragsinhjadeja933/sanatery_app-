from datetime import date

from rest_framework import status
from rest_framework.test import APITestCase

from apps.accounts.models import User
from apps.departments.models import Department
from apps.shifts.models import Shift
from apps.staff.models import Staff


class ShiftAPITests(APITestCase):
    def setUp(self):
        self.admin = User.objects.create_user(
            username='shift_admin',
            email='shift_admin@sanatery.test',
            password=None,
            full_name='Shift Admin',
            role='ADMIN',
            account_status='ACTIVE',
            email_verified=True,
            phone_verified=True,
            firebase_uid='uid-shift-admin',
        )
        self.manager = User.objects.create_user(
            username='shift_manager',
            email='shift_manager@sanatery.test',
            password=None,
            full_name='Shift Manager',
            role='MANAGER',
            account_status='ACTIVE',
            email_verified=True,
            phone_verified=True,
            firebase_uid='uid-shift-manager',
        )
        self.user = User.objects.create_user(
            username='shift_user',
            email='shift_user@sanatery.test',
            password=None,
            full_name='Shift User',
            role='USER',
            account_status='ACTIVE',
            email_verified=True,
            phone_verified=True,
            firebase_uid='uid-shift-user',
        )

    def test_admin_crud_and_overnight_shift(self):
        self.client.force_authenticate(user=self.admin)

        list_res = self.client.get('/api/shifts/')
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        self.assertEqual(list_res.json()['data']['results'], [])

        create_res = self.client.post(
            '/api/shifts/',
            {'name': 'Morning', 'start_time': '08:00', 'end_time': '16:00', 'is_active': True},
            format='json',
        )
        self.assertEqual(create_res.status_code, status.HTTP_201_CREATED)
        shift_id = create_res.json()['data']['id']
        self.assertEqual(float(create_res.json()['data']['duration_hours']), 8.0)

        night_res = self.client.post(
            '/api/shifts/',
            {'name': 'Night', 'start_time': '22:00:00', 'end_time': '06:00:00', 'is_active': True},
            format='json',
        )
        self.assertEqual(night_res.status_code, status.HTTP_201_CREATED)
        self.assertEqual(float(night_res.json()['data']['duration_hours']), 8.0)

        bad_res = self.client.post(
            '/api/shifts/',
            {'name': 'Invalid', 'start_time': '8:00 AM', 'end_time': '4:00 PM'},
            format='json',
        )
        self.assertEqual(bad_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn('start_time', bad_res.json()['errors'])

        update_res = self.client.put(
            f'/api/shifts/{shift_id}/',
            {'name': 'Morning A', 'start_time': '07:00', 'end_time': '15:30', 'is_active': False},
            format='json',
        )
        self.assertEqual(update_res.status_code, status.HTTP_200_OK)
        self.assertEqual(update_res.json()['data']['name'], 'Morning A')
        self.assertEqual(float(update_res.json()['data']['duration_hours']), 8.5)
        self.assertFalse(update_res.json()['data']['is_active'])

        del_res = self.client.delete(f'/api/shifts/{shift_id}/')
        self.assertEqual(del_res.status_code, status.HTTP_204_NO_CONTENT)
        self.assertFalse(Shift.objects.filter(id=shift_id).exists())

    def test_manager_can_crud_and_user_is_read_only(self):
        shift = Shift.objects.create(name='Day', start_time='09:00:00', end_time='17:00:00')

        # Manager can create, update, and delete shifts
        self.client.force_authenticate(user=self.manager)
        self.assertEqual(self.client.get('/api/shifts/').status_code, status.HTTP_200_OK)
        create_res = self.client.post(
            '/api/shifts/',
            {'name': 'Late', 'start_time': '14:00', 'end_time': '22:00'},
            format='json',
        )
        self.assertEqual(create_res.status_code, status.HTTP_201_CREATED)
        late_id = create_res.json()['data']['id']
        self.assertEqual(
            self.client.put(
                f'/api/shifts/{late_id}/',
                {'name': 'Late B', 'start_time': '14:00', 'end_time': '22:30', 'is_active': True},
                format='json',
            ).status_code,
            status.HTTP_200_OK,
        )
        self.assertEqual(
            self.client.delete(f'/api/shifts/{late_id}/').status_code,
            status.HTTP_204_NO_CONTENT,
        )

        # Standard USER remains strictly read-only
        self.client.force_authenticate(user=self.user)
        self.assertEqual(self.client.get('/api/shifts/').status_code, status.HTTP_200_OK)
        self.assertEqual(
            self.client.post(
                '/api/shifts/',
                {'name': 'Blocked', 'start_time': '14:00', 'end_time': '22:00'},
                format='json',
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(
            self.client.put(
                f'/api/shifts/{shift.id}/',
                {'name': 'Day 2', 'start_time': '09:00', 'end_time': '17:00', 'is_active': True},
                format='json',
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(
            self.client.delete(f'/api/shifts/{shift.id}/').status_code,
            status.HTTP_403_FORBIDDEN,
        )

    def test_delete_protected_shift_returns_400(self):
        dept = Department.objects.create(name='Kiln', description='Firing')
        shift = Shift.objects.create(name='Kiln Shift', start_time='06:00:00', end_time='14:00:00')
        Staff.objects.create(
            employee_code='EMP200',
            full_name='Kiln Operator',
            phone='+919876543211',
            joining_date=date.today(),
            department=dept,
            shift=shift,
            designation='Operator',
            monthly_salary='22000.00',
        )

        self.client.force_authenticate(user=self.admin)
        del_res = self.client.delete(f'/api/shifts/{shift.id}/')
        self.assertEqual(del_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(del_res.json().get('code'), 'protected_error')
        self.assertTrue(Shift.objects.filter(id=shift.id).exists())
