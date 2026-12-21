import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sanatery_app/core/network/api_response.dart';
import 'package:sanatery_app/features/auth/models/user_model.dart';
import 'package:sanatery_app/features/auth/providers/auth_provider.dart';
import 'package:sanatery_app/features/auth/repositories/auth_repository.dart';
import 'package:sanatery_app/features/departments/models/department_model.dart';
import 'package:sanatery_app/features/departments/providers/department_provider.dart';
import 'package:sanatery_app/features/departments/repositories/department_repository.dart';
import 'package:sanatery_app/features/shifts/models/shift_model.dart';
import 'package:sanatery_app/features/shifts/providers/shift_provider.dart';
import 'package:sanatery_app/features/shifts/repositories/shift_repository.dart';
import 'package:sanatery_app/features/staff/models/staff_model.dart';
import 'package:sanatery_app/features/staff/providers/staff_provider.dart';
import 'package:sanatery_app/features/staff/repositories/staff_repository.dart';
import 'package:sanatery_app/features/staff/views/staff_detail_screen.dart';
import 'package:sanatery_app/features/staff/views/staff_form_screen.dart';

class _FakeAuthRepository extends AuthRepository {}

class _TestAuthNotifier extends AuthNotifier {
  _TestAuthNotifier(UserModel user) : super(_FakeAuthRepository()) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      baseUrl: 'http://127.0.0.1:8000',
    );
  }

  @override
  Future<void> checkAuth() async {}
}

class _FakeDepartmentRepository extends DepartmentRepository {
  @override
  Future<ApiResponse<List<DepartmentModel>>> getDepartments({
    bool? isActive,
  }) async {
    return ApiResponse.success([
      DepartmentModel(
        id: 1,
        name: 'Production',
        description: 'Main line',
        isActive: true,
      ),
    ]);
  }
}

class _FakeShiftRepository extends ShiftRepository {
  @override
  Future<ApiResponse<List<ShiftModel>>> getShifts({bool? isActive}) async {
    return ApiResponse.success([
      ShiftModel(
        id: 1,
        name: 'Morning',
        startTime: '08:00:00',
        endTime: '16:00:00',
        durationHours: 8.0,
        isActive: true,
      ),
    ]);
  }
}

class _FakeStaffRepository extends StaffRepository {
  StaffModel currentStaff;
  bool failNextUpdate = false;
  String failureMessage = 'Validation error';
  Map<String, dynamic>? lastUpdatePayload;

  _FakeStaffRepository(this.currentStaff);

  @override
  Future<ApiResponse<List<StaffModel>>> getStaffList({
    String? search,
    int? departmentId,
    int? shiftId,
    String? status,
    int? page,
    int pageSize = 100,
  }) async {
    return ApiResponse.success([currentStaff]);
  }

  @override
  Future<ApiResponse<StaffModel>> getStaffDetail(int id) async {
    return ApiResponse.success(currentStaff);
  }

  @override
  Future<ApiResponse<StaffModel>> updateStaff(
    int id,
    Map<String, dynamic> data,
  ) async {
    lastUpdatePayload = Map<String, dynamic>.from(data);
    if (failNextUpdate) {
      return ApiResponse.error(failureMessage);
    }

    final updatedSalary =
        double.tryParse(data['monthly_salary']?.toString() ?? '') ??
        currentStaff.monthlySalary;
    final daily = double.parse((updatedSalary / 30.0).toStringAsFixed(2));
    final hourly = double.parse((daily / 8.0).toStringAsFixed(2));
    final effDate = (data['effective_from'] as String?) ?? '2026-12-21';
    final reason = (data['salary_change_reason'] as String?) ?? '';

    currentStaff = StaffModel(
      id: currentStaff.id,
      employeeCode: currentStaff.employeeCode,
      fullName: (data['full_name'] as String?) ?? currentStaff.fullName,
      phone: (data['phone'] as String?) ?? currentStaff.phone,
      joiningDate: currentStaff.joiningDate,
      departmentId: currentStaff.departmentId,
      departmentName: currentStaff.departmentName,
      designation: (data['designation'] as String?) ?? currentStaff.designation,
      shiftId: currentStaff.shiftId,
      shiftName: currentStaff.shiftName,
      salaryType: currentStaff.salaryType,
      monthlySalary: updatedSalary,
      dailySalary: daily,
      shiftHours: 8.0,
      hourlySalary: hourly,
      activeSalaryEffectiveFrom: effDate,
      salaryHistory: [
        SalaryHistoryEntry(
          id: 2,
          monthlySalary: updatedSalary,
          effectiveFrom: effDate,
          changedByUsername: 'manager1',
          reason: reason,
        ),
        ...currentStaff.salaryHistory,
      ],
      recalculatedDraftPayrolls: const [
        {'id': 9, 'month': 12, 'year': 2026},
      ],
      status: currentStaff.status,
    );
    return ApiResponse.success(currentStaff);
  }
}

UserModel _user(UserRole role) {
  return UserModel(
    id: 1,
    username: role.name,
    email: '${role.name}@factory.local',
    firstName: role.displayName,
    lastName: 'User',
    role: role,
    phone: '9999999999',
  );
}

