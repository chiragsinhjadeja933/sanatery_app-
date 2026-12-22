import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanatery_app/core/network/api_response.dart';
import 'package:sanatery_app/features/auth/models/user_model.dart';
import 'package:sanatery_app/features/auth/providers/auth_provider.dart';
import 'package:sanatery_app/features/auth/repositories/auth_repository.dart';
import 'package:sanatery_app/features/departments/models/department_model.dart';
import 'package:sanatery_app/features/departments/providers/department_provider.dart';
import 'package:sanatery_app/features/departments/repositories/department_repository.dart';
import 'package:sanatery_app/features/departments/views/departments_screen.dart';
import 'package:sanatery_app/features/shifts/models/shift_model.dart';
import 'package:sanatery_app/features/shifts/providers/shift_provider.dart';
import 'package:sanatery_app/features/shifts/repositories/shift_repository.dart';
import 'package:sanatery_app/features/shifts/views/shifts_screen.dart';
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
  List<DepartmentModel> items = [];
  bool failNextCreate = false;
  String? deleteError;

  @override
  Future<ApiResponse<List<DepartmentModel>>> getDepartments({bool? isActive}) async {
    return ApiResponse.success(List<DepartmentModel>.from(items));
  }

  @override
  Future<ApiResponse<DepartmentModel>> createDepartment({
    required String name,
    required String description,
    bool isActive = true,
  }) async {
    if (failNextCreate) {
      failNextCreate = false;
      return ApiResponse.error(
        'Input validation failed.',
        errors: {'name': ['department with this name already exists.']},
      );
    }
    final created = DepartmentModel(
      id: items.length + 1,
      name: name,
      description: description,
      isActive: isActive,
    );
    items.add(created);
    return ApiResponse.success(created);
  }

  @override
  Future<ApiResponse<void>> deleteDepartment(int id) async {
    if (deleteError != null) {
      final msg = deleteError!;
      deleteError = null;
      return ApiResponse.error(msg);
    }
    items.removeWhere((e) => e.id == id);
    return ApiResponse.success(null);
  }
}

class _FakeShiftRepository extends ShiftRepository {
  List<ShiftModel> items = [];
  bool failNextCreate = false;
  String? lastStartTime;
  String? lastEndTime;

  @override
  Future<ApiResponse<List<ShiftModel>>> getShifts({bool? isActive}) async {
    return ApiResponse.success(List<ShiftModel>.from(items));
  }

  @override
  Future<ApiResponse<ShiftModel>> createShift({
    required String name,
    required String startTime,
    required String endTime,
    bool isActive = true,
  }) async {
    lastStartTime = startTime;
    lastEndTime = endTime;
    if (failNextCreate) {
      failNextCreate = false;
      return ApiResponse.error(
        'Input validation failed.',
        errors: {'name': ['shift with this name already exists.']},
      );
    }
    final created = ShiftModel(
      id: items.length + 1,
      name: name,
      startTime: startTime,
      endTime: endTime,
      durationHours: 8.0,
      isActive: isActive,
    );
    items.add(created);
    return ApiResponse.success(created);
  }

  @override
  Future<ApiResponse<void>> deleteShift(int id) async {
    items.removeWhere((e) => e.id == id);
    return ApiResponse.success(null);
  }
}

UserModel _adminUser() => UserModel(
      id: 1,
      username: 'admin',
      email: 'admin@sanatery.test',
      firstName: 'Admin',
      lastName: 'User',
      role: UserRole.admin,
      phone: '+919876543210',
    );

UserModel _managerUser() => UserModel(
      id: 2,
      username: 'manager',
      email: 'manager@sanatery.test',
      firstName: 'Manager',
      lastName: 'User',
      role: UserRole.manager,
      phone: '+919876543211',
    );

UserModel _userRoleAccount() => UserModel(
      id: 3,
      username: 'worker',
      email: 'worker@sanatery.test',
      firstName: 'Regular',
      lastName: 'User',
      role: UserRole.user,
      phone: '+919876543212',
    );

