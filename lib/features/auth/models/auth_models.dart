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

class UserSummaryStats {
  final int totalUsers;
  final int totalManagers;
  final int totalAdmins;
  final int activeAccounts;
  final int suspendedAccounts;
  final int disabledAccounts;
  final int pendingAccounts;

  const UserSummaryStats({
    this.totalUsers = 0,
    this.totalManagers = 0,
    this.totalAdmins = 0,
    this.activeAccounts = 0,
    this.suspendedAccounts = 0,
    this.disabledAccounts = 0,
    this.pendingAccounts = 0,
  });

  factory UserSummaryStats.fromJson(Map<String, dynamic> json) {
    return UserSummaryStats(
      totalUsers: json['total_users'] as int? ?? 0,
      totalManagers: json['total_managers'] as int? ?? 0,
      totalAdmins: json['total_admins'] as int? ?? 0,
      activeAccounts: json['active_accounts'] as int? ?? 0,
      suspendedAccounts: json['suspended_accounts'] as int? ?? 0,
      disabledAccounts: json['disabled_accounts'] as int? ?? 0,
      pendingAccounts: json['pending_accounts'] as int? ?? 0,
    );
  }
}

class AuditLogEntry {
  final int id;
  final String action;
  final String actorName;
  final String actorEmail;
  final String targetName;
  final String targetEmail;
  final Map<String, dynamic> previousValue;
  final Map<String, dynamic> newValue;
  final String createdAt;

  const AuditLogEntry({
    required this.id,
    required this.action,
    required this.actorName,
    required this.actorEmail,
    required this.targetName,
    required this.targetEmail,
    required this.previousValue,
    required this.newValue,
    required this.createdAt,
  });

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) {
    return AuditLogEntry(
      id: json['id'] as int? ?? 0,
      action: json['action'] as String? ?? '',
      actorName: json['actor_name'] as String? ?? 'System',
      actorEmail: json['actor_email'] as String? ?? '',
      targetName: json['target_name'] as String? ?? '',
      targetEmail: json['target_email'] as String? ?? '',
      previousValue: json['previous_value'] is Map<String, dynamic>
          ? json['previous_value'] as Map<String, dynamic>
          : const {},
      newValue: json['new_value'] is Map<String, dynamic>
          ? json['new_value'] as Map<String, dynamic>
          : const {},
      createdAt: json['created_at'] as String? ?? '',
    );
  }
}
