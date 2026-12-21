class ApiEndpoints {
  // Default base URL. For Android Emulator: 'http://10.0.2.2:8000/api/'
  // For Windows/Localhost: 'http://127.0.0.1:8000/api/'
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000/api/',
  );

  // Firebase-backed Auth, Onboarding & Notifications
  static const String registerInit = 'auth/register/init/';
  static const String onboardingRegister = 'auth/onboarding/';
  static const String authStatus = 'auth/status/';
  static const String passwordChanged = 'auth/password-changed/';
  static const String login = 'auth/login/';
  static const String logout = 'auth/logout/';
  static const String currentUser = 'me/';
  static const String users = 'users/';
  static String userDetail(int id) => 'users/$id/';
  static String activateUser(int id) => 'users/$id/activate/';
  static String deactivateUser(int id) => 'users/$id/deactivate/';
  static String updateUserRole(int id) => 'users/$id/role/';

  // Onboarding Approvals & Manager Provisioning
  static const String onboardingRegistrations = 'onboarding/registrations/';
  static String onboardingRegistrationDetail(int id) =>
      'onboarding/registrations/$id/';
  static String approveRegistration(int id) =>
      'onboarding/registrations/$id/approve/';
  static String rejectRegistration(int id) =>
      'onboarding/registrations/$id/reject/';
  static const String managerCreateUser = 'onboarding/users/create/';

  // Durable Notifications
  static const String notifications = 'notifications/';
  static String markNotificationRead(int id) => 'notifications/$id/read/';
  static const String markAllNotificationsRead = 'notifications/mark_all_read/';

  // Departments & Shifts
  static const String departments = 'departments/';
  static const String shifts = 'shifts/';

  // Staff
  static const String staff = 'staff/';
  static const String myStaff = 'staff/me/';
  static String staffDetail(int id) => 'staff/$id/';
  static String activateStaff(int id) => 'staff/$id/activate/';
  static String deactivateStaff(int id) => 'staff/$id/deactivate/';

  // Attendance
  static const String attendance = 'attendance/';
  static const String myAttendance = 'attendance/me/';
  static const String attendanceSummary = 'attendance/summary/';
  static const String dailyRoster = 'attendance/daily_roster/';
  static const String bulkMarkAttendance = 'attendance/bulk_mark/';

  // Advances
  static const String advances = 'advances/';
  static const String myAdvances = 'advances/me/';
  static String advanceDetail(int id) => 'advances/$id/';

  // Payroll
  static const String payroll = 'payroll/';
  static const String myPayroll = 'payroll/me/';
  static String payrollDetail(int id) => 'payroll/$id/';
  static const String payrollSummary = 'payroll/summary/';
  static const String generatePayroll = 'payroll/generate/';
  static String finalizePayroll(int id) => 'payroll/$id/finalize/';
  static String finalizeAllPayroll = 'payroll/finalize_all/';

  // Dashboard
  static const String dashboardKpi = 'dashboard/kpi/';
  static const String myDashboard = 'dashboard/me/';
}
