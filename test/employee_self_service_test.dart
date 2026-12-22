import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sanatery_app/core/network/api_response.dart';
import 'package:sanatery_app/features/advances/models/advance_model.dart';
import 'package:sanatery_app/features/advances/providers/advance_provider.dart';
import 'package:sanatery_app/features/advances/repositories/advance_repository.dart';
import 'package:sanatery_app/features/attendance/models/attendance_model.dart';
import 'package:sanatery_app/features/attendance/providers/attendance_provider.dart';
import 'package:sanatery_app/features/attendance/repositories/attendance_repository.dart';
import 'package:sanatery_app/features/auth/models/auth_models.dart';
import 'package:sanatery_app/features/auth/models/user_model.dart';
import 'package:sanatery_app/features/auth/providers/auth_provider.dart';
import 'package:sanatery_app/features/auth/providers/user_provider.dart';
import 'package:sanatery_app/features/auth/repositories/auth_repository.dart';
import 'package:sanatery_app/features/auth/repositories/user_repository.dart';
import 'package:sanatery_app/features/auth/views/users_screen.dart';
import 'package:sanatery_app/features/dashboard/models/dashboard_kpi_model.dart';
import 'package:sanatery_app/features/dashboard/models/employee_dashboard_model.dart';
import 'package:sanatery_app/features/dashboard/providers/dashboard_provider.dart';
import 'package:sanatery_app/features/dashboard/repositories/dashboard_repository.dart';
import 'package:sanatery_app/features/dashboard/views/main_navigation_shell.dart';
import 'package:sanatery_app/features/departments/models/department_model.dart';
import 'package:sanatery_app/features/departments/providers/department_provider.dart';
import 'package:sanatery_app/features/departments/repositories/department_repository.dart';
import 'package:sanatery_app/features/employee/views/employee_self_service_screens.dart';
import 'package:sanatery_app/features/payroll/models/payroll_model.dart';
import 'package:sanatery_app/features/payroll/providers/payroll_provider.dart';
import 'package:sanatery_app/features/payroll/repositories/payroll_repository.dart';
import 'package:sanatery_app/features/staff/models/staff_model.dart';
import 'package:sanatery_app/features/staff/providers/staff_provider.dart';
import 'package:sanatery_app/features/staff/repositories/staff_repository.dart';

class _FakeAuthRepo extends AuthRepository {}

class _TestAuthNotifier extends AuthNotifier {
  _TestAuthNotifier(UserModel user) : super(_FakeAuthRepo()) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      baseUrl: 'http://127.0.0.1:8000/api/',
    );
  }

  @override
  Future<void> checkAuth() async {}
}

class _FakeDashboardRepository extends DashboardRepository {
  final bool unlinked;

  _FakeDashboardRepository({this.unlinked = false});

  @override
  Future<ApiResponse<DashboardKpiModel>> getKpis() async {
    return ApiResponse.success(
      DashboardKpiModel(
        totalActiveStaff: 6,
        totalInactiveStaff: 0,
        totalDepartments: 5,
        totalShifts: 3,
        todayDate: '2026-12-21',
        presentToday: 5,
        halfDayToday: 1,
        absentToday: 0,
        leaveToday: 0,
        unmarkedToday: 0,
        todayOtHours: 2.0,
        hasFinancialMetrics: true,
        payrollMonth: 12,
        payrollYear: 2026,
        totalNetPayroll: 150000,
        finalizedPayrollCount: 0,
        draftPayrollCount: 6,
        totalAdvancesDisbursed: 2000,
      ),
    );
  }

