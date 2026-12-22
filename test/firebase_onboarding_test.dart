import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanatery_app/app.dart';
import 'package:sanatery_app/core/network/api_response.dart';
import 'package:sanatery_app/core/utils/validators.dart';
import 'package:sanatery_app/features/auth/models/auth_models.dart';
import 'package:sanatery_app/features/auth/models/user_model.dart';
import 'package:sanatery_app/features/auth/providers/auth_provider.dart';
import 'package:sanatery_app/features/auth/providers/onboarding_provider.dart';
import 'package:sanatery_app/features/auth/repositories/auth_repository.dart';
import 'package:sanatery_app/features/auth/repositories/onboarding_repository.dart';
import 'package:sanatery_app/features/auth/views/account_disabled_screen.dart';
import 'package:sanatery_app/features/auth/views/force_password_change_screen.dart';
import 'package:sanatery_app/features/auth/views/manager_add_user_screen.dart';
import 'package:sanatery_app/features/auth/views/notifications_screen.dart';
import 'package:sanatery_app/features/auth/views/pending_approval_screen.dart';
import 'package:sanatery_app/features/auth/views/registration_approvals_screen.dart';
import 'package:sanatery_app/features/departments/models/department_model.dart';
import 'package:sanatery_app/features/departments/providers/department_provider.dart';
import 'package:sanatery_app/features/departments/repositories/department_repository.dart';
import 'package:sanatery_app/features/shifts/models/shift_model.dart';
import 'package:sanatery_app/features/shifts/providers/shift_provider.dart';
import 'package:sanatery_app/features/shifts/repositories/shift_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoOpAuthRepository extends AuthRepository {}

class _TestAuthNotifier extends AuthNotifier {
  bool passwordChangeCalled = false;

  _TestAuthNotifier(AuthState initialState) : super(_NoOpAuthRepository()) {
    state = initialState;
  }

  @override
  Future<void> checkAuth() async {}

  @override
  Future<bool> completeMandatoryPasswordChange({
    required String newPassword,
    String? currentPassword,
  }) async {
    passwordChangeCalled = true;
    state = state.copyWith(
      status: AuthStatus.authenticated,
      isBusy: false,
      user: UserModel(
        id: 10,
        username: 'ramesh',
        email: 'ramesh@sanatery.test',
        firstName: 'Ramesh',
        lastName: 'Chauhan',
        fullName: 'Ramesh Chauhan',
        role: UserRole.user,
        phone: '+919876543266',
        staffId: 25,
        mustChangePassword: false,
      ),
    );
    return true;
  }
}

class _FakeDeptRepo extends DepartmentRepository {
  @override
  Future<ApiResponse<List<DepartmentModel>>> getDepartments({
    bool? isActive,
  }) async {
    return ApiResponse.success([
      DepartmentModel(id: 1, name: 'Ceramics', description: '', isActive: true),
    ]);
  }
}

class _FakeShiftRepo extends ShiftRepository {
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

class _FakeOnboardingRepo extends OnboardingRepository {
  final List<String> seenOperationIds = [];
  bool failOnceWithRetryable = false;
  bool shouldFailNonRetryable = false;
  String? lastApprovedCode;
  int callCount = 0;

  @override
  Future<ApiResponse<List<AppNotificationModel>>> getNotifications({
    bool unreadOnly = false,
  }) async {
    return ApiResponse.success([
      const AppNotificationModel(
        id: 1,
        notificationType: 'REGISTRATION_PENDING',
        title: 'New Registration Request',
        message: 'Kiran Patel requested account approval.',
        isRead: false,
        relatedRequestId: 7,
      ),
    ]);
  }

  @override
  Future<ApiResponse<AppNotificationModel>> markNotificationRead(int id) async {
    return ApiResponse.success(
      const AppNotificationModel(
        id: 1,
        notificationType: 'REGISTRATION_PENDING',
        title: 'New Registration Request',
        message: 'Kiran Patel requested account approval.',
        isRead: true,
        relatedRequestId: 7,
      ),
    );
  }

  @override
  Future<ApiResponse<List<RegistrationRequestModel>>> getRegistrations({
    String? statusFilter,
  }) async {
    return ApiResponse.success([
      const RegistrationRequestModel(
        id: 7,
        userId: 99,
        firebaseUid: 'uid-app-7',
        fullName: 'Kiran Patel',
        email: 'kiran@sanatery.test',
        phone: '+919876543219',
        status: 'PENDING',
      ),
    ]);
  }