void main() {
  testWidgets('DepartmentsScreen shows API validation error inline and creates department', (tester) async {
    final deptRepo = _FakeDepartmentRepository()..failNextCreate = true;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => _TestAuthNotifier(_adminUser())),
          departmentRepositoryProvider.overrideWithValue(deptRepo),
        ],
        child: const MaterialApp(home: DepartmentsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No Departments Found'), findsOneWidget);

    await tester.tap(find.text('Add Department').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Casting');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    // Error must appear inline instead of silently failing
    expect(find.textContaining('Name: department with this name already exists.'), findsOneWidget);

    // Retry succeeds and shows created department
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Casting'), findsOneWidget);
  });

  testWidgets('DepartmentsScreen shows Add button for Manager and read-only hint for User', (tester) async {
    final deptRepo = _FakeDepartmentRepository();

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith((_) => _TestAuthNotifier(_managerUser())),
          departmentRepositoryProvider.overrideWithValue(deptRepo),
        ],
        child: const MaterialApp(home: DepartmentsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add Department'), findsWidgets);

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith((_) => _TestAuthNotifier(_userRoleAccount())),
          departmentRepositoryProvider.overrideWithValue(deptRepo),
        ],
        child: const MaterialApp(home: DepartmentsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No Departments Found'), findsOneWidget);
    expect(find.textContaining('ask a Manager or Administrator'), findsOneWidget);
    expect(find.text('Add Department'), findsNothing);
  });

  testWidgets('ShiftsScreen validates 24h time, previews overnight duration, and normalizes API time', (tester) async {
    final shiftRepo = _FakeShiftRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => _TestAuthNotifier(_adminUser())),
          shiftRepositoryProvider.overrideWithValue(shiftRepo),
        ],
        child: const MaterialApp(home: ShiftsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No Shifts Configured'), findsOneWidget);

    await tester.tap(find.text('Add Shift').first);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Night Shift');
    await tester.enterText(fields.at(1), 'bad-time');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Use 24h HH:MM (e.g. 08:00)'), findsOneWidget);

    await tester.enterText(fields.at(1), '22:00');
    await tester.enterText(fields.at(2), '06:00');
    await tester.pumpAndSettle();

    expect(find.text('Duration: 8.0 hrs (overnight)'), findsOneWidget);

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(shiftRepo.lastStartTime, '22:00:00');
    expect(shiftRepo.lastEndTime, '06:00:00');
    expect(find.text('Night Shift'), findsOneWidget);
  });

  testWidgets('StaffFormScreen guides Admin when departments and shifts are empty', (tester) async {
    final deptRepo = _FakeDepartmentRepository();
    final shiftRepo = _FakeShiftRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => _TestAuthNotifier(_adminUser())),
          departmentRepositoryProvider.overrideWithValue(deptRepo),
          shiftRepositoryProvider.overrideWithValue(shiftRepo),
        ],
        child: const MaterialApp(home: StaffFormScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No departments configured yet'), findsOneWidget);
    expect(find.textContaining('No work shifts configured yet'), findsOneWidget);
    expect(find.text('Add Department'), findsOneWidget);
    expect(find.text('Add Shift'), findsOneWidget);
  });

  testWidgets('StaffFormScreen shows Email, Password, Add Department, and Add Shift for Manager even when lists are populated', (tester) async {
    final deptRepo = _FakeDepartmentRepository()
      ..items = [
        DepartmentModel(
          id: 1,
          name: 'Packaging',
          description: 'Pack floor',
          isActive: true,
        ),
      ];
    final shiftRepo = _FakeShiftRepository()
      ..items = [
        ShiftModel(
          id: 1,
          name: 'Morning',
          startTime: '08:00:00',
          endTime: '16:00:00',
          durationHours: 8.0,
          isActive: true,
        ),
      ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => _TestAuthNotifier(_managerUser())),
          departmentRepositoryProvider.overrideWithValue(deptRepo),
          shiftRepositoryProvider.overrideWithValue(shiftRepo),
        ],
        child: const MaterialApp(home: StaffFormScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add Department'), findsOneWidget);
    expect(find.text('Add Shift'), findsOneWidget);
    expect(find.text('Login Account (Email & Password)'), findsNothing);
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('8+ chars'), findsOneWidget);
    expect(find.text('Uppercase'), findsOneWidget);
    expect(find.text('Lowercase'), findsOneWidget);
    expect(find.text('Number'), findsOneWidget);
    expect(find.text('Symbol'), findsOneWidget);
    expect(find.text('Confirm Password'), findsOneWidget);
  });
}