  @override
  Future<ApiResponse<EmployeeDashboardModel>> getMyDashboard() async {
    if (unlinked) {
      return ApiResponse.error(
        'Your user account is not linked to an employee profile. Please contact an Administrator.',
        statusCode: 403,
      );
    }
    return ApiResponse.success(
      EmployeeDashboardModel.fromJson({
        'profile': {
          'id': 1,
          'employee_code': 'EMP001',
          'full_name': 'Rahul Patel',
          'phone': '9876500001',
          'joining_date': '2024-01-15',
          'department': 1,
          'department_name': 'Production',
          'designation': 'Senior Operator',
          'shift_name': 'Morning Shift',
          'salary_type': 'MONTHLY',
          'monthly_salary': '32000.00',
          'daily_salary': '1066.67',
          'hourly_salary': '133.33',
          'status': 'ACTIVE',
        },
        'today_attendance': {
          'date': '2026-12-21',
          'status': 'PRESENT',
          'overtime_hours': '2.00',
          'overtime_payment_amount': '250.00',
          'remarks': 'Evening batch',
        },
        'current_month_attendance': {
          'month': 12,
          'year': 2026,
          'days_present': 18,
          'days_half_day': 1,
          'days_absent': 1,
          'days_leave': 0,
          'paid_days': '18.50',
          'overtime_hours': '4.00',
          'overtime_payment_amount': '500.00',
        },
        'current_month_payroll': {
          'id': 10,
          'staff': 1,
          'employee_code': 'EMP001',
          'staff_name': 'Rahul Patel',
          'department_name': 'Production',
          'shift_name': 'Morning Shift',
          'month': 12,
          'year': 2026,
          'total_working_days': 30,
          'days_present': '18.0',
          'days_half_day': '1.0',
          'days_absent': '1.0',
          'days_leave': '0.0',
          'paid_days': '18.50',
          'overtime_hours': '4.00',
          'overtime_amount': '500.00',
          'overtime_payment_amount': '500.00',
          'base_salary': '32000.00',
          'base_payable': '19733.33',
          'calculated_earned_salary': '19733.33',
          'attendance_deduction': '12266.67',
          'advance_deduction': '2000.00',
          'other_deductions': '0.00',
          'other_bonuses': '0.00',
          'gross_salary': '20233.33',
          'net_salary': '18233.33',
          'status': 'DRAFT',
          'is_finalized': false,
        },
        'current_month_advances': {'count': 1, 'total_amount': '2000.00'},
      }),
    );
  }
}

class _FakeStaffRepository extends StaffRepository {
  @override
  Future<ApiResponse<List<StaffModel>>> getStaffList({
    String? search,
    int? departmentId,
    int? shiftId,
    String? status,
    int? page,
    int pageSize = 100,
  }) async => ApiResponse.success([]);

  @override
  Future<ApiResponse<StaffModel>> getMyProfile() async {
    return ApiResponse.success(
      StaffModel(
        id: 1,
        employeeCode: 'EMP001',
        fullName: 'Rahul Patel',
        phone: '9876500001',
        joiningDate: '2024-01-15',
        departmentId: 1,
        departmentName: 'Production',
        designation: 'Senior Operator',
        shiftName: 'Morning Shift',
        salaryType: 'MONTHLY',
        monthlySalary: 32000.0,
        dailySalary: 1066.67,
        hourlySalary: 133.33,
        activeSalaryEffectiveFrom: '2024-01-15',
        status: 'ACTIVE',
      ),
    );
  }
}

class _FakeDepartmentRepository extends DepartmentRepository {
  @override
  Future<ApiResponse<List<DepartmentModel>>> getDepartments({
    bool? isActive,
  }) async => ApiResponse.success([]);
}

class _FakeAttendanceRepository extends AttendanceRepository {
  @override
  Future<ApiResponse<List<AttendanceRosterItem>>> getDailyRoster({
    required String date,
    int? departmentId,
  }) async => ApiResponse.success([]);

  @override
  Future<ApiResponse<AttendanceSummaryModel>> getAttendanceSummary(
    String date,
  ) async => ApiResponse.success(
    AttendanceSummaryModel(
      date: date,
      totalActiveStaff: 0,
      presentCount: 0,
      halfDayCount: 0,
      absentCount: 0,
      leaveCount: 0,
      unmarkedCount: 0,
      totalOvertimeHours: 0,
    ),
  );

  @override
  Future<ApiResponse<List<AttendanceRecordModel>>> getMyAttendanceRecords({
    int? month,
    int? year,
  }) async {
    return ApiResponse.success([
      AttendanceRecordModel(
        id: 1,
        staffId: 1,
        employeeCode: 'EMP001',
        staffName: 'Rahul Patel',
        departmentName: 'Production',
        date: '2026-12-21',
        status: 'PRESENT',
        overtimeHours: 2.0,
        overtimePaymentAmount: 250.0,
        paidDayWeight: 1.0,
        remarks: 'Evening batch',
      ),
    ]);
  }
}

