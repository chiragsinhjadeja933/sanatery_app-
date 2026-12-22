enum UserRole {
  admin,
  manager,
  user;

  static UserRole fromString(String? roleStr) {
    switch (roleStr?.toUpperCase()) {
      case 'ADMIN':
        return UserRole.admin;
      case 'MANAGER':
        return UserRole.manager;
      case 'USER':
      default:
        return UserRole.user;
    }
  }

  String get displayName {
    switch (this) {
      case UserRole.admin:
        return 'Admin';
      case UserRole.manager:
        return 'Manager';
      case UserRole.user:
        return 'User';
    }
  }

  String get apiValue {
    switch (this) {
      case UserRole.admin:
        return 'ADMIN';
      case UserRole.manager:
        return 'MANAGER';
      case UserRole.user:
        return 'USER';
    }
  }
}

enum AccountStatus {
  pendingVerification,
  pendingApproval,
  active,
  rejected,
  suspended,
  disabled;

  static AccountStatus fromString(String? value) {
    switch (value?.toUpperCase()) {
      case 'PENDING_VERIFICATION':
        return AccountStatus.pendingVerification;
      case 'PENDING_APPROVAL':
        return AccountStatus.pendingApproval;
      case 'REJECTED':
        return AccountStatus.rejected;
      case 'SUSPENDED':
        return AccountStatus.suspended;
      case 'DISABLED':
        return AccountStatus.disabled;
      case 'ACTIVE':
      default:
        return AccountStatus.active;
    }
  }

  String get displayName {
    switch (this) {
      case AccountStatus.pendingVerification:
        return 'Pending';
      case AccountStatus.pendingApproval:
        return 'Pending Approval';
      case AccountStatus.active:
        return 'Active';
      case AccountStatus.rejected:
        return 'Rejected';
      case AccountStatus.suspended:
        return 'Suspended';
      case AccountStatus.disabled:
        return 'Disabled';
    }
  }

  String get apiValue {
    switch (this) {
      case AccountStatus.pendingVerification:
        return 'PENDING_VERIFICATION';
      case AccountStatus.pendingApproval:
        return 'PENDING_APPROVAL';
      case AccountStatus.active:
        return 'ACTIVE';
      case AccountStatus.rejected:
        return 'REJECTED';
      case AccountStatus.suspended:
        return 'SUSPENDED';
      case AccountStatus.disabled:
        return 'DISABLED';
    }
  }
}

class UserModel {
  final int id;
  final String? firebaseUid;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  final String _fullNameRaw;
  final UserRole role;
  final String phone;
  final int? staffId;
  final bool emailVerified;
  final bool phoneVerified;
  final AccountStatus accountStatus;
  final bool mustChangePassword;
  final int unreadNotificationsCount;
  final bool isActive;
  final String? dateJoined;

  UserModel({
    required this.id,
    this.firebaseUid,
    required this.username,
    required this.email,
    required this.firstName,
    required this.lastName,
    String fullName = '',
    required this.role,
    required this.phone,
    this.staffId,
    this.emailVerified = false,
    this.phoneVerified = false,
    this.accountStatus = AccountStatus.active,
    this.mustChangePassword = false,
    this.unreadNotificationsCount = 0,
    this.isActive = true,
    this.dateJoined,
  }) : _fullNameRaw = fullName;

  String get fullName {
    if (_fullNameRaw.trim().isNotEmpty) return _fullNameRaw.trim();
    final name = '$firstName $lastName'.trim();
    if (name.isNotEmpty) return name;
    return username.isNotEmpty ? username : email;
  }

  bool get isAdmin => role == UserRole.admin;
  bool get isManager => role == UserRole.manager;
  bool get isUser => role == UserRole.user;
  bool get isUserRole => role == UserRole.user;
  bool get isManagerOrAdmin => role == UserRole.admin || role == UserRole.manager;
  bool get isOperational =>
      isActive && accountStatus == AccountStatus.active && !mustChangePassword;
  bool get isFullyVerified => emailVerified && phoneVerified;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as int? ?? 0,
      firebaseUid: json['firebase_uid'] as String?,
      username: json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
      firstName: json['first_name'] as String? ?? '',
      lastName: json['last_name'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      role: UserRole.fromString(json['role'] as String?),
      phone: json['phone'] as String? ?? '',
      staffId: json['staff_id'] as int?,
      emailVerified: json['email_verified'] as bool? ?? false,
      phoneVerified: json['phone_verified'] as bool? ?? false,
      accountStatus: AccountStatus.fromString(json['account_status'] as String?),
      mustChangePassword: json['must_change_password'] as bool? ?? false,
      unreadNotificationsCount:
          json['unread_notifications_count'] as int? ?? 0,
      isActive: json['is_active'] as bool? ?? true,
      dateJoined: json['date_joined'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'firebase_uid': firebaseUid,
      'username': username,
      'email': email,
      'full_name': fullName,
      'first_name': firstName,
      'last_name': lastName,
      'role': role.apiValue,
      'phone': phone,
      if (staffId != null) 'staff_id': staffId,
      'email_verified': emailVerified,
      'phone_verified': phoneVerified,
      'account_status': accountStatus.apiValue,
      'must_change_password': mustChangePassword,
      'unread_notifications_count': unreadNotificationsCount,
      'is_active': isActive,
      'date_joined': dateJoined,
    };
  }
}
