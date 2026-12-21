import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_response.dart';
import '../models/user_model.dart';

class UserRepository {
  final ApiClient _apiClient = ApiClient();

  Future<ApiResponse<List<UserModel>>> getUsers() async {
    final response = await _apiClient.get<dynamic>(ApiEndpoints.users);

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

  Future<ApiResponse<UserModel>> createUser({
    required String fullName,
    required String email,
    required String role,
    String phone = '',
    String? firebaseUid,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.users,
      data: {
        'full_name': fullName,
        'email': email.trim().toLowerCase(),
        'role': role,
        'phone': phone.trim(),
        if (firebaseUid != null && firebaseUid.trim().isNotEmpty)
          'firebase_uid': firebaseUid.trim(),
        'is_active': true,
      },
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!));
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
      return ApiResponse.success(UserModel.fromJson(response.data!));
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> setUserActive({
    required int id,
    required bool active,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      active ? ApiEndpoints.activateUser(id) : ApiEndpoints.deactivateUser(id),
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!));
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<UserModel>> updateUser({
    required int id,
    required Map<String, dynamic> data,
  }) async {
    final response = await _apiClient.patch<Map<String, dynamic>>(
      ApiEndpoints.userDetail(id),
      data: data,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      return ApiResponse.success(UserModel.fromJson(response.data!));
    }
    return ApiResponse.error(response.message, errors: response.errors);
  }

  Future<ApiResponse<void>> deleteUser(int id) async {
    return _apiClient.delete(ApiEndpoints.userDetail(id));
  }
}
