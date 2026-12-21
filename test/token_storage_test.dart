import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sanatery_app/core/storage/token_storage.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> data = {};
  bool shouldThrow = false;

  @override
  Future<void> delete(String key) async {
    if (shouldThrow) throw PlatformException(code: 'UNAVAILABLE');
    data.remove(key);
  }

  @override
  Future<String?> read(String key) async {
    if (shouldThrow) throw PlatformException(code: 'UNAVAILABLE');
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (shouldThrow) throw PlatformException(code: 'UNAVAILABLE');
    data[key] = value;
  }
}

void main() {
  group('TokenStorage Security & Resilience Tests', () {
    late _InMemorySecureStore fakeSecureStore;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      fakeSecureStore = _InMemorySecureStore();
      TokenStorage.configureForTesting(secureStore: fakeSecureStore);
    });

    tearDown(() {
      TokenStorage.resetForTesting();
    });

    test(
      'stores tokens and user profile in secure storage, never in SharedPreferences',
      () async {
        await TokenStorage.saveTokens(
          accessToken: 'synthetic-access-token',
          refreshToken: 'synthetic-refresh-token',
        );
        await TokenStorage.saveUser({
          'id': 1,
          'username': 'tester',
          'role': 'ADMIN',
        });
        await TokenStorage.saveBaseUrl('http://127.0.0.1:8000/api/');

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('access_token'), isNull);
        expect(prefs.getString('refresh_token'), isNull);
        expect(prefs.getString('user_data'), isNull);
        expect(
          prefs.getString('custom_base_url'),
          'http://127.0.0.1:8000/api/',
        );

        expect(await TokenStorage.getAccessToken(), 'synthetic-access-token');
        expect(await TokenStorage.getRefreshToken(), 'synthetic-refresh-token');
        expect(await TokenStorage.hasToken(), true);
        final user = await TokenStorage.getUser();
        expect(user?['username'], 'tester');
      },
    );

    test(
      'clearAll removes tokens and legacy SharedPreferences keys while retaining baseUrl',
      () async {
        SharedPreferences.setMockInitialValues({
          'access_token': 'legacy-access',
          'refresh_token': 'legacy-refresh',
          'user_data': '{"username":"legacy"}',
          'custom_base_url': 'http://10.0.2.2:8000/api/',
        });
        await TokenStorage.saveTokens(
          accessToken: 'synthetic-access-token',
          refreshToken: 'synthetic-refresh-token',
        );
        await TokenStorage.saveUser({'id': 2, 'username': 'admin'});

        await TokenStorage.clearAll();

        expect(await TokenStorage.getAccessToken(), isNull);
        expect(await TokenStorage.getRefreshToken(), isNull);
        expect(await TokenStorage.getUser(), isNull);
        expect(await TokenStorage.hasToken(), false);
        expect(await TokenStorage.getBaseUrl(), 'http://10.0.2.2:8000/api/');

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('access_token'), false);
        expect(prefs.containsKey('refresh_token'), false);
        expect(prefs.containsKey('user_data'), false);
      },
    );

    test(
      'handles corrupted user JSON and unavailable secure storage safely',
      () async {
        fakeSecureStore.data['user_data'] = '{corrupted-json';
        expect(await TokenStorage.getUser(), isNull);

        fakeSecureStore.shouldThrow = true;
        expect(await TokenStorage.getAccessToken(), isNull);
        expect(await TokenStorage.getRefreshToken(), isNull);
        expect(await TokenStorage.hasToken(), false);
        await TokenStorage.saveTokens(accessToken: 'x', refreshToken: 'y');
        await TokenStorage.clearAll();
      },
    );
  });
}
