import '../../payroll/models/payroll_model.dart';
import '../../staff/models/staff_model.dart';

class EmployeeTodayAttendanceSummary {
  final String date;
  final String status;
  final double overtimeHours;
  final double overtimePaymentAmount;
  final String remarks;

  EmployeeTodayAttendanceSummary({
    required this.date,
    required this.status,
    required this.overtimeHours,
    required this.overtimePaymentAmount,
    required this.remarks,
  });

  factory EmployeeTodayAttendanceSummary.fromJson(Map<String, dynamic> json) {
    return EmployeeTodayAttendanceSummary(
      date: json['date'] as String? ?? '',
      status: json['status'] as String? ?? 'UNMARKED',
      overtimeHours:
          double.tryParse(json['overtime_hours']?.toString() ?? '0') ?? 0.0,
      overtimePaymentAmount:
          double.tryParse(json['overtime_payment_amount']?.toString() ?? '0') ??
          0.0,
      remarks: json['remarks'] as String? ?? '',
    );
  }
}

class EmployeeMonthAttendanceSummary {
  final int month;
  final int year;
  final int daysPresent;
  final int daysHalfDay;
  final int daysAbsent;
  final int daysLeave;
  final double paidDays;
  final double overtimeHours;
  final double overtimePaymentAmount;

  EmployeeMonthAttendanceSummary({
    required this.month,
    required this.year,
    required this.daysPresent,
    required this.daysHalfDay,
    required this.daysAbsent,
    required this.daysLeave,
    required this.paidDays,
    required this.overtimeHours,
    required this.overtimePaymentAmount,
  });

  factory EmployeeMonthAttendanceSummary.fromJson(Map<String, dynamic> json) {
    return EmployeeMonthAttendanceSummary(
      month: json['month'] as int? ?? 1,
      year: json['year'] as int? ?? 2026,
      daysPresent: json['days_present'] as int? ?? 0,
      daysHalfDay: json['days_half_day'] as int? ?? 0,
      daysAbsent: json['days_absent'] as int? ?? 0,
      daysLeave: json['days_leave'] as int? ?? 0,
      paidDays: double.tryParse(json['paid_days']?.toString() ?? '0') ?? 0.0,
      overtimeHours:
          double.tryParse(json['overtime_hours']?.toString() ?? '0') ?? 0.0,
      overtimePaymentAmount:
          double.tryParse(json['overtime_payment_amount']?.toString() ?? '0') ??
          0.0,
    );
  }
}

class EmployeeDashboardModel {
  final StaffModel profile;
  final EmployeeTodayAttendanceSummary todayAttendance;
  final EmployeeMonthAttendanceSummary currentMonthAttendance;
  final PayrollModel? currentMonthPayroll;
  final int currentMonthAdvancesCount;
  final double currentMonthAdvancesTotal;

  EmployeeDashboardModel({
    required this.profile,
    required this.todayAttendance,
    required this.currentMonthAttendance,
    this.currentMonthPayroll,
    required this.currentMonthAdvancesCount,
    required this.currentMonthAdvancesTotal,
  });

  factory EmployeeDashboardModel.fromJson(Map<String, dynamic> json) {
    final adv =
        json['current_month_advances'] as Map<String, dynamic>? ?? const {};
    final payrollRaw = json['current_month_payroll'];

    return EmployeeDashboardModel(
      profile: StaffModel.fromJson(
        json['profile'] as Map<String, dynamic>? ?? const {},
      ),
      todayAttendance: EmployeeTodayAttendanceSummary.fromJson(
        json['today_attendance'] as Map<String, dynamic>? ?? const {},
      ),
      currentMonthAttendance: EmployeeMonthAttendanceSummary.fromJson(
        json['current_month_attendance'] as Map<String, dynamic>? ?? const {},
      ),
      currentMonthPayroll: payrollRaw is Map<String, dynamic>
          ? PayrollModel.fromJson(payrollRaw)
          : null,
      currentMonthAdvancesCount: adv['count'] as int? ?? 0,
      currentMonthAdvancesTotal:
          double.tryParse(adv['total_amount']?.toString() ?? '0') ?? 0.0,
    );
  }
}
