import '../../departments/models/department_model.dart';
import '../../shifts/models/shift_model.dart';

class SalaryHistoryEntry {
  final int id;
  final double monthlySalary;
  final String effectiveFrom;
  final String? changedByUsername;
  final String reason;
  final String? createdAt;

  SalaryHistoryEntry({
    required this.id,
    required this.monthlySalary,
    required this.effectiveFrom,
    this.changedByUsername,
    this.reason = '',
    this.createdAt,
  });

  factory SalaryHistoryEntry.fromJson(Map<String, dynamic> json) {
    return SalaryHistoryEntry(
      id: json['id'] as int? ?? 0,
      monthlySalary:
          double.tryParse(json['monthly_salary']?.toString() ?? '0') ?? 0.0,
      effectiveFrom: json['effective_from'] as String? ?? '',
      changedByUsername: json['changed_by_username'] as String?,
      reason: json['reason'] as String? ?? '',
      createdAt: json['created_at'] as String?,
    );
  }
}

class StaffModel {
  final int id;
  final int? userId;
  final String employeeCode;
  final String fullName;
  final String phone;
  final String joiningDate;
  final int departmentId;
  final String departmentName;
  final DepartmentModel? departmentDetail;
  final String designation;
  final int? shiftId;
  final String? shiftName;
  final ShiftModel? shiftDetail;
  final String salaryType;
  final double monthlySalary;
  final double dailySalary;
  final double shiftHours;
  final double hourlySalary;
  final String? activeSalaryEffectiveFrom;
  final List<SalaryHistoryEntry> salaryHistory;
  final List<Map<String, dynamic>> recalculatedDraftPayrolls;
  final String status;

  StaffModel({
    required this.id,
    this.userId,
    required this.employeeCode,
    required this.fullName,
    required this.phone,
    required this.joiningDate,
    required this.departmentId,
    required this.departmentName,
    this.departmentDetail,
    required this.designation,
    this.shiftId,
    this.shiftName,
    this.shiftDetail,
    required this.salaryType,
    required this.monthlySalary,
    required this.dailySalary,
    this.shiftHours = 8.0,
    this.hourlySalary = 0.0,
    this.activeSalaryEffectiveFrom,
    this.salaryHistory = const [],
    this.recalculatedDraftPayrolls = const [],
    required this.status,
  });

  bool get isActive => status.toUpperCase() == 'ACTIVE';

  factory StaffModel.fromJson(Map<String, dynamic> json) {
    DepartmentModel? deptDetail;
    if (json['department_detail'] != null &&
        json['department_detail'] is Map<String, dynamic>) {
      deptDetail = DepartmentModel.fromJson(
        json['department_detail'] as Map<String, dynamic>,
      );
    }

    ShiftModel? sDetail;
    if (json['shift_detail'] != null &&
        json['shift_detail'] is Map<String, dynamic>) {
      sDetail = ShiftModel.fromJson(
        json['shift_detail'] as Map<String, dynamic>,
      );
    }

    final rawHistory = json['salary_history'];
    final parsedHistory = rawHistory is List
        ? rawHistory
              .whereType<Map<String, dynamic>>()
              .map(SalaryHistoryEntry.fromJson)
              .toList()
        : <SalaryHistoryEntry>[];

    final rawRecalc = json['recalculated_draft_payrolls'];
    final parsedRecalc = rawRecalc is List
        ? rawRecalc.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    return StaffModel(
      id: json['id'] as int? ?? 0,
      userId: json['user'] as int?,
      employeeCode: json['employee_code'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      joiningDate: json['joining_date'] as String? ?? '',
      departmentId: json['department'] as int? ?? (deptDetail?.id ?? 0),
      departmentName:
          json['department_name'] as String? ?? (deptDetail?.name ?? 'General'),
      departmentDetail: deptDetail,
      designation: json['designation'] as String? ?? '',
      shiftId: json['shift'] as int?,
      shiftName: json['shift_name'] as String? ?? (sDetail?.name ?? 'None'),
      shiftDetail: sDetail,
      salaryType: json['salary_type'] as String? ?? 'MONTHLY',
      monthlySalary:
          double.tryParse(json['monthly_salary']?.toString() ?? '0') ?? 0.0,
      dailySalary:
          double.tryParse(json['daily_salary']?.toString() ?? '0') ?? 0.0,
      shiftHours:
          double.tryParse(
            json['shift_hours']?.toString() ??
                (sDetail?.durationHours.toString() ?? '8.0'),
          ) ??
          8.0,
      hourlySalary:
          double.tryParse(json['hourly_salary']?.toString() ?? '0') ?? 0.0,
      activeSalaryEffectiveFrom:
          json['active_salary_effective_from'] as String?,
      salaryHistory: parsedHistory,
      recalculatedDraftPayrolls: parsedRecalc,
      status: json['status'] as String? ?? 'ACTIVE',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (userId != null) 'user': userId,
      'employee_code': employeeCode,
      'full_name': fullName,
      'phone': phone,
      'joining_date': joiningDate,
      'department': departmentId,
      'designation': designation,
      'shift': shiftId,
      'salary_type': salaryType,
      'monthly_salary': monthlySalary.toStringAsFixed(2),
      'status': status,
    };
  }
}
