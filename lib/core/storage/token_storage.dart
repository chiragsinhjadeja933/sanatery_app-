import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_endpoints.dart';

abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _FlutterSecureKeyValueStore implements SecureKeyValueStore {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Stores sensitive authentication tokens and cached profile metadata in
/// platform-encrypted secure storage, while keeping non-sensitive server URL
/// preferences in SharedPreferences. Never stores passwords.
class TokenStorage {
  static const String _keyIdToken = 'firebase_id_token';
  static const String _keyUserData = 'user_data';
  static const String _keyBaseUrl = 'custom_base_url';

  static SecureKeyValueStore _secureStore = _FlutterSecureKeyValueStore();

  @visibleForTesting
  static void configureForTesting({required SecureKeyValueStore secureStore}) {
    _secureStore = secureStore;
  }

  @visibleForTesting
  static void resetForTesting() {
    _secureStore = _FlutterSecureKeyValueStore();
  }

  static Future<String?> _safeReadSecure(String key) async {
    try {
      return await _secureStore.read(key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _safeWriteSecure(String key, String value) async {
    try {
      await _secureStore.write(key, value);
    } catch (_) {
      // Fail closed without crashing or falling back to plaintext SharedPreferences.
    }
  }

  static Future<void> _safeDeleteSecure(String key) async {
    try {
      await _secureStore.delete(key);
    } catch (_) {
      // Ignore unavailable keystore during cleanup.
    }
  }

  static Future<void> _removeLegacyPlaintextKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyAccessToken);
      await prefs.remove(_keyRefreshToken);
      await prefs.remove(_keyUserData);
    } catch (_) {}
  }

  // Tokens (stored exclusively in platform-backed secure storage)
  static Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _safeWriteSecure(_keyAccessToken, accessToken);
    await _safeWriteSecure(_keyRefreshToken, refreshToken);
    await _removeLegacyPlaintextKeys();
  }

  static Future<String?> getAccessToken() async {
    final token = await _safeReadSecure(_keyAccessToken);
    if (token == null || token.isEmpty) return null;
    return token;
  }

  static Future<String?> getRefreshToken() async {
    final token = await _safeReadSecure(_keyRefreshToken);
    if (token == null || token.isEmpty) return null;
    return token;
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  // Firebase ID Token (secure encrypted storage)
  static Future<void> saveIdToken(String idToken) async {
    await _secureStorage.write(key: _keyIdToken, value: idToken);
  }

  static Future<String?> getIdToken() async {
    return _secureStorage.read(key: _keyIdToken);
  }

  static Future<bool> hasToken() async {
    final token = await getIdToken();
    return token != null && token.isNotEmpty;
  }

  // User Profile (stored in secure storage to avoid exposing operator role/metadata in plaintext prefs)
  static Future<void> saveUser(Map<String, dynamic> userMap) async {
    await _safeWriteSecure(_keyUserData, jsonEncode(userMap));
  }

  static Future<Map<String, dynamic>?> getUser() async {
    final userStr = await _safeReadSecure(_keyUserData);
    if (userStr == null || userStr.isEmpty) return null;
    try {
      final decoded = jsonDecode(userStr);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      await _safeDeleteSecure(_keyUserData);
      return null;
    } catch (_) {
      await _safeDeleteSecure(_keyUserData);
  // Backward-compatible aliases used by existing code if referenced
  static Future<String?> getAccessToken() => getIdToken();

  // Cached User Profile (secure encrypted storage)
  static Future<void> saveUser(Map<String, dynamic> userMap) async {
    await _secureStorage.write(key: _keyUserData, value: jsonEncode(userMap));
  }

  static Future<Map<String, dynamic>?> getUser() async {
    final userStr = await _secureStorage.read(key: _keyUserData);
    if (userStr == null || userStr.isEmpty) return null;
    try {
      return jsonDecode(userStr) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // Custom Base URL (non-sensitive configuration kept in SharedPreferences)
  // Non-sensitive API Base URL
  static Future<void> saveBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, url);
  }

  static Future<String> getBaseUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_keyBaseUrl) ?? ApiEndpoints.defaultBaseUrl;
    } catch (_) {
      return ApiEndpoints.defaultBaseUrl;
    }
  }

  // Clear session on logout while retaining non-sensitive server URL and offline queue
  static Future<void> clearAll() async {
    await _safeDeleteSecure(_keyAccessToken);
    await _safeDeleteSecure(_keyRefreshToken);
    await _safeDeleteSecure(_keyUserData);
    await _removeLegacyPlaintextKeys();
  // Clear all sensitive session data on logout (retains Base URL)
  static Future<void> clearAll() async {
    await _secureStorage.delete(key: _keyIdToken);
    await _secureStorage.delete(key: _keyUserData);
  }
}
