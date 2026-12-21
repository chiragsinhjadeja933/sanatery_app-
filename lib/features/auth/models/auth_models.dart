import 'user_model.dart';

class RegisterInitPayload {
  final String fullName;
  final String phoneE164;
  final String email;

  const RegisterInitPayload({
    required this.fullName,
    required this.phoneE164,
    required this.email,
  });

  Map<String, dynamic> toJson() {
    return {
      'full_name': fullName.trim(),
      'phone': phoneE164.trim(),
      'email': email.trim().toLowerCase(),
    };
  }
}

class AuthStatusResult {
  final String status; // MISSING_PROFILE, PENDING_VERIFICATION, ACTIVE, DISABLED
  final bool emailVerified;
  final bool phoneVerified;
  final bool isActive;
  final UserModel? user;

  const AuthStatusResult({
    required this.status,
    required this.emailVerified,
    required this.phoneVerified,
    required this.isActive,
    this.user,
  });

  factory AuthStatusResult.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    return AuthStatusResult(
      status: json['status'] as String? ?? 'MISSING_PROFILE',
      emailVerified: json['email_verified'] as bool? ?? false,
      phoneVerified: json['phone_verified'] as bool? ?? false,
      isActive: json['is_active'] as bool? ?? false,
      user: userMap is Map<String, dynamic> ? UserModel.fromJson(userMap) : null,
    );
  }
}

class OtpActionResult {
  final bool otpSent;
  final bool emailVerified;
  final bool phoneVerified;
  final bool activated;
  final bool emailServiceConfigured;
  final int resendCooldownSeconds;
  final int retryAfterSeconds;
  final UserModel? user;

  const OtpActionResult({
    this.otpSent = false,
    this.emailVerified = false,
    this.phoneVerified = false,
    this.activated = false,
    this.emailServiceConfigured = true,
    this.resendCooldownSeconds = 60,
    this.retryAfterSeconds = 0,
    this.user,
  });

  factory OtpActionResult.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    return OtpActionResult(
      otpSent: json['otp_sent'] as bool? ?? false,
      emailVerified: json['email_verified'] as bool? ?? false,
      phoneVerified: json['phone_verified'] as bool? ?? false,
      activated: json['activated'] as bool? ?? false,
      emailServiceConfigured: json['email_service_configured'] as bool? ?? true,
      resendCooldownSeconds: json['resend_cooldown_seconds'] as int? ?? 60,
      retryAfterSeconds: json['retry_after_seconds'] as int? ?? 0,
      user: userMap is Map<String, dynamic> ? UserModel.fromJson(userMap) : null,
    );
  }
}