StaffModel _sampleStaff() {
  return StaffModel(
    id: 1,
    employeeCode: 'EMP001',
    fullName: 'Rahul Patel',
    phone: '9876500001',
    joiningDate: '2024-01-15',
    departmentId: 1,
    departmentName: 'Production',
    designation: 'Operator',
    shiftId: 1,
    shiftName: 'Morning',
    salaryType: 'MONTHLY',
    monthlySalary: 30000.0,
    dailySalary: 1000.0,
    shiftHours: 8.0,
    hourlySalary: 125.0,
    activeSalaryEffectiveFrom: '2024-01-15',
    salaryHistory: [
      SalaryHistoryEntry(
        id: 1,
        monthlySalary: 30000.0,
        effectiveFrom: '2024-01-15',
        reason: 'Initial salary',
      ),
    ],
    status: 'ACTIVE',
  );
}

Widget _wrapWithProviders({
  required Widget child,
  required UserModel user,
  required _FakeStaffRepository staffRepo,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith((_) => _TestAuthNotifier(user)),
      staffRepositoryProvider.overrideWithValue(staffRepo),
      departmentRepositoryProvider.overrideWithValue(
        _FakeDepartmentRepository(),
      ),
      shiftRepositoryProvider.overrideWithValue(_FakeShiftRepository()),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Editable Monthly Salary & Overtime Rate Removal UI Tests', () {
    testWidgets(
      'StaffDetailScreen omits Overtime Rate / hr, shows read-only daily/hourly rates, and saves updated salary via edit icon',
      (tester) async {
        final staff = _sampleStaff();
        final repo = _FakeStaffRepository(staff);

        await tester.pumpWidget(
          _wrapWithProviders(
            child: const StaffDetailScreen(staffId: 1),
            user: _user(UserRole.manager),
            staffRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        // Profile renders read-only rates without Overtime Rate / hr
        expect(find.text('Monthly Salary'), findsOneWidget);
        expect(find.text('Daily Rate (30-day)'), findsOneWidget);
        expect(find.text('Hourly Rate'), findsOneWidget);
        expect(find.textContaining('Overtime Rate'), findsNothing);
        expect(find.byType(TextFormField), findsNothing);

        // Open edit form via top-right pencil icon
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();

        // Verify overtime rate controls are completely gone from edit screen too
        expect(find.textContaining('Overtime Rate'), findsNothing);
        expect(find.textContaining('1.5'), findsNothing);

        // Enter updated salary
        final salaryField = find.widgetWithText(TextFormField, '30000.00');
        expect(salaryField, findsOneWidget);
        await tester.enterText(salaryField, '45000.00');
        await tester.pump();

        // Live 30-day rate preview updates cleanly
        expect(find.textContaining('Daily Rate (30-day):'), findsOneWidget);
        expect(find.textContaining('1,500'), findsOneWidget);

        // Save
        await tester.ensureVisible(find.text('Update Employee'));
        await tester.tap(find.text('Update Employee'));
        await tester.pumpAndSettle();

        // Returned to profile and refreshed from updated StaffModel
        expect(repo.lastUpdatePayload?['monthly_salary'], '45000.00');
        expect(repo.lastUpdatePayload?['effective_from'], isNotNull);
        expect(find.textContaining('45,000'), findsWidgets);
        expect(find.textContaining('1,500'), findsWidgets);
        expect(find.textContaining('187.5'), findsOneWidget);
      },
    );

    testWidgets(
      'StaffFormScreen rejects negative monthly salary and renders API failure banner cleanly',
      (tester) async {
        final staff = _sampleStaff();
        final repo = _FakeStaffRepository(staff)
          ..failNextUpdate = true
          ..failureMessage =
              'Cannot apply salary change on or before finalized payroll period (07/2026).';

        await tester.pumpWidget(
          _wrapWithProviders(
            child: StaffFormScreen(staff: staff),
            user: _user(UserRole.admin),
            staffRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        // Validation blocks negative salary before network submit
        final salaryField = find.widgetWithText(TextFormField, '30000.00');
        await tester.enterText(salaryField, '-500');
        await tester.ensureVisible(find.text('Update Employee'));
        await tester.tap(find.text('Update Employee'));
        await tester.pumpAndSettle();

        expect(find.text('Monthly Salary cannot be negative'), findsOneWidget);
        expect(repo.lastUpdatePayload, isNull);

        // Valid input triggers API error state and keeps form open with visible error message
        final updatedField = find.widgetWithText(TextFormField, '-500');
        await tester.enterText(updatedField, '36000.00');
        await tester.ensureVisible(find.text('Update Employee'));
        await tester.tap(find.text('Update Employee'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Cannot apply salary change on or before finalized',
          ),
          findsWidgets,
        );
      },
    );

    testWidgets(
      'Supervisor cannot see compensation card or editable salary field in detail/form',
      (tester) async {
        final staff = _sampleStaff();
        final repo = _FakeStaffRepository(staff);

        await tester.pumpWidget(
          _wrapWithProviders(
            child: const StaffDetailScreen(staffId: 1),
            user: _user(UserRole.supervisor),
            staffRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Monthly Salary'), findsNothing);
        expect(find.byIcon(Icons.edit_outlined), findsNothing);

        await tester.pumpWidget(
          _wrapWithProviders(
            child: StaffFormScreen(staff: staff),
            user: _user(UserRole.supervisor),
            staffRepo: repo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Monthly Base Salary (₹)'), findsNothing);
      },
    );
  });
}
