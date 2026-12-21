import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/custom_button.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class AccountDisabledScreen extends ConsumerWidget {
  final bool isRejected;

  const AccountDisabledScreen({super.key, this.isRejected = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final rejected = isRejected || authState.status == AuthStatus.rejected;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AuthCardContainer(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.dangerLight,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          rejected
                              ? Icons.cancel_outlined
                              : Icons.block_rounded,
                          size: 36,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      rejected
                          ? 'Registration Not Approved'
                          : 'Account Disabled',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      rejected
                          ? 'Your registration request was declined. Please contact your manager or plant administrator if you need assistance.'
                          : (authState.errorMessage ??
                                'Your access to Sanatery App has been deactivated. Contact your plant administrator if you believe this is an error.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    if (authState.pendingEmail != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        authState.pendingEmail!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    CustomButton(
                      text: 'Sign Out',
                      backgroundColor: AppColors.primary,
                      onPressed: () => ref.read(authProvider.notifier).logout(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
