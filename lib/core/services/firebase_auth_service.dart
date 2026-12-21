import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

class FirebaseAuthResult {
  final bool success;
  final User? user;
  final String? idToken;
  final String? errorMessage;
  final String? errorCode;

  const FirebaseAuthResult({
    required this.success,
    this.user,
    this.idToken,
    this.errorMessage,
    this.errorCode,
  });
}

/// Thin wrapper over FirebaseAuth handling identity operations, phone credential
/// linking, token retrieval, and user-friendly error mapping.
class FirebaseAuthService {
  FirebaseAuth? get _authOrNull {
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAuth.instance;
  }

  User? get currentUser => _authOrNull?.currentUser;

  Stream<User?> authStateChanges() {
    final auth = _authOrNull;
    if (auth == null) return const Stream<User?>.empty();
    return auth.authStateChanges();
  }

  Future<String?> getIdToken({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return null;
    try {
      return await user.getIdToken(forceRefresh);
    } on FirebaseAuthException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> reloadCurrentUser() async {
    final user = currentUser;
    if (user == null) return;
    try {
      await user.reload();
    } catch (_) {
      // Caller handles stale state gracefully
    }
  }

  Future<FirebaseAuthResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final auth = _authOrNull;
    if (auth == null) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage: 'Authentication service is not initialized.',
        errorCode: 'firebase-not-initialized',
      );
    }

    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      final user = credential.user;
      final token = await user?.getIdToken(true);
      if (user == null || token == null || token.isEmpty) {
        return const FirebaseAuthResult(
          success: false,
          errorMessage:
              'Unable to retrieve authentication session. Please try again.',
        );
      }
      return FirebaseAuthResult(success: true, user: user, idToken: token);
    } on FirebaseAuthException catch (e) {
      return FirebaseAuthResult(
        success: false,
        errorMessage: mapFirebaseError(e),
        errorCode: e.code,
      );
    } catch (_) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage:
            'Unable to sign in right now. Please check your connection and try again.',
      );
    }
  }

  Future<FirebaseAuthResult> createUserWithEmail({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final auth = _authOrNull;
    if (auth == null) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage: 'Authentication service is not initialized.',
        errorCode: 'firebase-not-initialized',
      );
    }

    try {
      final credential = await auth.createUserWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      final user = credential.user;
      if (user != null && fullName.trim().isNotEmpty) {
        try {
          await user.updateDisplayName(fullName.trim());
        } catch (_) {
          // Non-fatal metadata update
        }
      }
      final token = await user?.getIdToken(true);
      if (user == null || token == null || token.isEmpty) {
        return const FirebaseAuthResult(
          success: false,
          errorMessage:
              'Account creation could not be completed. Please try again.',
        );
      }
      return FirebaseAuthResult(success: true, user: user, idToken: token);
    } on FirebaseAuthException catch (e) {
      return FirebaseAuthResult(
        success: false,
        errorMessage: mapFirebaseError(e),
        errorCode: e.code,
      );
    } catch (_) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage:
            'Unable to create your account right now. Please try again.',
      );
    }
  }

  Future<FirebaseAuthResult> sendPasswordResetEmail(String email) async {
    final auth = _authOrNull;
    if (auth == null) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage: 'Authentication service is not initialized.',
      );
    }

    try {
      await auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
      return const FirebaseAuthResult(success: true);
    } on FirebaseAuthException catch (e) {
      // Avoid disclosing whether an email exists in Firebase
      if (e.code == 'user-not-found') {
        return const FirebaseAuthResult(success: true);
      }
      return FirebaseAuthResult(
        success: false,
        errorMessage: mapFirebaseError(e),
        errorCode: e.code,
      );
    } catch (_) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage: 'Unable to process password reset request right now.',
      );
    }
  }

  Future<void> verifyPhoneNumber({
    required String phoneNumberE164,
    int? forceResendingToken,
    Duration timeout = const Duration(seconds: 60),
    required void Function(PhoneAuthCredential credential)
    onVerificationCompleted,
    required void Function(String message, String code) onVerificationFailed,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String verificationId) onCodeAutoRetrievalTimeout,
  }) async {
    final auth = _authOrNull;
    if (auth == null) {
      onVerificationFailed(
        'Authentication service is not initialized.',
        'firebase-not-initialized',
      );
      return;
    }

    try {
      await auth.verifyPhoneNumber(
        phoneNumber: phoneNumberE164,
        forceResendingToken: forceResendingToken,
        timeout: timeout,
        verificationCompleted: onVerificationCompleted,
        verificationFailed: (FirebaseAuthException e) {
          onVerificationFailed(mapFirebaseError(e), e.code);
        },
        codeSent: onCodeSent,
        codeAutoRetrievalTimeout: onCodeAutoRetrievalTimeout,
      );
    } on FirebaseAuthException catch (e) {
      onVerificationFailed(mapFirebaseError(e), e.code);
    } catch (_) {
      onVerificationFailed(
        'Unable to send SMS OTP right now. Please try again.',
        'unknown',
      );
    }
  }

  /// Links a verified PhoneAuthCredential to the EXISTING signed-in Firebase account.
  /// Never creates a separate Firebase account.
  Future<FirebaseAuthResult> linkPhoneCredential(
    PhoneAuthCredential credential,
  ) async {
    final user = currentUser;
    if (user == null) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage:
            'Your session expired. Please sign in again to verify your phone number.',
        errorCode: 'no-current-user',
      );
    }

    try {
      final result = await user.linkWithCredential(credential);
      final updatedUser = result.user ?? currentUser;
      final token = await updatedUser?.getIdToken(true);
      if (updatedUser == null || token == null || token.isEmpty) {
        return const FirebaseAuthResult(
          success: false,
          errorMessage:
              'Phone verified, but session refresh failed. Please try again.',
        );
      }
      return FirebaseAuthResult(
        success: true,
        user: updatedUser,
        idToken: token,
      );
    } on FirebaseAuthException catch (e) {
      // If the same user already has this phone provider linked, refresh token and proceed
      if (e.code == 'provider-already-linked' &&
          user.phoneNumber != null &&
          user.phoneNumber!.isNotEmpty) {
        final token = await user.getIdToken(true);
        return FirebaseAuthResult(success: true, user: user, idToken: token);
      }
      return FirebaseAuthResult(
        success: false,
        errorMessage: mapFirebaseError(e),
        errorCode: e.code,
      );
    } catch (_) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage:
            'Unable to link your phone number right now. Please try again.',
      );
    }
  }

  Future<FirebaseAuthResult> updatePassword({
    required String newPassword,
    String? currentPassword,
  }) async {
    final user = currentUser;
    if (user == null) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage:
            'Your session expired. Please sign in again to change your password.',
        errorCode: 'no-current-user',
      );
    }

    try {
      await user.updatePassword(newPassword);
      final token = await user.getIdToken(true);
      return FirebaseAuthResult(success: true, user: user, idToken: token);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login' &&
          currentPassword != null &&
          currentPassword.isNotEmpty &&
          user.email != null) {
        try {
          final cred = EmailAuthProvider.credential(
            email: user.email!,
            password: currentPassword,
          );
          await user.reauthenticateWithCredential(cred);
          await user.updatePassword(newPassword);
          final token = await user.getIdToken(true);
          return FirebaseAuthResult(success: true, user: user, idToken: token);
        } on FirebaseAuthException catch (inner) {
          return FirebaseAuthResult(
            success: false,
            errorMessage: mapFirebaseError(inner),
            errorCode: inner.code,
          );
        }
      }
      return FirebaseAuthResult(
        success: false,
        errorMessage: mapFirebaseError(e),
        errorCode: e.code,
      );
    } catch (_) {
      return const FirebaseAuthResult(
        success: false,
        errorMessage: 'Unable to update password right now. Please try again.',
      );
    }
  }

  Future<void> signOut() async {
    final auth = _authOrNull;
    if (auth == null) return;
    try {
      await auth.signOut();
    } catch (_) {
      // Local storage is always cleared by caller
    }
  }

  static String mapFirebaseError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact your administrator.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email address or password.';
      case 'email-already-in-use':
        return 'An account with this email address already exists. Try signing in instead.';
      case 'weak-password':
        return 'Password is too weak. Use at least 8 characters with letters, numbers, and symbols.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a few minutes before trying again.';
      case 'network-request-failed':
        return 'No internet connection. Please check your network and try again.';
      case 'invalid-phone-number':
        return 'Please enter a valid phone number in international format (e.g., +919876543210).';
      case 'invalid-verification-code':
        return 'Incorrect SMS OTP code. Please check the message and try again.';
      case 'invalid-verification-id':
      case 'session-expired':
        return 'The SMS verification code has expired. Please request a new OTP.';
      case 'credential-already-in-use':
      case 'phone-number-already-exists':
        return 'This phone number is already linked to another account.';
      case 'provider-already-linked':
        return 'A phone number is already verified on this account.';
      case 'quota-exceeded':
        return 'SMS verification limit reached temporarily. Please try again later.';
      case 'captcha-check-failed':
      case 'missing-client-identifier':
      case 'app-not-authorized':
        return 'Phone verification could not complete security verification. Ensure the app is properly configured in Firebase.';
      case 'operation-not-allowed':
        return 'Phone/sign-in is blocked by Firebase. Ensure the provider is enabled in Authentication → Sign-in method; on the free Spark plan, real SMS requires upgrading to Blaze or adding a test phone number.';
      case 'billing-not-enabled':
        return 'Real SMS OTP requires the Firebase Blaze plan. For free testing, add a test phone number in Firebase Console.';
      case 'requires-recent-login':
        return 'Please sign in again before completing this verification.';
      default:
        return 'Authentication failed. Please try again.';
    }
  }
}
