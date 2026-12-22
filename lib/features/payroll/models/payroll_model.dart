class PayrollModel {
  final int id;
  final int staffId;
  final String employeeCode;
  final String staffName;
  final String phone;
  final String departmentName;
  final String designation;
  final String shiftName;
  final int month;
  final int year;
  final int totalWorkingDays;
  final double daysPresent;
  final double daysHalfDay;
  final double daysAbsent;
  final double daysLeave;
  final double paidDays;
  final double overtimeHours;
  final double overtimeAmount;
  final double overtimePaymentAmount;
  final double baseSalary;
  final double basePayable;
  final double calculatedEarnedSalary;
  final double attendanceDeduction;
  final double advanceDeduction;
  final double otherDeductions;
  final double otherBonuses;
  final double grossSalary;
  final double netSalary;
  final String status;
  final bool isFinalized;
  final String? generatedAt;
  final String? finalizedAt;

  PayrollModel({
    required this.id,
    required this.staffId,
    required this.employeeCode,
    required this.staffName,
    this.phone = '',
    required this.departmentName,
    this.designation = '',
    required this.shiftName,
    required this.month,
    required this.year,
    required this.totalWorkingDays,
    required this.daysPresent,
    required this.daysHalfDay,
    required this.daysAbsent,
    required this.daysLeave,
    required this.paidDays,
    required this.overtimeHours,
    required this.overtimeAmount,
    double? overtimePaymentAmount,
    required this.baseSalary,
    required this.basePayable,
    required this.calculatedEarnedSalary,
    required this.attendanceDeduction,
    required this.advanceDeduction,
    required this.otherDeductions,
    required this.otherBonuses,
    required this.grossSalary,
    required this.netSalary,
    required this.status,
    required this.isFinalized,
    this.generatedAt,
    this.finalizedAt,
  }) : overtimePaymentAmount = overtimePaymentAmount ?? overtimeAmount;

  static int _requireInt(Map<String, dynamic> json, String key) {
    final val = json[key];
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val is String) {
      final parsed = num.tryParse(val);
      if (parsed != null) return parsed.toInt();
    }
    throw FormatException(
      'Missing or invalid integer field "$key" in payroll payload.',
    );
  }

  static double _requireDouble(Map<String, dynamic> json, String key) {
    if (!json.containsKey(key) || json[key] == null) {
      throw FormatException(
        'Missing required numeric field "$key" in payroll payload.',
      );
    }
    final val = json[key];
    if (val is num) return val.toDouble();
    final parsed = double.tryParse(val.toString());
    if (parsed == null) {
      throw FormatException('Invalid numeric field "$key" in payroll payload.');
    }
    return parsed;
  }

  static String _requireString(Map<String, dynamic> json, String key) {
    final val = json[key];
    if (val is String && val.isNotEmpty) return val;
    throw FormatException(
      'Missing or empty string field "$key" in payroll payload.',
    );
  }

  static bool _requireBool(Map<String, dynamic> json, String key) {
    final val = json[key];
    if (val is bool) return val;
    throw FormatException(
      'Missing or invalid boolean field "$key" in payroll payload.',
    );
  }

  static int _requireWorkingDays(Map<String, dynamic> json) {
    if (json['total_working_days'] != null) {
      return _requireInt(json, 'total_working_days');
    }
    if (json['payroll_days'] != null) {
      return _requireDouble(json, 'payroll_days').round();
    }
    throw const FormatException(
      'Missing required working-days field ("total_working_days" or "payroll_days") in payroll payload.',
    );
  }

  static double _requireEarnedPay(Map<String, dynamic> json) {
    if (json.containsKey('base_payable') && json['base_payable'] != null) {
      return _requireDouble(json, 'base_payable');
    }
    if (json.containsKey('calculated_earned_salary') &&
        json['calculated_earned_salary'] != null) {
      return _requireDouble(json, 'calculated_earned_salary');
    }
    throw const FormatException(
      'Missing required earned-pay field ("base_payable" or "calculated_earned_salary") in payroll payload.',
    );
  }

  static double _requireOvertimePayment(Map<String, dynamic> json) {
    if (json.containsKey('overtime_payment_amount') &&
        json['overtime_payment_amount'] != null) {
      return _requireDouble(json, 'overtime_payment_amount');
    }
    if (json.containsKey('overtime_amount') &&
        json['overtime_amount'] != null) {
      return _requireDouble(json, 'overtime_amount');
    }
    throw const FormatException(
      'Missing required overtime payment field ("overtime_payment_amount" or "overtime_amount") in payroll payload.',
    );
  }

  factory PayrollModel.fromJson(Map<String, dynamic> json) {
    final earnedPay = _requireEarnedPay(json);
    final otPay = _requireOvertimePayment(json);
    return PayrollModel(
      id: _requireInt(json, 'id'),
      staffId: _requireInt(json, 'staff'),
      employeeCode: _requireString(json, 'employee_code'),
      staffName: _requireString(json, 'staff_name'),
      phone: json['phone'] as String? ?? '',
      departmentName: _requireString(json, 'department_name'),
      designation: json['designation'] as String? ?? '',
      shiftName: (json['shift_name'] as String?) ?? 'Unassigned',
      month: _requireInt(json, 'month'),
      year: _requireInt(json, 'year'),
      totalWorkingDays: _requireWorkingDays(json),
      daysPresent: _requireDouble(json, 'days_present'),
      daysHalfDay: _requireDouble(json, 'days_half_day'),
      daysAbsent: _requireDouble(json, 'days_absent'),
      daysLeave: _requireDouble(json, 'days_leave'),
      paidDays: _requireDouble(json, 'paid_days'),
      overtimeHours: _requireDouble(json, 'overtime_hours'),
      overtimeAmount: otPay,
      overtimePaymentAmount: otPay,
      baseSalary: _requireDouble(json, 'base_salary'),
      basePayable: earnedPay,
      calculatedEarnedSalary: earnedPay,
      attendanceDeduction: _requireDouble(json, 'attendance_deduction'),
      advanceDeduction: _requireDouble(json, 'advance_deduction'),
      otherDeductions: _requireDouble(json, 'other_deductions'),
      otherBonuses: _requireDouble(json, 'other_bonuses'),
      grossSalary: _requireDouble(json, 'gross_salary'),
      netSalary: _requireDouble(json, 'net_salary'),
      status: _requireString(json, 'status'),
      isFinalized: _requireBool(json, 'is_finalized'),
      generatedAt: json['generated_at'] as String?,
      finalizedAt: json['finalized_at'] as String?,
    );
  }
}