class _FakePayrollRepository extends PayrollRepository {
  @override
  Future<ApiResponse<List<PayrollModel>>> getPayrolls({
    required int month,
    required int year,
    int? departmentId,
    String? status,
    int pageSize = 100,
  }) async => ApiResponse.success([]);

  @override
  Future<ApiResponse<PayrollSummaryModel>> getPayrollSummary({
    required int month,
    required int year,
  }) async => ApiResponse.success(
    PayrollSummaryModel(
      month: month,
      year: year,
      totalRecords: 0,
      draftCount: 0,
      finalizedCount: 0,
      totalNetSalary: 0,
      totalGrossSalary: 0,
      totalAdvanceDeductions: 0,
      totalOvertimeAmount: 0,
    ),
  );

  @override
  Future<ApiResponse<List<PayrollModel>>> getMyPayrolls({
    int? month,
    int? year,
  }) async {
    return ApiResponse.success([]);
  }
}

class _FakeAdvanceRepository extends AdvanceRepository {
  @override
  Future<ApiResponse<List<AdvanceSalaryModel>>> getAdvances({
    int? month,
    int? year,
    int? staffId,
    String? status,
    int pageSize = 100,
  }) async => ApiResponse.success([]);

  @override
  Future<ApiResponse<List<AdvanceSalaryModel>>> getMyAdvances({
    int? month,
    int? year,
    String? status,
  }) async => ApiResponse.success([]);
}

UserModel _user(UserRole role) {
  return UserModel(
    id: 1,
    username: role.name,
    email: '${role.name}@factory.local',
    firstName: role.displayName,
    lastName: 'User',
    role: role,
    phone: '9876500001',
    staffId: role == UserRole.user ? 1 : null,
  );
}

class _FakeUserRepository extends UserRepository {
  final List<UserModel> users;

  _FakeUserRepository({this.users = const []});

  @override
  Future<ApiResponse<List<UserModel>>> getUsers({
    String? search,
    String? role,
    String? accountStatus,
  }) async => ApiResponse.success(users);

  @override
  Future<ApiResponse<UserSummaryStats>> getSummary() async =>
      ApiResponse.success(
        UserSummaryStats(
          totalUsers: users.where((u) => u.isUser).length,
          totalManagers: users.where((u) => u.isManager).length,
          totalAdmins: users.where((u) => u.isAdmin).length,
          activeAccounts: users.where((u) => u.isOperational).length,
        ),
      );
}

