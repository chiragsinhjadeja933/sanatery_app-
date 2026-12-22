from datetime import date

from rest_framework import status
from rest_framework.test import APITestCase

from apps.accounts.models import User
from apps.departments.models import Department
from apps.staff.models import Staff


class DepartmentAPITests(APITestCase):
    def setUp(self):
        self.admin = User.objects.create_user(
            username='dept_admin',
            email='dept_admin@sanatery.test',
            password=None,
            full_name='Dept Admin',
            role='ADMIN',
            account_status='ACTIVE',
            email_verified=True,
            phone_verified=True,
            firebase_uid='uid-dept-admin',
        )
        self.manager = User.objects.create_user(
            username='dept_manager',
            email='dept_manager@sanatery.test',
            password=None,
            full_name='Dept Manager',
            role='MANAGER',
            account_status='ACTIVE',
            email_verified=True,
            phone_verified=True,
            firebase_uid='uid-dept-manager',
        )
        self.user = User.objects.create_user(
            username='dept_user',
            email='dept_user@sanatery.test',
            password=None,
            full_name='Dept User',
            role='USER',
            account_status='ACTIVE',
            email_verified=True,
            phone_verified=True,
            firebase_uid='uid-dept-user',
        )

    def test_admin_crud_lifecycle(self):
        self.client.force_authenticate(user=self.admin)

        list_res = self.client.get('/api/departments/')
        self.assertEqual(list_res.status_code, status.HTTP_200_OK)
        self.assertEqual(list_res.json()['data']['results'], [])

        create_res = self.client.post(
            '/api/departments/',
            {'name': 'Casting', 'description': 'Slip casting floor', 'is_active': True},
            format='json',
        )
        self.assertEqual(create_res.status_code, status.HTTP_201_CREATED)
        dept_id = create_res.json()['data']['id']

        dup_res = self.client.post(
            '/api/departments/',
            {'name': 'Casting', 'description': 'Duplicate'},
            format='json',
        )
        self.assertEqual(dup_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn('name', dup_res.json()['errors'])

        update_res = self.client.put(
            f'/api/departments/{dept_id}/',
            {'name': 'Casting Unit', 'description': 'Updated', 'is_active': False},
            format='json',
        )
        self.assertEqual(update_res.status_code, status.HTTP_200_OK)
        self.assertEqual(update_res.json()['data']['name'], 'Casting Unit')
        self.assertFalse(update_res.json()['data']['is_active'])

        del_res = self.client.delete(f'/api/departments/{dept_id}/')
        self.assertEqual(del_res.status_code, status.HTTP_204_NO_CONTENT)
        self.assertFalse(Department.objects.filter(id=dept_id).exists())

    def test_manager_can_crud_and_user_is_read_only(self):
        dept = Department.objects.create(name='Glazing', description='Glaze line')

        # Manager can create, update, and delete departments
        self.client.force_authenticate(user=self.manager)
        self.assertEqual(
            self.client.get('/api/departments/').status_code,
            status.HTTP_200_OK,
        )
        create_res = self.client.post(
            '/api/departments/',
            {'name': 'Kiln', 'description': 'Firing unit'},
            format='json',
        )
        self.assertEqual(create_res.status_code, status.HTTP_201_CREATED)
        kiln_id = create_res.json()['data']['id']
        self.assertEqual(
            self.client.put(
                f'/api/departments/{kiln_id}/',
                {'name': 'Kiln Unit', 'is_active': True},
                format='json',
            ).status_code,
            status.HTTP_200_OK,
        )
        self.assertEqual(
            self.client.delete(f'/api/departments/{kiln_id}/').status_code,
            status.HTTP_204_NO_CONTENT,
        )

        # Standard USER remains strictly read-only
        self.client.force_authenticate(user=self.user)
        self.assertEqual(
            self.client.get('/api/departments/').status_code,
            status.HTTP_200_OK,
        )
        self.assertEqual(
            self.client.post('/api/departments/', {'name': 'Forbidden'}, format='json').status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(
            self.client.put(
                f'/api/departments/{dept.id}/',
                {'name': 'Glazing 2', 'is_active': True},
                format='json',
            ).status_code,
            status.HTTP_403_FORBIDDEN,
        )
        self.assertEqual(
            self.client.delete(f'/api/departments/{dept.id}/').status_code,
            status.HTTP_403_FORBIDDEN,
        )

    def test_delete_protected_department_returns_400(self):
        dept = Department.objects.create(name='Packaging', description='Pack line')
        Staff.objects.create(
            employee_code='EMP100',
            full_name='Test Worker',
            phone='+919876543210',
            joining_date=date.today(),
            department=dept,
            designation='Packer',
            monthly_salary='18000.00',
        )

        self.client.force_authenticate(user=self.admin)
        del_res = self.client.delete(f'/api/departments/{dept.id}/')
        self.assertEqual(del_res.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertEqual(del_res.json().get('code'), 'protected_error')
        self.assertTrue(Department.objects.filter(id=dept.id).exists())
