import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanatery_app/app.dart';
import 'package:sanatery_app/core/network/api_response.dart';
import 'package:sanatery_app/core/utils/validators.dart';
import 'package:sanatery_app/features/auth/models/auth_models.dart';
import 'package:sanatery_app/features/auth/models/user_model.dart';
import 'package:sanatery_app/features/auth/providers/auth_provider.dart';
import 'package:sanatery_app/features/auth/repositories/auth_repository.dart';
import 'package:sanatery_app/features/auth/views/account_disabled_screen.dart';
import 'package:sanatery_app/features/auth/views/email_otp_screen.dart';
import 'package:sanatery_app/features/auth/views/login_screen.dart';
import 'package:sanatery_app/features/auth/views/phone_otp_screen.dart';
import 'package:sanatery_app/features/auth/views/register_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(AuthState initialState) : super(_NoOpAuthRepository()) {
    state = initialState;
  }

  @override
  Future<void> checkAuth() async {}

  @override
  Future<bool> signIn(String email, String password) async {
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      isBusy: false,
      errorMessage: 'Incorrect email address or password.',
    );
    return false;
  }
}

class _NoOpAuthRepository extends AuthRepository {
  @override
  Future<ApiResponse<AuthStatusResult>> fetchAuthStatus({String? idToken}) async {
    return ApiResponse.error('No session', statusCode: 401);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Auth Validators Tests', () {
    test('Full name validation trims and enforces bounds', () {
      expect(Validators.fullNameField('   '), isNotNull);
      expect(Validators.fullNameField('A'), isNotNull);
      expect(Validators.fullNameField('  Chirag Jadeja  '), isNull);
    });

    test('Email validation and normalization', () {
      expect(Validators.emailField(''), isNotNull);
      expect(Validators.emailField('not-an-email'), isNotNull);
      expect(Validators.emailField('  User@Sanatery.COM '), isNull);
      expect(Validators.normalizeEmail('  User@Sanatery.COM '), 'user@sanatery.com');
    });

    test('Password complexity and confirmation validation', () {
      expect(Validators.passwordField('short'), isNotNull);
      expect(Validators.passwordField('lowercase1!'), isNotNull);
      expect(Validators.passwordField('UPPERCASE1!'), isNotNull);
      expect(Validators.passwordField('NoDigitsHere!'), isNotNull);
      expect(Validators.passwordField('NoSymbol123'), isNotNull);
      expect(Validators.passwordField('Strong@123'), isNull);

      expect(Validators.confirmPasswordField('Wrong@123', 'Strong@123'), isNotNull);
      expect(Validators.confirmPasswordField('Strong@123', 'Strong@123'), isNull);
    });

    test('Phone E.164 normalization defaults to India (+91)', () {
      expect(Validators.normalizePhoneToE164('9876543210'), '+919876543210');
      expect(Validators.normalizePhoneToE164('09876543210'), '+919876543210');
      expect(Validators.normalizePhoneToE164('+1 415 555 2671'), '+14155552671');
      expect(Validators.phoneE164Field('9876543210'), isNull);
      expect(Validators.phoneE164Field('12345'), isNotNull);
    });

    test('OTP validation requires exactly 6 numeric digits', () {
      expect(Validators.otpField(''), isNotNull);
      expect(Validators.otpField('12345'), isNotNull);
      expect(Validators.otpField('12ab56'), isNotNull);
      expect(Validators.otpField('123456'), isNull);
    });
  });

  group('UserModel Extended Auth Fields Tests', () {
    test('Parses Firebase UID, verification flags, and account status', () {
      final user = UserModel.fromJson({
        'id': 42,
        'firebase_uid': 'fb-uid-42',
        'username': 'rajesh',
        'email': 'rajesh@sanatery.com',
        'full_name': 'Rajesh Patel',
        'role': 'SUPERVISOR',
        'phone': '+919876543210',
        'email_verified': true,
        'phone_verified': false,
        'account_status': 'PENDING_VERIFICATION',
        'is_active': false,
      });
      expect(user.firebaseUid, 'fb-uid-42');
      expect(user.fullName, 'Rajesh Patel');
      expect(user.emailVerified, true);
      expect(user.phoneVerified, false);
      expect(user.accountStatus, AccountStatus.pendingVerification);
      expect(user.isOperational, false);
      expect(user.isFullyVerified, false);
      expect(user.isAdmin, false);
    });
  });

  group('Authentication UI & State Routing Tests', () {
    Widget wrapWithState(AuthState state, Widget child) {
      return ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => _FakeAuthNotifier(state)),
        ],
        child: MaterialApp(home: child),
      );
    }

    testWidgets('LoginScreen validates empty fields and shows login failure banner', (tester) async {
      await tester.pumpWidget(
        wrapWithState(
          AuthState(status: AuthStatus.unauthenticated, baseUrl: 'http://127.0.0.1:8000/api/'),
          const LoginScreen(),
        ),
      );

      final signInBtn = find.widgetWithText(ElevatedButton, 'Sign In');
      await tester.ensureVisible(signInBtn);
      await tester.tap(signInBtn);
      await tester.pump();
      expect(find.text('Email address is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(0), 'user@sanatery.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'Wrong@123');
      await tester.ensureVisible(signInBtn);
      await tester.tap(signInBtn);
      await tester.pumpAndSettle();
      expect(find.text('Incorrect email address or password.'), findsOneWidget);
    });

    testWidgets('RegisterScreen validates required inputs, password mismatch, and hides role picker', (tester) async {
      await tester.pumpWidget(
        wrapWithState(
          AuthState(status: AuthStatus.unauthenticated, baseUrl: 'http://127.0.0.1:8000/api/'),
          const RegisterScreen(),
        ),
      );

      expect(find.text('Administrator'), findsNothing);
      expect(find.text('Factory Manager'), findsNothing);

      final btn = find.widgetWithText(ElevatedButton, 'Continue to Verification');
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pump();
      expect(find.text('Full name is required'), findsOneWidget);
      expect(find.text('Phone number is required'), findsOneWidget);
      expect(find.text('Email address is required'), findsOneWidget);
    });

    testWidgets('SanitaryApp routes pending email state to EmailOtpScreen', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.pendingEmailVerification,
                  baseUrl: 'http://127.0.0.1:8000/api/',
                  pendingEmail: 'new@sanatery.com',
                  emailServiceConfigured: false,
                ),
              ),
            ),
          ],
          child: const SanitaryApp(),
        ),
      );
      expect(find.byType(EmailOtpScreen), findsOneWidget);
      expect(find.textContaining('SMTP'), findsOneWidget);
    });

    testWidgets('SanitaryApp routes pending phone state to PhoneOtpScreen', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.pendingPhoneVerification,
                  baseUrl: 'http://127.0.0.1:8000/api/',
                  pendingPhone: '+919876543210',
                ),
              ),
            ),
          ],
          child: const SanitaryApp(),
        ),
      );
      expect(find.byType(PhoneOtpScreen), findsOneWidget);
    });

    testWidgets('SanitaryApp routes disabled state to AccountDisabledScreen', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.disabled,
                  baseUrl: 'http://127.0.0.1:8000/api/',
                  pendingEmail: 'blocked@sanatery.com',
                ),
              ),
            ),
          ],
          child: const SanitaryApp(),
        ),
      );
      expect(find.byType(AccountDisabledScreen), findsOneWidget);
    });
  });
}
