import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_response.dart';
import '../../../core/services/firebase_auth_service.dart';
import '../../../core/storage/token_storage.dart';
import '../models/auth_models.dart';
import '../models/user_model.dart';

class AuthRepository {
  final ApiClient _apiClient;
  final FirebaseAuthService _firebaseAuth;

  AuthRepository({
    ApiClient? apiClient,
    FirebaseAuthService? firebaseAuthService,
  }) : _apiClient = apiClient ?? ApiClient(),
       _firebaseAuth = firebaseAuthService ?? FirebaseAuthService();

  FirebaseAuthService get firebaseAuth => _firebaseAuth;
  User? get currentFirebaseUser => _firebaseAuth.currentUser;

  /// Calls `/api/me/` (with fallback to `/api/auth/status/` if profile is missing)
  /// so the app routes strictly by backend-authoritative role, account_status,
  /// and must_change_password.
  Future<ApiResponse<AuthStatusResult>> fetchSessionStatus({
    String? idToken,
  }) async {
    final token = idToken ?? await _firebaseAuth.getIdToken(forceRefresh: true);
    if (token == null || token.isEmpty) {
      return ApiResponse.error(
        'No active authentication session.',
        statusCode: 401,
      );
    }
    await TokenStorage.saveIdToken(token);

    final meRes = await _apiClient.get<Map<String, dynamic>>(
      ApiEndpoints.currentUser,
      overrideToken: token,
      skipAuthRefresh: true,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (meRes.success && meRes.data != null) {
      final user = UserModel.fromJson(meRes.data!);
      if (user.accountStatus == AccountStatus.active) {
        await TokenStorage.saveUser(user.toJson());
      }
      return ApiResponse.success(
        AuthStatusResult(
          status: user.accountStatus.apiValue,
          email: user.email,
          mustChangePassword: user.mustChangePassword,
          isActive: user.isActive,
          user: user,
        ),
        message: meRes.message,
        statusCode: meRes.statusCode,
      );
    }

    if (meRes.code == 'profile_not_found' || meRes.statusCode == 401) {
      return _apiClient.get<AuthStatusResult>(
        ApiEndpoints.authStatus,
        overrideToken: token,
        skipAuthRefresh: true,
        fromJson: (json) =>
            AuthStatusResult.fromJson(json as Map<String, dynamic>),
      );
    }

    return ApiResponse.error(
      meRes.message,
      code: meRes.code,
      statusCode: meRes.statusCode,
      errors: meRes.errors,
    );
  }

  Future<ApiResponse<UserModel>> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final fbResult = await _firebaseAuth.signInWithEmail(
      email: email,
      password: password,
    );
    if (!fbResult.success || fbResult.idToken == null) {
      return ApiResponse.error(
        fbResult.errorMessage ?? 'Unable to sign in.',
        code: fbResult.errorCode,
      );
    }

    await TokenStorage.saveIdToken(fbResult.idToken!);
    return verifyBackendLogin(idToken: fbResult.idToken!);
  }

