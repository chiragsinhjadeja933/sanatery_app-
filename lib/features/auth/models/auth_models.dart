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

  Map<String, dynamic> toJson() => {
    'full_name': fullName,
    'phone': phoneE164,
    'email': email,
  };
}

class OnboardingInitResult {
  final String status;
  final int? registrationRequestId;
  final UserModel? user;

  const OnboardingInitResult({
    required this.status,
    this.registrationRequestId,
    this.user,
  });

  factory OnboardingInitResult.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    return OnboardingInitResult(
      status: json['status'] as String? ?? 'PENDING_APPROVAL',
      registrationRequestId: json['registration_request_id'] as int?,
      user: userMap is Map<String, dynamic>
          ? UserModel.fromJson(userMap)
          : null,
    );
  }
}

class AuthStatusResult {
  final String status;
  final String? email;
  final bool mustChangePassword;
  final bool isActive;
  final UserModel? user;

  const AuthStatusResult({
    required this.status,
    this.email,
    this.mustChangePassword = false,
    this.isActive = false,
    this.user,
  });

  factory AuthStatusResult.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    final parsedUser = userMap is Map<String, dynamic>
        ? UserModel.fromJson(userMap)
        : null;
    return AuthStatusResult(
      status:
          json['status'] as String? ??
          parsedUser?.accountStatus.apiValue ??
          'MISSING_PROFILE',
      email: json['email'] as String? ?? parsedUser?.email,
      mustChangePassword:
          json['must_change_password'] as bool? ??
          parsedUser?.mustChangePassword ??
          false,
      isActive: json['is_active'] as bool? ?? parsedUser?.isActive ?? false,
      user: parsedUser,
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
