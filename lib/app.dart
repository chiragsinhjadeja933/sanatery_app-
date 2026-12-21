import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/constants/app_colors.dart';
import 'core/constants/app_theme.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/views/account_disabled_screen.dart';
import 'features/auth/views/email_otp_screen.dart';
import 'features/auth/views/force_password_change_screen.dart';
import 'features/auth/views/login_screen.dart';
import 'features/auth/views/pending_approval_screen.dart';
import 'features/auth/views/pending_profile_screen.dart';
import 'features/auth/views/phone_otp_screen.dart';
import 'features/dashboard/views/main_navigation_shell.dart';

class SanitaryApp extends ConsumerWidget {
  const SanitaryApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        return const MainNavigationShell();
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