  Future<ApiResponse<UserModel>> verifyBackendLogin({
    required String idToken,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.login,
      overrideToken: idToken,
      skipAuthRefresh: true,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      final userJson = response.data!['user'] as Map<String, dynamic>?;
      if (userJson != null) {
        final user = UserModel.fromJson(userJson);
        await TokenStorage.saveUser(user.toJson());
        return ApiResponse.success(
          user,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    UserModel? pendingUser;
    if (response.data is Map<String, dynamic>) {
      final userJson = response.data!['user'];
      if (userJson is Map<String, dynamic>) {
        pendingUser = UserModel.fromJson(userJson);
      }
    }

    return ApiResponse.error(
      response.message.isNotEmpty
          ? response.message
          : 'Unable to verify your account.',
      errors: response.errors,
      statusCode: response.statusCode,
      code: response.code,
      data: pendingUser,
    );
  }

  Future<ApiResponse<OnboardingInitResult>> createFirebaseUserAndInitProfile({
    required String fullName,
    required String phoneE164,
    required String email,
    required String password,
  }) async {
    final fbResult = await _firebaseAuth.createUserWithEmail(
      email: email,
      password: password,
      fullName: fullName,
    );

    if (!fbResult.success || fbResult.idToken == null) {
      return ApiResponse.error(
        fbResult.errorMessage ?? 'Unable to create your account.',
        code: fbResult.errorCode,
      );
    }

    await TokenStorage.saveIdToken(fbResult.idToken!);
    return initBackendProfile(
      payload: RegisterInitPayload(
        fullName: fullName,
        phoneE164: phoneE164,
        email: email,
      ),
      idToken: fbResult.idToken,
    );
  }

  Future<ApiResponse<OnboardingInitResult>> initBackendProfile({
    required RegisterInitPayload payload,
    String? idToken,
  }) async {
    final token = idToken ?? await _firebaseAuth.getIdToken(forceRefresh: true);
    if (token == null || token.isEmpty) {
      return ApiResponse.error(
        'Your session expired. Please sign in again.',
        statusCode: 401,
      );
    }

    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.registerInit,
      data: payload.toJson(),
      overrideToken: token,
      skipAuthRefresh: true,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.data != null) {
      final result = OnboardingInitResult.fromJson(response.data!);
      if (response.success) {
        return ApiResponse.success(
          result,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
      return ApiResponse.error(
        response.message,
        code: response.code,
        statusCode: response.statusCode,
        errors: response.errors,
        data: result,
      );
    }

    return ApiResponse.error(
      response.message,
      code: response.code,
      statusCode: response.statusCode,
      errors: response.errors,
    );
  }

  Future<ApiResponse<UserModel>> updatePasswordAndConfirm({
    required String newPassword,
    String? currentPassword,
  }) async {
    final fbRes = await _firebaseAuth.updatePassword(
      newPassword: newPassword,
      currentPassword: currentPassword,
    );
    if (!fbRes.success || fbRes.idToken == null || fbRes.idToken!.isEmpty) {
      return ApiResponse.error(
        fbRes.errorMessage ?? 'Failed to update Firebase password.',
        code: fbRes.errorCode,
      );
    }

    await TokenStorage.saveIdToken(fbRes.idToken!);
    final confirmRes = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.passwordChanged,
      overrideToken: fbRes.idToken,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (confirmRes.success && confirmRes.data != null) {
      final user = UserModel.fromJson(confirmRes.data!);
      await TokenStorage.saveUser(user.toJson());
      return ApiResponse.success(
        user,
        message: confirmRes.message,
        statusCode: confirmRes.statusCode,
      );
    }

    return ApiResponse.error(
      confirmRes.message,
      code: confirmRes.code,
      statusCode: confirmRes.statusCode,
      errors: confirmRes.errors,
    );
  }

  Future<ApiResponse<UserModel>> getCurrentUser() async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      ApiEndpoints.currentUser,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      final user = UserModel.fromJson(response.data!);
      await TokenStorage.saveUser(user.toJson());
      return ApiResponse.success(user);
    }

    return ApiResponse.error(
      response.message,
      errors: response.errors,
      statusCode: response.statusCode,
      code: response.code,
    );
  }

  Future<FirebaseAuthResult> sendPasswordReset(String email) {
    return _firebaseAuth.sendPasswordResetEmail(email);
  }

  Future<void> logout() async {
    try {
      final token = await _firebaseAuth.getIdToken(forceRefresh: false);
      if (token != null && token.isNotEmpty) {
        await _apiClient.post<dynamic>(
          ApiEndpoints.logout,
          overrideToken: token,
          skipAuthRefresh: true,
        );
      }
    } catch (_) {
      // Clear local session regardless of network state
    }
    await _firebaseAuth.signOut();
    await TokenStorage.clearAll();
  }
}