class PayrollSummaryModel {
  final int month;
  final int year;
  final int totalRecords;
  final int draftCount;
  final int finalizedCount;
  final double totalNetSalary;
  final double totalGrossSalary;
  final double totalAdvanceDeductions;
  final double totalOvertimeAmount;

  PayrollSummaryModel({
    required this.month,
    required this.year,
    required this.totalRecords,
    required this.draftCount,
    required this.finalizedCount,
    required this.totalNetSalary,
    required this.totalGrossSalary,
    required this.totalAdvanceDeductions,
    required this.totalOvertimeAmount,
  });

  factory PayrollSummaryModel.fromJson(Map<String, dynamic> json) {
    return PayrollSummaryModel(
      month: PayrollModel._requireInt(json, 'month'),
      year: PayrollModel._requireInt(json, 'year'),
      totalRecords: PayrollModel._requireInt(json, 'total_records'),
      draftCount: PayrollModel._requireInt(json, 'draft_count'),
      finalizedCount: PayrollModel._requireInt(json, 'finalized_count'),
      totalNetSalary: PayrollModel._requireDouble(json, 'total_net_salary'),
      totalGrossSalary: PayrollModel._requireDouble(json, 'total_gross_salary'),
      totalAdvanceDeductions: PayrollModel._requireDouble(
        json,
        'total_advance_deductions',
      ),
      totalOvertimeAmount: PayrollModel._requireDouble(
        json,
        'total_overtime_amount',
      ),
    );
  }
}
