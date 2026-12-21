import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_button.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class PendingProfileScreen extends ConsumerStatefulWidget {
  const PendingProfileScreen({super.key});

  @override
  ConsumerState<PendingProfileScreen> createState() =>
      _PendingProfileScreenState();
}

class _PendingProfileScreenState extends ConsumerState<PendingProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  late final TextEditingController _phoneController;
  String _selectedCountryCode = '+91';

  @override
  void initState() {
    super.initState();
    final initialPhone = ref.read(authProvider).pendingPhone ?? '';
    _phoneController = TextEditingController(
      text: initialPhone.startsWith('+91')
          ? initialPhone.substring(3)
          : initialPhone,
    );
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final raw = _phoneController.text.trim();
    final phoneE164 = raw.startsWith('+')
        ? Validators.normalizePhoneToE164(
            raw,
            defaultCountryCode: _selectedCountryCode,
          )
        : Validators.normalizePhoneToE164(
            '$_selectedCountryCode$raw',
            defaultCountryCode: _selectedCountryCode,
          );

    await ref
        .read(authProvider.notifier)
        .completePendingProfile(
          fullName: _fullNameController.text.trim(),
          phoneE164: phoneE164,
        );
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
        actions: [
          TextButton.icon(
            onPressed: isLoading
                ? null
                : () => ref.read(authProvider.notifier).logout(),
            icon: const Icon(
              Icons.logout_rounded,
              size: 18,
              color: AppColors.textSecondary,
            ),
            label: const Text(
              'Sign Out',
              style: TextStyle(color: AppColors.textSecondary),
            ),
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
                      title: 'Complete your profile',
                      subtitle: authState.pendingEmail != null
                          ? 'Finish setting up ${authState.pendingEmail} to request manager approval.'
                          : 'Enter your contact details to submit your registration request.',
                      icon: Icons.badge_outlined,
                    ),
                    const SizedBox(height: 20),
                    const AuthVerificationStepBar(currentStep: 1),
                    const SizedBox(height: 20),
                    if (authState.errorMessage != null)
                      AuthMessageBanner(
                        message: authState.errorMessage!,
                        isError: true,
                      ),
                    if (authState.infoMessage != null)
                      AuthMessageBanner(
                        message: authState.infoMessage!,
                        isError: false,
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
                          const SizedBox(height: 20),
                          CustomButton(
                            text: 'Submit for Approval',
                            isLoading: isLoading,
                            onPressed: isLoading ? null : _submit,
                          ),
                        ],
                      ),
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