Widget _buildShell(UserModel user, {bool unlinked = false}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith((_) => _TestAuthNotifier(user)),
      userRepositoryProvider.overrideWithValue(_FakeUserRepository()),
      dashboardRepositoryProvider.overrideWithValue(
        _FakeDashboardRepository(unlinked: unlinked),
      ),
      staffRepositoryProvider.overrideWithValue(_FakeStaffRepository()),
      departmentRepositoryProvider.overrideWithValue(
        _FakeDepartmentRepository(),
      ),
      attendanceRepositoryProvider.overrideWithValue(
        _FakeAttendanceRepository(),
      ),
      payrollRepositoryProvider.overrideWithValue(_FakePayrollRepository()),
      advanceRepositoryProvider.overrideWithValue(_FakeAdvanceRepository()),
    ],
    child: const MaterialApp(home: MainNavigationShell()),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('USER Role Navigation & Self-Service Tests', () {
    test('UserRole maps ADMIN, MANAGER, and USER strings without EMPLOYEE', () {
      expect(UserRole.values, [
        UserRole.admin,
        UserRole.manager,
        UserRole.user,
      ]);
      expect(UserRole.fromString('USER'), UserRole.user);
      expect(UserRole.user.displayName, 'User');
      expect(UserRole.user.apiValue, 'USER');
    });

    testWidgets(
      'USER sees personal self-service dashboard/tabs and hides all management/admin controls',
      (tester) async {
        await tester.pumpWidget(_buildShell(_user(UserRole.user)));
        await tester.pumpAndSettle();

        // Bottom navigation has personal tabs only
        expect(find.text('My Home'), findsOneWidget);
        expect(find.text('Attendance'), findsOneWidget);
        expect(find.text('Payslips'), findsOneWidget);
        expect(find.text('Advances'), findsOneWidget);
        expect(find.text('My Profile'), findsWidgets);

        // Management/Admin tabs & actions must NOT appear
        expect(find.text('Roster'), findsNothing);
        expect(find.text('Staff'), findsNothing);
        expect(find.text('Add Staff'), findsNothing);
        expect(find.text('Finalize All'), findsNothing);
        expect(find.text('Quick Operational Actions'), findsNothing);

        // Personal dashboard shows own profile, OT hours & payment, and net salary
        expect(find.text('Rahul Patel'), findsOneWidget);
        expect(find.textContaining('OT: 2.00 hrs'), findsOneWidget);
        expect(find.textContaining('18,233'), findsOneWidget);

        // Drawer must hide management & admin config entries
        tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
        await tester.pumpAndSettle();
        expect(find.text('Staff Directory'), findsNothing);
        expect(find.text('Daily Roster Sheet'), findsNothing);
        expect(find.text('Departments Configuration'), findsNothing);
        expect(find.text('Work Shift Schedules'), findsNothing);
        expect(find.text('User & Role Accounts'), findsNothing);
        expect(find.text('My Dashboard'), findsOneWidget);
      },
    );

    testWidgets(
      'Unlinked USER account renders clear authorization error safely',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (_) => _TestAuthNotifier(_user(UserRole.user)),
              ),
              dashboardRepositoryProvider.overrideWithValue(
                _FakeDashboardRepository(unlinked: true),
              ),
            ],
            child: const MaterialApp(home: EmployeeDashboardScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('not linked to an employee profile'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'MANAGER retains management navigation including User & Role Accounts',
      (tester) async {
        await tester.pumpWidget(_buildShell(_user(UserRole.manager)));
        await tester.pumpAndSettle();

        expect(find.text('Dashboard'), findsOneWidget);
        expect(find.text('Staff'), findsOneWidget);
        expect(find.text('Roster'), findsOneWidget);
        expect(find.text('Advances'), findsOneWidget);
        expect(find.text('Payroll'), findsOneWidget);

        tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
        await tester.pumpAndSettle();
        expect(find.text('Staff Directory'), findsOneWidget);
        expect(find.text('Daily Roster Sheet'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('User & Role Accounts'),
          100,
          scrollable: find.descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('User & Role Accounts'), findsOneWidget);
      },
    );

    testWidgets(
      'UsersScreen allows Manager to manage USER accounts without role promotion or Admin edits',
      (tester) async {
        final targetUser = UserModel(
          id: 10,
          username: 'worker',
          email: 'worker@factory.local',
          firstName: 'Test',
          lastName: 'Worker',
          role: UserRole.user,
          phone: '9876543210',
        );
        final adminUser = UserModel(
          id: 20,
          username: 'boss',
          email: 'boss@factory.local',
          firstName: 'Factory',
          lastName: 'Admin',
          role: UserRole.admin,
          phone: '9876543219',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (_) => _TestAuthNotifier(_user(UserRole.manager)),
              ),
              userRepositoryProvider.overrideWithValue(
                _FakeUserRepository(users: [targetUser, adminUser]),
              ),
            ],
            child: const MaterialApp(home: UsersScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final menuButtons = find.byType(PopupMenuButton<String>);
        expect(menuButtons, findsNWidgets(2));

        // Open menu for USER account
        await tester.tap(menuButtons.at(0));
        await tester.pumpAndSettle();
        expect(find.text('Promote to Manager'), findsNothing);
        expect(find.text('Demote to User'), findsNothing);
        expect(find.text('Link Employee Profile'), findsOneWidget);
        expect(find.text('Suspend Account'), findsOneWidget);
        expect(find.text('Deactivate Account'), findsOneWidget);
        expect(find.text('Initiate Password Reset'), findsOneWidget);
        expect(find.text('View Audit History'), findsOneWidget);

        // Dismiss menu and open menu for ADMIN account
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await tester.tap(menuButtons.at(1));
        await tester.pumpAndSettle();
        expect(find.text('Suspend Account'), findsNothing);
        expect(find.text('Deactivate Account'), findsNothing);
        expect(find.text('Link Employee Profile'), findsNothing);
        expect(find.text('Initiate Password Reset'), findsNothing);
        expect(find.text('View Audit History'), findsOneWidget);
      },
    );
  });
}
