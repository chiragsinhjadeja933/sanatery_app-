import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_button.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  String _selectedCountryCode = '+91';
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _fullNameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String _buildE164Phone() {
    final raw = _phoneController.text.trim();
    if (raw.startsWith('+')) {
      return Validators.normalizePhoneToE164(
        raw,
        defaultCountryCode: _selectedCountryCode,
      );
    }
    return Validators.normalizePhoneToE164(
      '$_selectedCountryCode$raw',
      defaultCountryCode: _selectedCountryCode,
    );
  }

  Future<void> _handleRegister() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final phoneE164 = _buildE164Phone();
    final email = Validators.normalizeEmail(_emailController.text);
    final fullName = _fullNameController.text.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );

    await ref
        .read(authProvider.notifier)
        .startRegistration(
          fullName: fullName,
          phoneE164: phoneE164,
          email: email,
          password: _passwordController.text,
        );

    if (!mounted) return;
    final updatedStatus = ref.read(authProvider).status;
    // Close pushed route once root app router transitions into verification screen
    if (updatedStatus != AuthStatus.unauthenticated &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isLoading = authState.isBusy;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: AppColors.textPrimary,
          ),
          onPressed: isLoading
              ? null
              : () {
                  ref.read(authProvider.notifier).clearMessages();
                  Navigator.of(context).pop();
                },
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AuthBrandHeader(
                      title: 'Create your account',
                      subtitle:
                          'Submit your details with Firebase authentication. A manager will review and activate your access.',
                    ),
                    const SizedBox(height: 20),
                    const AuthVerificationStepBar(currentStep: 1),
                    const SizedBox(height: 18),
                    AuthSegmentedTabs(
                      isSignInActive: false,
                      onSignInTap: () {
                        if (isLoading) return;
                        ref.read(authProvider.notifier).clearMessages();
                        Navigator.of(context).pop();
                      },
                      onSignUpTap: () {},
                    ),
                    const SizedBox(height: 18),
                    if (authState.errorMessage != null)
                      AuthMessageBanner(
                        message: authState.errorMessage!,
                        isError: true,
                      ),
                    AuthCardContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CustomTextField(
                            label: 'Full Name',
                            controller: _fullNameController,
                            hint: 'Enter your full name',
                            prefixIcon: const Icon(
                              Icons.person_outline,
                              color: AppColors.textSecondary,
                              size: 20,
                            ),
                            validator: Validators.fullNameField,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Mobile Number',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 108,
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedCountryCode,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 14,
                                    ),
                                  ),
                                  items: supportedCountryCodes
                                      .map(
                                        (cc) => DropdownMenuItem<String>(
                                          value: cc.code,
                                          child: Text(
                                            cc.label,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: isLoading
                                      ? null
                                      : (val) {
                                          if (val != null) {
                                            setState(
                                              () => _selectedCountryCode = val,
                                            );
                                          }
                                        },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: _phoneController,
                                  keyboardType: TextInputType.phone,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[\d+\s\-]'),
                                    ),
                                    LengthLimitingTextInputFormatter(16),
                                  ],
                                  decoration: const InputDecoration(
                                    hintText: '9876543210',
                                    prefixIcon: Icon(
                                      Icons.phone_outlined,
                                      color: AppColors.textSecondary,
                                      size: 20,
                                    ),
                                  ),
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) {
                                      return 'Phone number is required';
                                    }
                                    final combined = val.trim().startsWith('+')
                                        ? val.trim()
                                        : '$_selectedCountryCode${val.trim()}';
                                    return Validators.phoneE164Field(
                                      combined,
                                      defaultCountryCode: _selectedCountryCode,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          CustomTextField(
                            label: 'Email Address',
                            controller: _emailController,
                            hint: 'name@company.com',
                            keyboardType: TextInputType.emailAddress,
                            prefixIcon: const Icon(
                              Icons.email_outlined,
                              color: AppColors.textSecondary,
                              size: 20,
                            ),
                            validator: Validators.emailField,
                          ),
                          const SizedBox(height: 16),
                          CustomTextField(
                            label: 'Password',
                            controller: _passwordController,
                            hint: 'Create a strong password',
                            obscureText: _obscurePassword,
                            onChanged: (_) => setState(() {}),
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              color: AppColors.textSecondary,
                              size: 20,
                            ),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: AppColors.textSecondary,
                                size: 20,
                              ),
                              onPressed: () {
                                setState(
                                  () => _obscurePassword = !_obscurePassword,
                                );
                              },
                            ),
                            validator: Validators.passwordField,
                          ),
                          const SizedBox(height: 10),
                          PasswordRequirementsList(
                            password: _passwordController.text,
                          ),
                          const SizedBox(height: 16),
                          CustomTextField(
                            label: 'Confirm Password',
                            controller: _confirmPasswordController,
                            hint: 'Re-enter your password',
                            obscureText: _obscureConfirmPassword,
                            prefixIcon: const Icon(
                              Icons.lock_reset_outlined,
                              color: AppColors.textSecondary,
                              size: 20,
                            ),
                            suffixIcon: IconButton(
                              tooltip: _obscureConfirmPassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscureConfirmPassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: AppColors.textSecondary,
                                size: 20,
                              ),
                              onPressed: () {
                                setState(
                                  () => _obscureConfirmPassword =
                                      !_obscureConfirmPassword,
                                );
                              },
                            ),
                            validator: (val) => Validators.confirmPasswordField(
                              val,
                              _passwordController.text,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.infoLight.withAlpha(140),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.info.withAlpha(60),
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 17,
                                  color: AppColors.infoDark,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'New self-registered accounts await manager approval and are granted the User self-service role.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.infoDark,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          CustomButton(
                            text: 'Submit for Manager Approval',
                            isLoading: isLoading,
                            onPressed: isLoading ? null : _handleRegister,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Already have an account?',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () {
                                  ref
                                      .read(authProvider.notifier)
                                      .clearMessages();
                                  Navigator.of(context).pop();
                                },
                          child: const Text(
                            'Sign In',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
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
