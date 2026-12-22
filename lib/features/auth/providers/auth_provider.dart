import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/token_storage.dart';
import '../models/auth_models.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';

enum AuthStatus {
  initial,
  unauthenticated,
  pendingProfile,
  pendingEmailVerification,
  pendingPhoneVerification,
  pendingApproval,
  rejected,
  mustChangePassword,
  disabled,
  authenticated,
  loading,
}

class AuthState {
  final AuthStatus status;
  final UserModel? user;
  final String? errorMessage;
  final String? infoMessage;
  final String baseUrl;
  final String? pendingEmail;
  final String? pendingPhone;
  final bool emailVerified;
  final bool phoneVerified;
  final bool isBusy;
  final bool emailServiceConfigured;
  final int resendCooldownSeconds;

  AuthState({
    required this.status,
    this.user,
    this.errorMessage,
    this.infoMessage,
    required this.baseUrl,
    this.pendingEmail,
    this.pendingPhone,
    this.emailVerified = false,
    this.phoneVerified = false,
    this.isBusy = false,
    this.emailServiceConfigured = true,
    this.resendCooldownSeconds = 0,
  });

  factory AuthState.initial() {
    return AuthState(
      status: AuthStatus.initial,
      baseUrl: '',
    );
  }

  AuthState copyWith({
    AuthStatus? status,
    UserModel? user,
    bool clearUser = false,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
    String? baseUrl,
    String? pendingEmail,
    String? pendingPhone,
    bool? emailVerified,
    bool? phoneVerified,
    bool? isBusy,
    bool? emailServiceConfigured,
    int? resendCooldownSeconds,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      baseUrl: baseUrl ?? this.baseUrl,
      pendingEmail: pendingEmail ?? this.pendingEmail,
      pendingPhone: pendingPhone ?? this.pendingPhone,
      emailVerified: emailVerified ?? this.emailVerified,
      phoneVerified: phoneVerified ?? this.phoneVerified,
      isBusy: isBusy ?? this.isBusy,
      emailServiceConfigured: emailServiceConfigured ?? this.emailServiceConfigured,
      resendCooldownSeconds: resendCooldownSeconds ?? this.resendCooldownSeconds,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final AuthRepository _authRepository;
  StreamSubscription<User?>? _authSubscription;
  bool _suppressListener = false;

  AuthNotifier(this._authRepository) : super(AuthState.initial()) {
    _listenToAuthChanges();
    checkAuth();
  }

  void _listenToAuthChanges() {
    _authSubscription = _authRepository.firebaseAuth.authStateChanges().listen((fbUser) {
      if (_suppressListener) return;
      if (fbUser == null && state.status == AuthStatus.authenticated) {
        TokenStorage.clearAll();
        state = AuthState(
          status: AuthStatus.unauthenticated,
          baseUrl: state.baseUrl,
        );
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> checkAuth() async {
    final baseUrl = await TokenStorage.getBaseUrl();
    final fbUser = _authRepository.currentFirebaseUser;

    if (fbUser == null) {
      await TokenStorage.clearAll();
      state = AuthState(
        status: AuthStatus.unauthenticated,
        baseUrl: baseUrl,
      );
      return;
    }

    final statusRes = await _authRepository.fetchAuthStatus();
    if (!statusRes.success || statusRes.data == null) {
      if (statusRes.statusCode == 401) {
        await _authRepository.logout();
        state = AuthState(
          status: AuthStatus.unauthenticated,
          baseUrl: baseUrl,
          errorMessage: 'Your session expired. Please sign in again.',
        );
      } else {
        state = AuthState(
          status: AuthStatus.unauthenticated,
          baseUrl: baseUrl,
          errorMessage: statusRes.message,
        );
      }
      return;
    }

    _applyStatusResult(statusRes.data!, baseUrl: baseUrl, fallbackEmail: fbUser.email);
  }

  void _applyStatusResult(
    AuthStatusResult res, {
    required String baseUrl,
    String? fallbackEmail,
    String? infoMessage,
  }) {
    final user = res.user;
    if (res.status == 'ACTIVE' && user != null && user.mustChangePassword) {
      state = AuthState(
        status: AuthStatus.mustChangePassword,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user.email,
        pendingPhone: user.phone,
        emailVerified: user.emailVerified,
        phoneVerified: user.phoneVerified,
      );
      return;
    }

    if (res.status == 'ACTIVE' && user != null && user.isOperational) {
      TokenStorage.saveUser(user.toJson());
      state = AuthState(
        status: AuthStatus.authenticated,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user.email,
        pendingPhone: user.phone,
        emailVerified: true,
        phoneVerified: true,
      );
      return;
    }

    if (res.status == 'PENDING_APPROVAL') {
      state = AuthState(
        status: AuthStatus.pendingApproval,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user?.email ?? fallbackEmail,
        pendingPhone: user?.phone,
        infoMessage: infoMessage ?? 'Your account is awaiting manager approval.',
      );
      return;
    }

    if (res.status == 'REJECTED') {
      state = AuthState(
        status: AuthStatus.rejected,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user?.email ?? fallbackEmail,
        errorMessage:
            'Your registration request was not approved. Please contact your manager or administrator.',
      );
      return;
    }

    if (res.status == 'DISABLED' || res.status == 'SUSPENDED') {
      state = AuthState(
        status: AuthStatus.disabled,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user?.email ?? fallbackEmail,
        errorMessage: res.status == 'SUSPENDED'
            ? 'Your account has been suspended. Please contact your administrator.'
            : 'Your account has been disabled. Please contact your administrator.',
      );
      return;
    }

    if (res.status == 'MISSING_PROFILE') {
      state = AuthState(
        status: AuthStatus.pendingProfile,
        baseUrl: baseUrl,
        pendingEmail: fallbackEmail,
        infoMessage: infoMessage ?? 'Complete your profile details to finish setting up your account.',
      );
      return;
    }

    // PENDING_VERIFICATION
    final nextStatus = !res.emailVerified
        ? AuthStatus.pendingEmailVerification
        : AuthStatus.pendingPhoneVerification;
    state = AuthState(
      status: nextStatus,
      user: user,
      baseUrl: baseUrl,
      pendingEmail: user?.email ?? fallbackEmail,
      pendingPhone: user?.phone,
      emailVerified: res.emailVerified,
      phoneVerified: res.phoneVerified,
      infoMessage: infoMessage,
    );
  }

  Future<bool> signIn(String email, String password) async {
    if (state.isBusy) return false;
    _suppressListener = true;
    state = state.copyWith(
      isBusy: true,
      clearError: true,
      clearInfo: true,
    );

    try {
      final res = await _authRepository.signInWithEmail(
        email: email,
        password: password,
      );
      final baseUrl = await TokenStorage.getBaseUrl();

      if (res.success && res.data != null) {
        final loggedInUser = res.data!;
        state = AuthState(
          status: loggedInUser.mustChangePassword
              ? AuthStatus.mustChangePassword
              : AuthStatus.authenticated,
          user: loggedInUser,
          baseUrl: baseUrl,
          pendingEmail: loggedInUser.email,
          pendingPhone: loggedInUser.phone,
          emailVerified: loggedInUser.emailVerified,
          phoneVerified: loggedInUser.phoneVerified,
        );
        return true;
      }

      if (res.code == 'account_pending_approval') {
        state = AuthState(
          status: AuthStatus.pendingApproval,
          user: res.data,
          baseUrl: baseUrl,
          pendingEmail: res.data?.email ?? email.trim().toLowerCase(),
          pendingPhone: res.data?.phone,
          infoMessage: res.message,
        );
        return false;
      }

      if (res.code == 'account_pending_verification' && res.data != null) {
        final pending = res.data!;
        state = AuthState(
          status: !pending.emailVerified
              ? AuthStatus.pendingEmailVerification
              : AuthStatus.pendingPhoneVerification,
          user: pending,
          baseUrl: baseUrl,
          pendingEmail: pending.email,
          pendingPhone: pending.phone,
          emailVerified: pending.emailVerified,
          phoneVerified: pending.phoneVerified,
          infoMessage: res.message,
        );
        return false;
      }

      if (res.code == 'profile_not_found') {
        state = AuthState(
          status: AuthStatus.pendingProfile,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          infoMessage: 'Your account profile is incomplete. Please enter your details below to continue.',
        );
        return false;
      }

      if (res.code == 'account_rejected') {
        state = AuthState(
          status: AuthStatus.rejected,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          errorMessage: res.message,
        );
        return false;
      }

      if (res.code == 'account_disabled' || res.code == 'account_suspended') {
        state = AuthState(
          status: AuthStatus.disabled,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          errorMessage: res.message,
        );
        return false;
      }

      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        isBusy: false,
        baseUrl: baseUrl,
        errorMessage: res.message,
      );
      return false;
    } finally {
      _suppressListener = false;
    }
  }

  /// Backward-compatible alias for any callers invoking `login`.
  Future<bool> login(String email, String password) => signIn(email, password);

  Future<bool> startRegistration({
    required String fullName,
    required String phoneE164,
    required String email,
    required String password,
  }) async {
    if (state.isBusy) return false;
    _suppressListener = true;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    try {
      final res = await _authRepository.createFirebaseUserAndInitProfile(
        fullName: fullName,
        phoneE164: phoneE164,
        email: email,
        password: password,
      );
      final baseUrl = await TokenStorage.getBaseUrl();

      if (res.success && res.data != null) {
        final data = res.data!;
        state = AuthState(
          status: AuthStatus.pendingEmailVerification,
          user: data.user,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          pendingPhone: phoneE164,
          emailVerified: data.emailVerified,
          phoneVerified: data.phoneVerified,
          emailServiceConfigured: data.emailServiceConfigured,
          resendCooldownSeconds: data.resendCooldownSeconds,
          infoMessage: res.message,
        );
        return true;
      }

      if ((res.code == 'email_service_not_configured' ||
              res.code == 'email_delivery_failed') &&
          res.data != null) {
        state = AuthState(
          status: AuthStatus.pendingEmailVerification,
          user: res.data!.user,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          pendingPhone: phoneE164,
          emailVerified: res.data!.emailVerified,
          phoneVerified: res.data!.phoneVerified,
          emailServiceConfigured: res.data!.emailServiceConfigured,
          errorMessage: res.message,
        );
        return false;
      }

      // If Firebase user was created but backend init failed (e.g. duplicate phone or offline),
      // keep user in pendingProfile ONLY if Firebase session actually exists.
      if (_authRepository.currentFirebaseUser != null && res.statusCode != null) {
        state = AuthState(
          status: AuthStatus.pendingProfile,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          pendingPhone: phoneE164,
          errorMessage: res.message,
        );
      } else {
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          isBusy: false,
          baseUrl: baseUrl,
          errorMessage: res.message,
        );
      }
      return false;
    } finally {
      _suppressListener = false;
    }
  }

  Future<bool> completePendingProfile({
    required String fullName,
    required String phoneE164,
  }) async {
    if (state.isBusy) return false;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    final email = _authRepository.currentFirebaseUser?.email ?? state.pendingEmail ?? '';
    final res = await _authRepository.initBackendProfile(
      payload: RegisterInitPayload(
        fullName: fullName,
        phoneE164: phoneE164,
        email: email,
      ),
    );
    final baseUrl = await TokenStorage.getBaseUrl();

    if (res.success && res.data != null) {
      state = AuthState(
        status: res.data!.emailVerified
            ? AuthStatus.pendingPhoneVerification
            : AuthStatus.pendingEmailVerification,
        user: res.data!.user,
        baseUrl: baseUrl,
        pendingEmail: email,
        pendingPhone: phoneE164,
        emailVerified: res.data!.emailVerified,
        phoneVerified: res.data!.phoneVerified,
        emailServiceConfigured: res.data!.emailServiceConfigured,
        resendCooldownSeconds: res.data!.resendCooldownSeconds,
        infoMessage: res.message,
      );
      return true;
    }

    if ((res.code == 'email_service_not_configured' ||
            res.code == 'email_delivery_failed') &&
        res.data != null) {
      state = AuthState(
        status: AuthStatus.pendingEmailVerification,
        user: res.data!.user,
        baseUrl: baseUrl,
        pendingEmail: email,
        pendingPhone: phoneE164,
        emailVerified: res.data!.emailVerified,
        phoneVerified: res.data!.phoneVerified,
        emailServiceConfigured: res.data!.emailServiceConfigured,
        errorMessage: res.message,
      );
      return false;
    }

    state = state.copyWith(isBusy: false, errorMessage: res.message);
    return false;
  }

  Future<bool> verifyEmailOtp(String otp) async {
    if (state.isBusy) return false;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    final res = await _authRepository.verifyEmailOtp(otp);
    if (res.success && res.data != null) {
      final data = res.data!;
      if (data.activated && data.user != null) {
        state = state.copyWith(
          status: AuthStatus.authenticated,
          user: data.user,
          emailVerified: true,
          phoneVerified: true,
          isBusy: false,
          infoMessage: res.message,
        );
      } else {
        state = state.copyWith(
          status: AuthStatus.pendingPhoneVerification,
          user: data.user ?? state.user,
          emailVerified: true,
          phoneVerified: data.phoneVerified,
          isBusy: false,
          infoMessage: res.message,
        );
      }
      return true;
    }

    state = state.copyWith(isBusy: false, errorMessage: res.message);
    return false;
  }

  Future<bool> resendEmailOtp() async {
    if (state.isBusy) return false;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    final res = await _authRepository.resendEmailOtp();
    if (res.success && res.data != null) {
      state = state.copyWith(
        isBusy: false,
        emailServiceConfigured: true,
        resendCooldownSeconds: res.data!.resendCooldownSeconds,
        infoMessage: res.message,
      );
      return true;
    }

    state = state.copyWith(
      isBusy: false,
      emailServiceConfigured: res.code != 'email_service_not_configured',
      resendCooldownSeconds: res.data?.retryAfterSeconds ?? state.resendCooldownSeconds,
      errorMessage: res.message,
    );
    return false;
  }

  Future<bool> verifyAndLinkPhoneCredential(
    PhoneAuthCredential credential, {
    String? phoneE164,
  }) async {
    if (state.isBusy) return false;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    final linkRes = await _authRepository.firebaseAuth.linkPhoneCredential(credential);
    if (!linkRes.success) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: linkRes.errorMessage ?? 'Phone verification failed.',
      );
      return false;
    }

    final syncRes = await _authRepository.syncVerifiedPhone(phoneE164: phoneE164);
    if (syncRes.success && syncRes.data != null) {
      final data = syncRes.data!;
      if (data.activated && data.user != null) {
        state = state.copyWith(
          status: AuthStatus.authenticated,
          user: data.user,
          emailVerified: true,
          phoneVerified: true,
          isBusy: false,
          pendingPhone: data.user!.phone,
          infoMessage: syncRes.message,
        );
      } else {
        state = state.copyWith(
          status: data.emailVerified
              ? AuthStatus.authenticated
              : AuthStatus.pendingEmailVerification,
          user: data.user ?? state.user,
          phoneVerified: true,
          emailVerified: data.emailVerified,
          isBusy: false,
          pendingPhone: phoneE164 ?? state.pendingPhone,
          infoMessage: syncRes.message,
        );
      }
      return true;
    }

    state = state.copyWith(isBusy: false, errorMessage: syncRes.message);
    return false;
  }

  Future<({bool success, String message})> sendPasswordReset(String email) async {
    final res = await _authRepository.sendPasswordReset(email);
    if (res.success) {
      return (
        success: true,
        message: 'If an account matches that email, a password reset link has been sent.',
      );
    }
    return (
      success: false,
      message: res.errorMessage ?? 'Unable to send password reset email.',
    );
  }

  Future<bool> completeMandatoryPasswordChange({
    required String newPassword,
    String? currentPassword,
  }) async {
    if (state.isBusy) return false;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    final fbRes = await _authRepository.firebaseAuth.updatePassword(
      newPassword: newPassword,
      currentPassword: currentPassword,
    );
    if (!fbRes.success) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: fbRes.errorMessage ?? 'Failed to update password.',
      );
      return false;
    }

    final confirmRes = await _authRepository.confirmPasswordChanged();
    if (confirmRes.success && confirmRes.data != null) {
      final updatedUser = confirmRes.data!;
      state = AuthState(
        status: AuthStatus.authenticated,
        user: updatedUser,
        baseUrl: state.baseUrl,
        pendingEmail: updatedUser.email,
        pendingPhone: updatedUser.phone,
        emailVerified: updatedUser.emailVerified,
        phoneVerified: updatedUser.phoneVerified,
      );
      return true;
    }

    state = state.copyWith(
      isBusy: false,
      errorMessage: confirmRes.message.isNotEmpty
          ? confirmRes.message
          : 'Password updated in Firebase, but could not confirm with server. Please retry.',
    );
    return false;
  }

  void clearMessages() {
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  Future<void> updateBaseUrl(String newUrl) async {
    await TokenStorage.saveBaseUrl(newUrl);
    state = state.copyWith(baseUrl: newUrl);
  }

  Future<void> logout() async {
    _suppressListener = true;
    try {
      await _authRepository.logout();
      final baseUrl = await TokenStorage.getBaseUrl();
      state = AuthState(
        status: AuthStatus.unauthenticated,
        baseUrl: baseUrl,
      );
    } finally {
      _suppressListener = false;
    }
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository();
});

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return AuthNotifier(repository);
});
