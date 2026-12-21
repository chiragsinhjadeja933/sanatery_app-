import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_button.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class EmailOtpScreen extends ConsumerStatefulWidget {
  const EmailOtpScreen({super.key});

  @override
  ConsumerState<EmailOtpScreen> createState() => _EmailOtpScreenState();
}

class _EmailOtpScreenState extends ConsumerState<EmailOtpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();
  Timer? _cooldownTimer;
  int _cooldownRemaining = 0;

  @override
  void initState() {
    super.initState();
    final initialCooldown = ref.read(authProvider).resendCooldownSeconds;
    if (initialCooldown > 0) {
      _startCooldown(initialCooldown);
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownRemaining = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownRemaining <= 1) {
        timer.cancel();
        setState(() => _cooldownRemaining = 0);
      } else {
        setState(() => _cooldownRemaining -= 1);
      }
    });
  }

  Future<void> _handleVerify() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await ref.read(authProvider.notifier).verifyEmailOtp(_otpController.text.trim());
  }

  Future<void> _handleResend() async {
    if (_cooldownRemaining > 0) return;
    final ok = await ref.read(authProvider.notifier).resendEmailOtp();
    if (!mounted) return;
    final nextCooldown = ref.read(authProvider).resendCooldownSeconds;
    if (ok || nextCooldown > 0) {
      _startCooldown(nextCooldown > 0 ? nextCooldown : 60);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isLoading = authState.isBusy;
    final emailDisplay = authState.pendingEmail ?? authState.user?.email ?? 'your email';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: isLoading ? null : () => ref.read(authProvider.notifier).logout(),
            icon: const Icon(Icons.logout_rounded, size: 18, color: AppColors.textSecondary),
            label: const Text('Sign Out', style: TextStyle(color: AppColors.textSecondary)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AuthBrandHeader(
                      title: 'Verify your email',
                      subtitle: 'Enter the 6-digit code sent to $emailDisplay. The code expires in 5 minutes.',
                      icon: Icons.mark_email_unread_outlined,
                    ),
                    const SizedBox(height: 20),
                    const AuthVerificationStepBar(currentStep: 2),
                    const SizedBox(height: 20),
                    if (!authState.emailServiceConfigured)
                      const AuthMessageBanner(
                        message:
                            'Backend email delivery (SMTP) is not yet configured. Ask your administrator to set EMAIL_HOST, EMAIL_HOST_USER, EMAIL_HOST_PASSWORD, and DEFAULT_FROM_EMAIL, then tap Resend Code.',
                        isWarning: true,
                      ),
                    if (authState.errorMessage != null)
                      AuthMessageBanner(message: authState.errorMessage!, isError: true),
                    if (authState.infoMessage != null)
                      AuthMessageBanner(message: authState.infoMessage!, isError: false),
                    AuthCardContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            '6-Digit Verification Code',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          AuthOtpInputField(
                            controller: _otpController,
                            enabled: !isLoading,
                            validator: Validators.otpField,
                          ),
                          const SizedBox(height: 20),
                          CustomButton(
                            text: 'Verify Email',
                            isLoading: isLoading,
                            onPressed: isLoading ? null : _handleVerify,
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                "Didn't receive the code?",
                                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                              ),
                              TextButton(
                                onPressed: (isLoading || _cooldownRemaining > 0) ? null : _handleResend,
                                child: Text(
                                  _cooldownRemaining > 0
                                      ? 'Resend in ${_cooldownRemaining}s'
                                      : 'Resend Code',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: _cooldownRemaining > 0
                                        ? AppColors.textTertiary
                                        : AppColors.accentDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Check your spam or junk folder if the email does not appear within a minute.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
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
