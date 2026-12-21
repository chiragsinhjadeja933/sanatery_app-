import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_response.dart';
import '../models/auth_models.dart';
import '../models/user_model.dart';

class UserRepository {
  final ApiClient _apiClient = ApiClient();

  Future<ApiResponse<List<UserModel>>> getUsers({
    String? search,
    String? role,
    String? accountStatus,
  }) async {
    final query = <String, dynamic>{};
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    if (role != null && role.trim().isNotEmpty && role != 'ALL') {
      query['role'] = role.trim().toUpperCase();
    }
    if (accountStatus != null && accountStatus.trim().isNotEmpty && accountStatus != 'ALL') {
      query['account_status'] = accountStatus.trim().toUpperCase();
    }

    final response = await _apiClient.get<dynamic>(
      ApiEndpoints.users,
      queryParameters: query.isEmpty ? null : query,
    );

    if (response.success && response.data != null) {
      List<dynamic> listData = [];
      if (response.data is List) {
        listData = response.data as List;
      } else if (response.data is Map<String, dynamic> && response.data['results'] != null) {
        listData = response.data['results'] as List;
      }

      final users = listData
          .map((item) => UserModel.fromJson(item as Map<String, dynamic>))
          .toList();
      return ApiResponse.success(users);
    }

    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserSummaryStats>> getSummary() async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      ApiEndpoints.usersSummary,
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(UserSummaryStats.fromJson(response.data!));
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<List<AuditLogEntry>>> getUserAuditLogs(int userId) async {
    final response = await _apiClient.get<dynamic>(ApiEndpoints.userAuditLogs(userId));
    if (response.success && response.data is List) {
      final list = (response.data as List)
          .map((item) => AuditLogEntry.fromJson(item as Map<String, dynamic>))
          .toList();
      return ApiResponse.success(list);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> promoteToManager(int id) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.promoteUser(id),
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!), message: response.message);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> demoteToUser(int id) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.demoteUser(id),
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!), message: response.message);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> setUserStatus({
    required int id,
    required String action, // 'activate', 'suspend', 'deactivate'
  }) async {
    final path = switch (action) {
      'activate' => ApiEndpoints.activateUser(id),
      'suspend' => ApiEndpoints.suspendUser(id),
      _ => ApiEndpoints.deactivateUser(id),
    };
    final response = await _apiClient.post<Map<String, dynamic>>(
      path,
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!), message: response.message);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<void>> initiatePasswordReset(int id) async {
    final response = await _apiClient.post<dynamic>(ApiEndpoints.resetUserPassword(id));
    if (response.success) {
      return ApiResponse.success(null, message: response.message);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> updateUserRole({
    required int id,
    required String role,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.updateUserRole(id),
      data: {'role': role},
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!), message: response.message);
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> linkStaffProfile({
    required int userId,
    required int? staffId,
  }) async {
    final response = await _apiClient.patch<Map<String, dynamic>>(
      ApiEndpoints.userDetail(userId),
      data: {'staff_id': staffId},
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      return ApiResponse.success(
        UserModel.fromJson(response.data!),
        message: staffId == null ? 'Employee profile unlinked.' : 'Employee profile linked successfully.',
      );
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }
}
