class ApiEndpoints {
  // Default base URL. For Android Emulator: 'http://10.0.2.2:8000/api/'
  // For Windows/Localhost: 'http://127.0.0.1:8000/api/'
  // In production, configure HTTPS URL via server settings or --dart-define=API_BASE_URL=...
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000/api/',
  );

  // Firebase-backed Auth & Onboarding
  static const String registerInit = 'auth/register/init/';
  static const String emailOtpVerify = 'auth/email-otp/verify/';
  static const String emailOtpResend = 'auth/email-otp/resend/';
  static const String phoneSync = 'auth/phone/sync/';
  static const String authStatus = 'auth/status/';
  static const String login = 'auth/login/';
  static const String logout = 'auth/logout/';
  static const String currentUser = 'auth/me/';
  static const String users = 'users/';
  static String userDetail(int id) => 'users/$id/';
  static String activateUser(int id) => 'users/$id/activate/';
  static String deactivateUser(int id) => 'users/$id/deactivate/';
  static String updateUserRole(int id) => 'users/$id/role/';

  // Departments & Shifts
  static const String departments = 'departments/';
  static const String shifts = 'shifts/';

  // Staff
  static const String staff = 'staff/';
  static String staffDetail(int id) => 'staff/$id/';
  static String activateStaff(int id) => 'staff/$id/activate/';
  static String deactivateStaff(int id) => 'staff/$id/deactivate/';

  // Attendance
  static const String attendance = 'attendance/';
  static const String attendanceSummary = 'attendance/summary/';
  static const String dailyRoster = 'attendance/daily_roster/';
  static const String bulkMarkAttendance = 'attendance/bulk_mark/';

  // Advances
  static const String advances = 'advances/';
  static String advanceDetail(int id) => 'advances/$id/';

  // Payroll
  static const String payroll = 'payroll/';
  static String payrollDetail(int id) => 'payroll/$id/';
  static const String payrollSummary = 'payroll/summary/';
  static const String generatePayroll = 'payroll/generate/';
  static String finalizePayroll(int id) => 'payroll/$id/finalize/';
  static String finalizeAllPayroll = 'payroll/finalize_all/';

  // Dashboard
  static const String dashboardKpi = 'dashboard/kpi/';
}
