import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';

class AuthBrandHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;

  const AuthBrandHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon = Icons.factory_outlined,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withAlpha(25)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                'assets/images/logo.jpeg',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(icon, color: AppColors.accent, size: 24),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sanatery App',
                  style: GoogleFonts.outfit(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    height: 1.1,
                  ),
                ),
                const Text(
                  'Sanitary Ware Management',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.outfit(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class AuthCardContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const AuthCardContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: child,
    );
  }
}

class AuthMessageBanner extends StatelessWidget {
  final String message;
  final bool isError;
  final bool isWarning;

  const AuthMessageBanner({
    super.key,
    required this.message,
    this.isError = true,
    this.isWarning = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    final Color borderColor;
    final Color iconColor;
    final Color textColor;
    final IconData iconData;

    if (isWarning) {
      bgColor = AppColors.warningLight;
      borderColor = AppColors.warning.withAlpha(110);
      iconColor = AppColors.warningDark;
      textColor = AppColors.warningDark;
      iconData = Icons.warning_amber_rounded;
    } else if (isError) {
      bgColor = AppColors.dangerLight;
      borderColor = AppColors.danger.withAlpha(90);
      iconColor = AppColors.danger;
      textColor = AppColors.dangerDark;
      iconData = Icons.error_outline_rounded;
    } else {
      bgColor = AppColors.successLight;
      borderColor = AppColors.success.withAlpha(90);
      iconColor = AppColors.successDark;
      textColor = AppColors.successDark;
      iconData = Icons.check_circle_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(iconData, color: iconColor, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: textColor,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AuthSegmentedTabs extends StatelessWidget {
  final bool isSignInActive;
  final VoidCallback onSignInTap;
  final VoidCallback onSignUpTap;

  const AuthSegmentedTabs({
    super.key,
    required this.isSignInActive,
    required this.onSignInTap,
    required this.onSignUpTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TabButton(
              label: 'Sign In',
              active: isSignInActive,
              onTap: onSignInTap,
            ),
          ),
          Expanded(
            child: _TabButton(
              label: 'Sign Up',
              active: !isSignInActive,
              onTap: onSignUpTap,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TabButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: active ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class AuthOtpInputField extends StatelessWidget {
  final TextEditingController controller;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  const AuthOtpInputField({
    super.key,
    required this.controller,
    this.validator,
    this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 6,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      style: GoogleFonts.inter(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: 12,
        color: AppColors.textPrimary,
      ),
      decoration: const InputDecoration(
        counterText: '',
        hintText: '••••••',
        hintStyle: TextStyle(
          fontSize: 22,
          letterSpacing: 10,
          color: AppColors.textTertiary,
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
      validator: validator,
      onChanged: onChanged,
    );
  }
}

class CountryDialCode {
  final String code;
  final String label;

  const CountryDialCode(this.code, this.label);
}

const List<CountryDialCode> supportedCountryCodes = [
  CountryDialCode('+91', 'IN +91'),
  CountryDialCode('+1', 'US +1'),
  CountryDialCode('+44', 'UK +44'),
  CountryDialCode('+971', 'AE +971'),
  CountryDialCode('+61', 'AU +61'),
];

class PasswordRequirementsList extends StatelessWidget {
  final String password;

  const PasswordRequirementsList({super.key, required this.password});

  @override
  Widget build(BuildContext context) {
    final checks = [
      ('8+ chars', password.length >= 8),
      ('Uppercase', RegExp(r'[A-Z]').hasMatch(password)),
      ('Lowercase', RegExp(r'[a-z]').hasMatch(password)),
      ('Number', RegExp(r'\d').hasMatch(password)),
      ('Symbol', RegExp(r'[^A-Za-z0-9]').hasMatch(password)),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: checks.map((item) {
        final met = item.$2;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: met ? AppColors.successLight : AppColors.background,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: met ? AppColors.success.withAlpha(90) : AppColors.cardBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                met ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 12,
                color: met ? AppColors.successDark : AppColors.textTertiary,
              ),
              const SizedBox(width: 4),
              Text(
                item.$1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: met ? AppColors.successDark : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class AuthVerificationStepBar extends StatelessWidget {
  final int currentStep; // 1 = Account, 2 = Email OTP, 3 = Phone OTP

  const AuthVerificationStepBar({super.key, required this.currentStep});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _stepItem(1, 'Account'),
        _connector(currentStep > 1),
        _stepItem(2, 'Email OTP'),
        _connector(currentStep > 2),
        _stepItem(3, 'Phone OTP'),
      ],
    );
  }

  Widget _stepItem(int step, String label) {
    final completed = currentStep > step;
    final active = currentStep == step;
    final bgColor = completed
        ? AppColors.success
        : active
            ? AppColors.primary
            : AppColors.background;
    final fgColor = (completed || active) ? Colors.white : AppColors.textTertiary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bgColor,
            shape: BoxShape.circle,
            border: Border.all(
              color: completed
                  ? AppColors.success
                  : active
                      ? AppColors.primary
                      : AppColors.cardBorder,
            ),
          ),
          child: completed
              ? const Icon(Icons.check, size: 14, color: Colors.white)
              : Text(
                  '$step',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                  ),
                ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _connector(bool completed) {
    return Expanded(
      child: Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: completed ? AppColors.success : AppColors.cardBorder,
      ),
    );
  }
}

void showServerSettingsSheet(
  BuildContext context, {
  required String currentUrl,
  required ValueChanged<String> onSave,
}) {
  final urlController = TextEditingController(text: currentUrl);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 20,
        bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Backend Server URL',
                style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
          const Text(
            'Set the Django REST API endpoint URL. Use HTTPS in production.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: urlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'API Base URL',
              hintText: 'https://api.example.com/api/',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                label: const Text('Localhost (127.0.0.1)'),
                onPressed: () => urlController.text = 'http://127.0.0.1:8000/api/',
              ),
              ActionChip(
                label: const Text('Android Emulator (10.0.2.2)'),
                onPressed: () => urlController.text = 'http://10.0.2.2:8000/api/',
              ),
            ],
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: () {
              final url = urlController.text.trim();
              if (url.isNotEmpty) {
                onSave(url);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Server URL updated')),
                );
              }
            },
            child: const Text('Save Server URL'),
          ),
        ],
      ),
    ),
  );
}
