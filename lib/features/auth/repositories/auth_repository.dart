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
  })  : _apiClient = apiClient ?? ApiClient(),
        _firebaseAuth = firebaseAuthService ?? FirebaseAuthService();

  FirebaseAuthService get firebaseAuth => _firebaseAuth;
  User? get currentFirebaseUser => _firebaseAuth.currentUser;

  Future<ApiResponse<AuthStatusResult>> fetchAuthStatus({String? idToken}) async {
    final token = idToken ?? await _firebaseAuth.getIdToken(forceRefresh: true);
    if (token == null || token.isEmpty) {
      return ApiResponse.error('No active authentication session.', statusCode: 401);
    }
    await TokenStorage.saveIdToken(token);

    return _apiClient.get<AuthStatusResult>(
      ApiEndpoints.authStatus,
      overrideToken: token,
      skipAuthRefresh: true,
      fromJson: (json) => AuthStatusResult.fromJson(json as Map<String, dynamic>),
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

  Future<ApiResponse<UserModel>> verifyBackendLogin({required String idToken}) async {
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
        return ApiResponse.success(user, message: response.message, statusCode: response.statusCode);
      }
    }

    // Parse pending user payload when backend returns 403 account_pending_verification
    UserModel? pendingUser;
    if (response.data is Map<String, dynamic>) {
      final userJson = (response.data as Map<String, dynamic>)['user'];
      if (userJson is Map<String, dynamic>) {
        pendingUser = UserModel.fromJson(userJson);
      }
    }

    return ApiResponse.error(
      response.message.isNotEmpty ? response.message : 'Unable to verify your account.',
      errors: response.errors,
      statusCode: response.statusCode,
      code: response.code,
      data: pendingUser,
    );
  }

  Future<ApiResponse<OtpActionResult>> createFirebaseUserAndInitProfile({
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

  Future<ApiResponse<OtpActionResult>> initBackendProfile({
    required RegisterInitPayload payload,
    String? idToken,
  }) async {
    final token = idToken ?? await _firebaseAuth.getIdToken(forceRefresh: true);
    if (token == null || token.isEmpty) {
      return ApiResponse.error('Your session expired. Please sign in again.', statusCode: 401);
    }

    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.registerInit,
      data: payload.toJson(),
      overrideToken: token,
      skipAuthRefresh: true,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.data != null) {
      final result = OtpActionResult.fromJson(response.data!);
      if (response.success) {
        return ApiResponse.success(result, message: response.message, statusCode: response.statusCode);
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

  Future<ApiResponse<OtpActionResult>> verifyEmailOtp(String otp) async {
    final token = await _firebaseAuth.getIdToken(forceRefresh: false);
    if (token == null || token.isEmpty) {
      return ApiResponse.error('Your session expired. Please sign in again.', statusCode: 401);
    }

    final response = await _apiClient.post<OtpActionResult>(
      ApiEndpoints.emailOtpVerify,
      data: {'otp': otp.trim()},
      overrideToken: token,
      fromJson: (json) => OtpActionResult.fromJson(json as Map<String, dynamic>),
    );

    if (response.success && response.data != null) {
      // Refresh ID token so Firebase email_verified claim updates
      final freshToken = await _firebaseAuth.getIdToken(forceRefresh: true);
      if (freshToken != null && freshToken.isNotEmpty) {
        await TokenStorage.saveIdToken(freshToken);
      }
      if (response.data!.activated && response.data!.user != null) {
        await TokenStorage.saveUser(response.data!.user!.toJson());
      }
    }
    return response;
  }

  Future<ApiResponse<OtpActionResult>> resendEmailOtp() async {
    final token = await _firebaseAuth.getIdToken(forceRefresh: false);
    if (token == null || token.isEmpty) {
      return ApiResponse.error('Your session expired. Please sign in again.', statusCode: 401);
    }

    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.emailOtpResend,
      overrideToken: token,
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.data != null) {
      final result = OtpActionResult.fromJson(response.data!);
      if (response.success) {
        return ApiResponse.success(result, message: response.message, statusCode: response.statusCode);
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

  Future<ApiResponse<OtpActionResult>> syncVerifiedPhone({String? phoneE164}) async {
    // Always force-refresh so Firebase ID token includes the newly linked phone_number claim
    final freshToken = await _firebaseAuth.getIdToken(forceRefresh: true);
    if (freshToken == null || freshToken.isEmpty) {
      return ApiResponse.error('Your session expired. Please sign in again.', statusCode: 401);
    }
    await TokenStorage.saveIdToken(freshToken);

    final response = await _apiClient.post<OtpActionResult>(
      ApiEndpoints.phoneSync,
      data: phoneE164 != null && phoneE164.isNotEmpty ? {'phone': phoneE164} : const <String, dynamic>{},
      overrideToken: freshToken,
      fromJson: (json) => OtpActionResult.fromJson(json as Map<String, dynamic>),
    );

    if (response.success && response.data != null && response.data!.activated && response.data!.user != null) {
      await TokenStorage.saveUser(response.data!.user!.toJson());
    }
    return response;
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

  Future<ApiResponse<UserModel>> confirmPasswordChanged() async {
    final freshToken = await _firebaseAuth.getIdToken(forceRefresh: true);
    if (freshToken != null && freshToken.isNotEmpty) {
      await TokenStorage.saveIdToken(freshToken);
    }
    final response = await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.passwordChanged,
      overrideToken: freshToken,
      fromJson: (json) => json as Map<String, dynamic>,
    );
    if (response.success && response.data != null) {
      final user = UserModel.fromJson(response.data!);
      await TokenStorage.saveUser(user.toJson());
      return ApiResponse.success(user, message: response.message);
    }
    return ApiResponse.error(
      response.message,
      errors: response.errors,
      statusCode: response.statusCode,
      code: response.code,
    );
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
      // Proceed with local & Firebase logout regardless of network status
    }
    await _firebaseAuth.signOut();
    await TokenStorage.clearAll();
  }
}
