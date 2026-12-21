import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_button.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class PhoneOtpScreen extends ConsumerStatefulWidget {
  const PhoneOtpScreen({super.key});

  @override
  ConsumerState<PhoneOtpScreen> createState() => _PhoneOtpScreenState();
}

class _PhoneOtpScreenState extends ConsumerState<PhoneOtpScreen> {
  final _phoneFormKey = GlobalKey<FormState>();
  final _otpFormKey = GlobalKey<FormState>();
  late final TextEditingController _phoneController;
  final _otpController = TextEditingController();

  String _selectedCountryCode = '+91';
  String? _verificationId;
  int? _resendToken;
  bool _codeSent = false;
  bool _isSendingSms = false;
  String? _localError;
  String? _localInfo;
  Timer? _cooldownTimer;
  int _cooldownRemaining = 0;

  @override
  void initState() {
    super.initState();
    final initialPhone = ref.read(authProvider).pendingPhone ??
        ref.read(authProvider).user?.phone ??
        '';
    if (initialPhone.startsWith('+91')) {
      _selectedCountryCode = '+91';
      _phoneController = TextEditingController(text: initialPhone.substring(3));
    } else if (initialPhone.startsWith('+')) {
      _phoneController = TextEditingController(text: initialPhone);
    } else {
      _phoneController = TextEditingController(text: initialPhone);
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _phoneController.dispose();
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

  String _getNormalizedPhone() {
    final raw = _phoneController.text.trim();
    if (raw.startsWith('+')) {
      return Validators.normalizePhoneToE164(raw, defaultCountryCode: _selectedCountryCode);
    }
    return Validators.normalizePhoneToE164(
      '$_selectedCountryCode$raw',
      defaultCountryCode: _selectedCountryCode,
    );
  }

  Future<void> _sendSmsOtp({bool isResend = false}) async {
    FocusScope.of(context).unfocus();
    if (_isSendingSms) return;
    if (!(_phoneFormKey.currentState?.validate() ?? false)) return;

    final phoneE164 = _getNormalizedPhone();
    ref.read(authProvider.notifier).clearMessages();
    setState(() {
      _isSendingSms = true;
      _localError = null;
      _localInfo = null;
    });

    final fbService = ref.read(authRepositoryProvider).firebaseAuth;
    await fbService.verifyPhoneNumber(
      phoneNumberE164: phoneE164,
      forceResendingToken: isResend ? _resendToken : null,
      onVerificationCompleted: (PhoneAuthCredential credential) async {
        if (!mounted) return;
        setState(() {
          _isSendingSms = false;
          _localInfo = 'Phone verified automatically. Completing setup...';
        });
        await ref.read(authProvider.notifier).verifyAndLinkPhoneCredential(
              credential,
              phoneE164: phoneE164,
            );
      },
      onVerificationFailed: (String message, String code) {
        if (!mounted) return;
        setState(() {
          _isSendingSms = false;
          _localError = message;
        });
      },
      onCodeSent: (String verificationId, int? resendToken) {
        if (!mounted) return;
        setState(() {
          _isSendingSms = false;
          _verificationId = verificationId;
          _resendToken = resendToken;
          _codeSent = true;
          _localInfo = 'A 6-digit SMS code has been sent to $phoneE164.';
        });
        _startCooldown(60);
      },
      onCodeAutoRetrievalTimeout: (String verificationId) {
        _verificationId = verificationId;
      },
    );
  }

  Future<void> _verifySmsOtp() async {
    FocusScope.of(context).unfocus();
    if (!(_otpFormKey.currentState?.validate() ?? false)) return;
    if (_verificationId == null || _verificationId!.isEmpty) {
      setState(() => _localError = 'Please request a new SMS code first.');
      return;
    }

    setState(() {
      _localError = null;
      _localInfo = null;
    });

    final credential = PhoneAuthProvider.credential(
      verificationId: _verificationId!,
      smsCode: _otpController.text.trim(),
    );

    await ref.read(authProvider.notifier).verifyAndLinkPhoneCredential(
          credential,
          phoneE164: _getNormalizedPhone(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isLoading = authState.isBusy || _isSendingSms;
    final errorMsg = _localError ?? authState.errorMessage;
    final infoMsg = _localInfo ?? authState.infoMessage;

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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AuthBrandHeader(
                    title: 'Verify your phone',
                    subtitle: 'We will link this verified mobile number to your existing account using Firebase SMS OTP.',
                    icon: Icons.sms_outlined,
                  ),
                  const SizedBox(height: 20),
                  const AuthVerificationStepBar(currentStep: 3),
                  const SizedBox(height: 20),
                  if (errorMsg != null) AuthMessageBanner(message: errorMsg, isError: true),
                  if (infoMsg != null) AuthMessageBanner(message: infoMsg, isError: false),
                  AuthCardContainer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Form(
                          key: _phoneFormKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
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
                                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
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
                                      onChanged: (_codeSent || isLoading)
                                          ? null
                                          : (val) {
                                              if (val != null) {
                                                setState(() => _selectedCountryCode = val);
                                              }
                                            },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _phoneController,
                                      enabled: !_codeSent && !isLoading,
                                      keyboardType: TextInputType.phone,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.allow(RegExp(r'[\d+\s\-]')),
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
                              if (!_codeSent) ...[
                                const SizedBox(height: 18),
                                CustomButton(
                                  text: 'Send SMS OTP',
                                  isLoading: _isSendingSms,
                                  onPressed: isLoading ? null : () => _sendSmsOtp(isResend: false),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_codeSent) ...[
                          const SizedBox(height: 18),
                          const Divider(),
                          const SizedBox(height: 16),
                          Form(
                            key: _otpFormKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  '6-Digit SMS Code',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                AuthOtpInputField(
                                  controller: _otpController,
                                  enabled: !isLoading,
                                  validator: Validators.otpField,
                                ),
                                const SizedBox(height: 18),
                                CustomButton(
                                  text: 'Verify & Activate Account',
                                  isLoading: authState.isBusy,
                                  onPressed: isLoading ? null : _verifySmsOtp,
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    TextButton(
                                      onPressed: isLoading
                                          ? null
                                          : () {
                                              setState(() {
                                                _codeSent = false;
                                                _otpController.clear();
                                                _localInfo = null;
                                                _localError = null;
                                              });
                                            },
                                      child: const Text(
                                        'Change Number',
                                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: (isLoading || _cooldownRemaining > 0)
                                          ? null
                                          : () => _sendSmsOtp(isResend: true),
                                      child: Text(
                                        _cooldownRemaining > 0
                                            ? 'Resend in ${_cooldownRemaining}s'
                                            : 'Resend SMS',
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
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