  @override
  Future<ApiResponse<RegistrationRequestModel>> approveRegistration({
    required int registrationId,
    required String employeeCode,
    required int departmentId,
    int? shiftId,
    required String designation,
    required String monthlySalary,
    String? joiningDate,
    String? phone,
    String managerNotes = '',
  }) async {
    lastApprovedCode = employeeCode;
    return ApiResponse.success(
      RegistrationRequestModel(
        id: registrationId,
        userId: 99,
        firebaseUid: 'uid-app-7',
        fullName: 'Kiran Patel',
        email: 'kiran@sanatery.test',
        phone: '+919876543219',
        status: 'APPROVED',
        approvedEmployeeCode: employeeCode,
        staffId: 88,
      ),
      message: 'Approved',
    );
  }

  @override
  Future<ApiResponse<ManagerProvisionUserResult>> createManagedUser({
    required String fullName,
    required String phoneE164,
    required String employeeCode,
    required String email,
    required int departmentId,
    int? shiftId,
    required String designation,
    required String joiningDate,
    required String monthlySalary,
    required String temporaryPassword,
    required String operationId,
  }) async {
    callCount++;
    seenOperationIds.add(operationId);
    if (failOnceWithRetryable && callCount == 1) {
      return ApiResponse.error(
        'Server temporarily unavailable',
        statusCode: 503,
        isRetryable: true,
      );
    }
    if (shouldFailNonRetryable) {
      return ApiResponse.error(
        'A user with this email address already exists.',
        statusCode: 400,
        isRetryable: false,
      );
    }
    return ApiResponse.success(
      ManagerProvisionUserResult(
        user: UserModel(
          id: 50,
          firebaseUid: 'uid-prov-50',
          username: 'ramesh',
          email: email,
          firstName: 'Ramesh',
          lastName: 'Chauhan',
          fullName: fullName,
          role: UserRole.user,
          phone: phoneE164,
          staffId: 50,
          mustChangePassword: true,
        ),
        staffId: 50,
        employeeCode: employeeCode,
      ),
      message: 'Created',
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('/me-driven Auth Status Routing', () {
    testWidgets('routes PENDING_APPROVAL to PendingApprovalScreen', (
      tester,
    ) async {
      final notifier = _TestAuthNotifier(
        AuthState(
          status: AuthStatus.pendingApproval,
          baseUrl: 'http://127.0.0.1:8000/api/',
          pendingEmail: 'applicant@sanatery.test',
          user: UserModel(
            id: 2,
            username: 'app',
            email: 'applicant@sanatery.test',
            firstName: 'Kiran',
            lastName: 'Patel',
            role: UserRole.user,
            phone: '+919876543219',
            accountStatus: AccountStatus.pendingApproval,
            isActive: false,
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((_) => notifier)],
          child: const SanitaryApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PendingApprovalScreen), findsOneWidget);
      expect(find.text('Awaiting Manager Approval'), findsOneWidget);
      expect(find.text('applicant@sanatery.test'), findsOneWidget);
    });

    testWidgets('routes REJECTED to safe support view without manager notes', (
      tester,
    ) async {
      final notifier = _TestAuthNotifier(
        AuthState(
          status: AuthStatus.rejected,
          baseUrl: 'http://127.0.0.1:8000/api/',
          pendingEmail: 'rej@sanatery.test',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((_) => notifier)],
          child: const SanitaryApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AccountDisabledScreen), findsOneWidget);
      expect(find.text('Registration Not Approved'), findsOneWidget);
    });

    testWidgets('routes mustChangePassword to ForcePasswordChangeScreen', (
      tester,
    ) async {
      final notifier = _TestAuthNotifier(
        AuthState(
          status: AuthStatus.mustChangePassword,
          baseUrl: 'http://127.0.0.1:8000/api/',
          user: UserModel(
            id: 10,
            username: 'ramesh',
            email: 'ramesh@sanatery.test',
            firstName: 'Ramesh',
            lastName: 'Chauhan',
            role: UserRole.user,
            phone: '+919876543266',
            mustChangePassword: true,
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((_) => notifier)],
          child: const MaterialApp(home: ForcePasswordChangeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Password Change Required'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(1), 'Strong@2026!');
      await tester.enterText(find.byType(TextFormField).at(2), 'Strong@2026!');
      await tester.ensureVisible(find.text('Save New Password & Continue'));
      await tester.tap(find.text('Save New Password & Continue'));
      await tester.pumpAndSettle();

      expect(notifier.passwordChangeCalled, isTrue);
    });
  });

  group('Manager Notifications, Approvals & Add User Screen', () {
    testWidgets('NotificationsScreen lists unread registration alert', (
      tester,
    ) async {
      final repo = _FakeOnboardingRepo();
      final authNotifier = _TestAuthNotifier(
        AuthState(
          status: AuthStatus.authenticated,
          baseUrl: 'http://127.0.0.1:8000/api/',
          user: UserModel(
            id: 1,
            username: 'mgr',
            email: 'mgr@sanatery.test',
            firstName: 'Plant',
            lastName: 'Manager',
            role: UserRole.manager,
            phone: '+919800000002',
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((_) => authNotifier),
            onboardingRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NotificationsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('New Registration Request'), findsOneWidget);
      expect(
        find.text('Kiran Patel requested account approval.'),
        findsOneWidget,
      );
    });

    testWidgets('RegistrationApprovalsScreen opens approve dialog cleanly', (
      tester,
    ) async {
      final repo = _FakeOnboardingRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onboardingRepositoryProvider.overrideWithValue(repo),
            departmentProvider.overrideWith(
              (_) => DepartmentNotifier(_FakeDeptRepo()),
            ),
            shiftProvider.overrideWith((_) => ShiftNotifier(_FakeShiftRepo())),
          ],
          child: const MaterialApp(home: RegistrationApprovalsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kiran Patel'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();

      expect(find.text('Approve Registration'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'e.g. EMP105'),
        'EMP555',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'e.g. Casting Operator'),
        'Kiln Operator',
      );
      await tester.tap(find.text('Approve & Link Staff'));
      await tester.pumpAndSettle();

      expect(repo.lastApprovedCode, 'EMP555');
    });

    testWidgets(
      'ManagerAddUserScreen keeps same operation_id across retryable error and hides password on success',
      (tester) async {
        final repo = _FakeOnboardingRepo()..failOnceWithRetryable = true;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              onboardingRepositoryProvider.overrideWithValue(repo),
              departmentProvider.overrideWith(
                (_) => DepartmentNotifier(_FakeDeptRepo()),
              ),
              shiftProvider.overrideWith(
                (_) => ShiftNotifier(_FakeShiftRepo()),
              ),
            ],
            child: const MaterialApp(home: ManagerAddUserScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'e.g. Ramesh Chauhan'),
          'Ramesh Chauhan',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, '+919876543210 or 9876543210'),
          '9876543266',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'employee@company.com'),
          'ramesh@sanatery.test',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'e.g. EMP601'),
          'EMP601',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'e.g. Glaze Operator'),
          'Glaze Operator',
        );
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Min 8 chars, upper, lower, digit, symbol',
          ),
          'TempPass@2026!',
        );
        // Confirm password is the last TextFormField
        await tester.enterText(
          find.byType(TextFormField).last,
          'TempPass@2026!',
        );

        await tester.ensureVisible(find.text('Create User & Staff'));
        await tester.tap(find.text('Create User & Staff'));
        await tester.pumpAndSettle();

        expect(find.text('Server temporarily unavailable'), findsOneWidget);
        expect(find.text('Retry Create User & Staff'), findsOneWidget);

        await tester.ensureVisible(find.text('Retry Create User & Staff'));
        await tester.tap(find.text('Retry Create User & Staff'));
        await tester.pumpAndSettle();

        expect(repo.seenOperationIds.length, 2);
        expect(repo.seenOperationIds[0], equals(repo.seenOperationIds[1]));
        expect(find.text('Employee Account Created'), findsOneWidget);
        expect(find.textContaining('TempPass@2026!'), findsNothing);
      },
    );

    test('Password strength and E.164 normalization helpers behave safely', () {
      expect(Validators.passwordField('weak'), isNotNull);
      expect(Validators.passwordField('TempPass@2026!'), isNull);
      expect(Validators.normalizePhoneToE164('9876543210'), '+919876543210');
    });
  });
}
