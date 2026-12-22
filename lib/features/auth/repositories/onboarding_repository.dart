import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_response.dart';
import '../models/auth_models.dart';

class OnboardingRepository {
  final ApiClient _apiClient;

  OnboardingRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  Future<ApiResponse<List<RegistrationRequestModel>>> getRegistrations({
    String? statusFilter,
  }) async {
    final query = <String, dynamic>{};
    if (statusFilter != null && statusFilter.isNotEmpty) {
      query['status'] = statusFilter;
    }

    final response = await _apiClient.get<dynamic>(
      ApiEndpoints.onboardingRegistrations,
      queryParameters: query.isEmpty ? null : query,
    );

    if (response.success && response.data != null) {
      List<dynamic> items = [];
      if (response.data is List) {
        items = response.data as List;
      } else if (response.data is Map<String, dynamic> &&
          response.data['results'] is List) {
        items = response.data['results'] as List;
      }
      final parsed = items
          .map(
            (e) => RegistrationRequestModel.fromJson(e as Map<String, dynamic>),
          )
          .toList();
      return ApiResponse.success(parsed, statusCode: response.statusCode);
    }
    return ApiResponse.error(
      response.message,
      code: response.code,
      statusCode: response.statusCode,
      errors: response.errors,
    );
  }

  Future<ApiResponse<RegistrationRequestModel>> approveRegistration({
    required int registrationId,
    required String employeeCode,
    required int departmentId,
    int? shiftId,
    required String designation,
    required String monthlySalary,
    String? joiningDate,
    String? phone,
    String managerNotes = '',
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.approveRegistration(registrationId),
      data: {
        'employee_code': employeeCode.trim().toUpperCase(),
        'department': departmentId,
        'shift': ?shiftId,
        'designation': designation.trim(),
        'monthly_salary': monthlySalary.trim(),
        if (joiningDate != null && joiningDate.isNotEmpty)
          'joining_date': joiningDate,
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        'manager_notes': managerNotes.trim(),
      },
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      final regJson = response.data!['registration'] as Map<String, dynamic>?;
      if (regJson != null) {
        return ApiResponse.success(
          RegistrationRequestModel.fromJson(regJson),
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }
    return ApiResponse.error(
      response.message,
      code: response.code,
      statusCode: response.statusCode,
      errors: response.errors,
    );
  }

  Future<ApiResponse<RegistrationRequestModel>> rejectRegistration({
    required int registrationId,
    String managerNotes = '',
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.rejectRegistration(registrationId),
      data: {'manager_notes': managerNotes.trim()},
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      final regJson = response.data!['registration'] as Map<String, dynamic>?;
      if (regJson != null) {
        return ApiResponse.success(
          RegistrationRequestModel.fromJson(regJson),
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }
    return ApiResponse.error(
      response.message,
      code: response.code,
      statusCode: response.statusCode,
      errors: response.errors,
    );
  }

  Future<ApiResponse<ManagerProvisionUserResult>> createManagedUser({
    required String fullName,
    required String phoneE164,
    required String employeeCode,
    required String email,
    required int departmentId,
    int? shiftId,
    required String designation,
    required String joiningDate,
    required String monthlySalary,
    required String temporaryPassword,
    required String operationId,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.managerCreateUser,
      headers: {'Idempotency-Key': operationId},
      data: {
        'full_name': fullName.trim(),
        'phone': phoneE164.trim(),
        'employee_code': employeeCode.trim().toUpperCase(),
        'email': email.trim().toLowerCase(),
        'department': departmentId,
        'shift': ?shiftId,
        'designation': designation.trim(),
        'joining_date': joiningDate,
        'monthly_salary': monthlySalary.trim(),
        'temporary_password': temporaryPassword,
        'operation_id': operationId,
      },
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      return ApiResponse.success(
        ManagerProvisionUserResult.fromJson(response.data!),
        message: response.message,
        statusCode: response.statusCode,
      );
    }
    return ApiResponse.error(
      response.message,
      code: response.code,
      statusCode: response.statusCode,
      errors: response.errors,
      isRetryable: response.isRetryable,
    );
  }

  Future<ApiResponse<List<AppNotificationModel>>> getNotifications({
    bool unreadOnly = false,
  }) async {
    final response = await _apiClient.get<dynamic>(
      ApiEndpoints.notifications,
      queryParameters: unreadOnly ? {'unread_only': 'true'} : null,
    );

    if (response.success && response.data != null) {
      List<dynamic> items = [];
      if (response.data is List) {
        items = response.data as List;
      } else if (response.data is Map<String, dynamic> &&
          response.data['results'] is List) {
        items = response.data['results'] as List;
      }
      final parsed = items
          .map((e) => AppNotificationModel.fromJson(e as Map<String, dynamic>))
          .toList();
      return ApiResponse.success(parsed, statusCode: response.statusCode);
    }
    return ApiResponse.error(
      response.message,
      code: response.code,
      statusCode: response.statusCode,
      errors: response.errors,
    );
  }

  Future<ApiResponse<AppNotificationModel>> markNotificationRead(int id) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.markNotificationRead(id),
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(
        AppNotificationModel.fromJson(response.data!),
        message: response.message,
        statusCode: response.statusCode,
      );
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<void>> markAllNotificationsRead() async {
    final response = await _apiClient.post<dynamic>(
      ApiEndpoints.markAllNotificationsRead,
    );
    if (response.success) {
      return ApiResponse.success(null, message: response.message);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }
}
