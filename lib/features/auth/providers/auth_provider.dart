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
  pendingApproval,
  rejected,
  disabled,
  mustChangePassword,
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
  final bool isBusy;

  AuthState({
    required this.status,
    this.user,
    this.errorMessage,
    this.infoMessage,
    required this.baseUrl,
    this.pendingEmail,
    this.pendingPhone,
    this.isBusy = false,
  });

  factory AuthState.initial() {
    return AuthState(status: AuthStatus.initial, baseUrl: '');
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
    bool? isBusy,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      baseUrl: baseUrl ?? this.baseUrl,
      pendingEmail: pendingEmail ?? this.pendingEmail,
      pendingPhone: pendingPhone ?? this.pendingPhone,
      isBusy: isBusy ?? this.isBusy,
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
    _authSubscription = _authRepository.firebaseAuth.authStateChanges().listen((
      fbUser,
    ) {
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
      state = AuthState(status: AuthStatus.unauthenticated, baseUrl: baseUrl);
      return;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    final statusRes = await _authRepository.fetchSessionStatus();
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

    _applyStatusResult(
      statusRes.data!,
      baseUrl: baseUrl,
      fallbackEmail: fbUser.email,
    );
  }

  void _applyStatusResult(
    AuthStatusResult res, {
    required String baseUrl,
    String? fallbackEmail,
    String? infoMessage,
  }) {
    final user = res.user;
    final normalizedStatus = res.status.toUpperCase();

    if (normalizedStatus == 'MISSING_PROFILE') {
      state = AuthState(
        status: AuthStatus.pendingProfile,
        baseUrl: baseUrl,
        pendingEmail: fallbackEmail ?? res.email,
        infoMessage:
            infoMessage ??
            'Complete your profile details to submit your registration for manager approval.',
      );
      return;
    }

    if (normalizedStatus == 'DISABLED' ||
        (normalizedStatus == 'ACTIVE' && !(user?.isActive ?? res.isActive))) {
      state = AuthState(
        status: AuthStatus.disabled,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user?.email ?? fallbackEmail,
        errorMessage:
            'Your account has been disabled. Please contact your administrator.',
      );
      return;
    }

    if (normalizedStatus == 'REJECTED') {
      state = AuthState(
        status: AuthStatus.rejected,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user?.email ?? fallbackEmail,
        errorMessage:
            'Your registration request was not approved. Please contact your manager or administrator for support.',
      );
      return;
    }

    if (normalizedStatus == 'PENDING_APPROVAL' ||
        normalizedStatus == 'PENDING_VERIFICATION') {
      state = AuthState(
        status: AuthStatus.pendingApproval,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user?.email ?? fallbackEmail,
        pendingPhone: user?.phone,
        infoMessage:
            infoMessage ??
            'Your registration has been received and is awaiting manager approval.',
      );
      return;
    }

    if (user != null && (user.mustChangePassword || res.mustChangePassword)) {
      state = AuthState(
        status: AuthStatus.mustChangePassword,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user.email,
        pendingPhone: user.phone,
        infoMessage:
            'For security reasons, you must change your temporary password before accessing the workspace.',
      );
      return;
    }

    if (user != null && user.isOperational) {
      TokenStorage.saveUser(user.toJson());
      state = AuthState(
        status: AuthStatus.authenticated,
        user: user,
        baseUrl: baseUrl,
        pendingEmail: user.email,
        pendingPhone: user.phone,
      );
      return;
    }

    state = AuthState(
      status: AuthStatus.unauthenticated,
      baseUrl: baseUrl,
      errorMessage: 'Unable to determine account access status.',
    );
  }

  Future<bool> signIn(String email, String password) async {
    if (state.isBusy) return false;
    _suppressListener = true;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    try {
      final res = await _authRepository.signInWithEmail(
        email: email,
        password: password,
      );
      final baseUrl = await TokenStorage.getBaseUrl();

      if (res.success && res.data != null) {
        final user = res.data!;
        if (user.mustChangePassword) {
          state = AuthState(
            status: AuthStatus.mustChangePassword,
            user: user,
            baseUrl: baseUrl,
            pendingEmail: user.email,
            pendingPhone: user.phone,
            infoMessage:
                'Welcome! Please set a new personal password to activate your workspace.',
          );
          return true;
        }
        state = AuthState(
          status: AuthStatus.authenticated,
          user: user,
          baseUrl: baseUrl,
          pendingEmail: user.email,
          pendingPhone: user.phone,
        );
        return true;
      }

      if (res.code == 'account_pending_approval' ||
          res.code == 'account_pending_verification') {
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

      if (res.code == 'account_rejected') {
        state = AuthState(
          status: AuthStatus.rejected,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          errorMessage: res.message,
        );
        return false;
      }

      if (res.code == 'profile_not_found') {
        state = AuthState(
          status: AuthStatus.pendingProfile,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          infoMessage:
              'Your profile details are incomplete. Please enter them to request manager approval.',
        );
        return false;
      }

      if (res.code == 'account_disabled') {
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
          status: AuthStatus.pendingApproval,
          user: data.user,
          baseUrl: baseUrl,
          pendingEmail: email.trim().toLowerCase(),
          pendingPhone: phoneE164,
          infoMessage: res.message,
        );
        return true;
      }

      if (_authRepository.currentFirebaseUser != null &&
          res.statusCode != null) {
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

    final email =
        _authRepository.currentFirebaseUser?.email ?? state.pendingEmail ?? '';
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
        status: AuthStatus.pendingApproval,
        user: res.data!.user,
        baseUrl: baseUrl,
        pendingEmail: email,
        pendingPhone: phoneE164,
        infoMessage: res.message,
      );
      return true;
    }

    state = state.copyWith(isBusy: false, errorMessage: res.message);
    return false;
  }

  Future<bool> completeMandatoryPasswordChange({
    required String newPassword,
    String? currentPassword,
  }) async {
    if (state.isBusy) return false;
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);

    final res = await _authRepository.updatePasswordAndConfirm(
      newPassword: newPassword,
      currentPassword: currentPassword,
    );
    final baseUrl = await TokenStorage.getBaseUrl();

    if (res.success && res.data != null) {
      state = AuthState(
        status: AuthStatus.authenticated,
        user: res.data,
        baseUrl: baseUrl,
        pendingEmail: res.data!.email,
        pendingPhone: res.data!.phone,
        infoMessage: res.message,
      );
      return true;
    }

    state = state.copyWith(
      isBusy: false,
      errorMessage: res.message.isNotEmpty
          ? res.message
          : 'Unable to update password right now.',
    );
    return false;
  }

  Future<({bool success, String message})> sendPasswordReset(
    String email,
  ) async {
    final res = await _authRepository.sendPasswordReset(email);
    if (res.success) {
      return (
        success: true,
        message:
            'If an account exists for $email, a password reset link has been sent.',
      );
    }
    return (
      success: false,
      message: res.errorMessage ?? 'Unable to send password reset email.',
    );
  }

  Future<void> updateBaseUrl(String newUrl) async {
    await TokenStorage.saveBaseUrl(newUrl);
    state = state.copyWith(baseUrl: newUrl);
  }

  void clearMessages() {
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  Future<void> logout() async {
    _suppressListener = true;
    try {
      await _authRepository.logout();
      state = AuthState(
        status: AuthStatus.unauthenticated,
        baseUrl: state.baseUrl,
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
  final repo = ref.watch(authRepositoryProvider);
  return AuthNotifier(repo);
});
