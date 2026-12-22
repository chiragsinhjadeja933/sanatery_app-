import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/constants/app_colors.dart';
import 'core/constants/app_theme.dart';
import 'features/advances/providers/advance_provider.dart';
import 'features/attendance/providers/attendance_provider.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/providers/onboarding_provider.dart';
import 'features/auth/providers/user_provider.dart';
import 'features/auth/views/account_disabled_screen.dart';
import 'features/auth/views/email_otp_screen.dart';
import 'features/auth/views/force_password_change_screen.dart';
import 'features/auth/views/login_screen.dart';
import 'features/auth/views/pending_approval_screen.dart';
import 'features/auth/views/pending_profile_screen.dart';
import 'features/auth/views/phone_otp_screen.dart';
import 'features/dashboard/providers/dashboard_provider.dart';
import 'features/dashboard/views/main_navigation_shell.dart';
import 'features/departments/providers/department_provider.dart';
import 'features/payroll/providers/payroll_provider.dart';
import 'features/shifts/providers/shift_provider.dart';
import 'features/staff/providers/staff_provider.dart';

class SanitaryApp extends ConsumerWidget {
  const SanitaryApp({super.key});

  void _invalidateSessionProviders(WidgetRef ref) {
    ref.invalidate(departmentProvider);
    ref.invalidate(shiftProvider);
    ref.invalidate(staffProvider);
    ref.invalidate(attendanceProvider);
    ref.invalidate(advanceProvider);
    ref.invalidate(payrollProvider);
    ref.invalidate(dashboardProvider);
    ref.invalidate(userProvider);
    ref.invalidate(notificationsProvider);
    ref.invalidate(registrationApprovalsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AuthState>(authProvider, (prev, next) {
      final userChanged = prev?.user?.id != next.user?.id ||
          prev?.user?.role != next.user?.role;
      final loggedOut =
          prev?.status == AuthStatus.authenticated &&
          next.status != AuthStatus.authenticated;
      if (userChanged || loggedOut) {
        _invalidateSessionProviders(ref);
      }
    });

    final authState = ref.watch(authProvider);

    return MaterialApp(
      title: 'Sanatery App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: _buildHome(authState),
    );
  }

  Widget _buildHome(AuthState authState) {
    switch (authState.status) {
      case AuthStatus.initial:
        return const Scaffold(
          backgroundColor: AppColors.background,
          body: Center(
            child: CircularProgressIndicator(),
          ),
        );
      case AuthStatus.authenticated:
        return MainNavigationShell(
          key: ValueKey('shell_${authState.user?.id}_${authState.user?.role.apiValue}'),
        );
      case AuthStatus.pendingProfile:
        return const PendingProfileScreen();
      case AuthStatus.pendingEmailVerification:
        return const EmailOtpScreen();
      case AuthStatus.pendingPhoneVerification:
        return const PhoneOtpScreen();
      case AuthStatus.pendingApproval:
        return const PendingApprovalScreen();
      case AuthStatus.mustChangePassword:
        return const ForcePasswordChangeScreen();
      case AuthStatus.rejected:
      case AuthStatus.disabled:
        return const AccountDisabledScreen();
      case AuthStatus.loading:
      case AuthStatus.unauthenticated:
        return const LoginScreen();
    }
  }
}
