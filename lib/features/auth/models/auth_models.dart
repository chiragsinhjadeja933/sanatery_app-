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

class RegistrationRequestModel {
  final int id;
  final int userId;
  final String firebaseUid;
  final String fullName;
  final String email;
  final String phone;
  final String status;
  final String approvedEmployeeCode;
  final int? approvedDepartmentId;
  final String? departmentName;
  final int? approvedShiftId;
  final String? shiftName;
  final String approvedDesignation;
  final int? staffId;
  final String? reviewedByName;
  final String? reviewedAt;
  final String managerNotes;
  final String? createdAt;

  const RegistrationRequestModel({
    required this.id,
    required this.userId,
    required this.firebaseUid,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.status,
    this.approvedEmployeeCode = '',
    this.approvedDepartmentId,
    this.departmentName,
    this.approvedShiftId,
    this.shiftName,
    this.approvedDesignation = '',
    this.staffId,
    this.reviewedByName,
    this.reviewedAt,
    this.managerNotes = '',
    this.createdAt,
  });

  bool get isPending => status == 'PENDING';
  bool get isApproved => status == 'APPROVED';
  bool get isRejected => status == 'REJECTED';

  factory RegistrationRequestModel.fromJson(Map<String, dynamic> json) {
    return RegistrationRequestModel(
      id: json['id'] as int? ?? 0,
      userId: json['user'] as int? ?? 0,
      firebaseUid: json['firebase_uid'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      status: json['status'] as String? ?? 'PENDING',
      approvedEmployeeCode: json['approved_employee_code'] as String? ?? '',
      approvedDepartmentId: json['approved_department'] as int?,
      departmentName: json['department_name'] as String?,
      approvedShiftId: json['approved_shift'] as int?,
      shiftName: json['shift_name'] as String?,
      approvedDesignation: json['approved_designation'] as String? ?? '',
      staffId: json['staff'] as int?,
      reviewedByName: json['reviewed_by_name'] as String?,
      reviewedAt: json['reviewed_at'] as String?,
      managerNotes: json['manager_notes'] as String? ?? '',
      createdAt: json['created_at'] as String?,
    );
  }
}

class AppNotificationModel {
  final int id;
  final String notificationType;
  final String title;
  final String message;
  final Map<String, dynamic> payload;
  final bool isRead;
  final String? readAt;
  final int? relatedRequestId;
  final String? createdAt;

  const AppNotificationModel({
    required this.id,
    required this.notificationType,
    required this.title,
    required this.message,
    this.payload = const {},
    required this.isRead,
    this.readAt,
    this.relatedRequestId,
    this.createdAt,
  });

  factory AppNotificationModel.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return AppNotificationModel(
      id: json['id'] as int? ?? 0,
      notificationType: json['notification_type'] as String? ?? 'SYSTEM',
      title: json['title'] as String? ?? '',
      message: json['message'] as String? ?? '',
      payload: rawPayload is Map<String, dynamic> ? rawPayload : const {},
      isRead: json['is_read'] as bool? ?? false,
      readAt: json['read_at'] as String?,
      relatedRequestId: json['related_request'] as int?,
      createdAt: json['created_at'] as String?,
    );
  }
}

class ManagerProvisionUserResult {
  final UserModel user;
  final int staffId;
  final String employeeCode;
  final bool idempotentReplay;

  const ManagerProvisionUserResult({
    required this.user,
    required this.staffId,
    required this.employeeCode,
    this.idempotentReplay = false,
  });

  factory ManagerProvisionUserResult.fromJson(Map<String, dynamic> json) {
    final userJson = json['user'] as Map<String, dynamic>? ?? const {};
    return ManagerProvisionUserResult(
      user: UserModel.fromJson(userJson),
      staffId: json['staff_id'] as int? ?? 0,
      employeeCode: json['employee_code'] as String? ?? '',
      idempotentReplay: json['idempotent_replay'] as bool? ?? false,
    );
  }
}
