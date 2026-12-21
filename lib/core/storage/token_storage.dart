import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_endpoints.dart';

/// Stores sensitive authentication tokens and cached profile metadata in
/// platform-encrypted secure storage, while keeping non-sensitive server URL
/// preferences in SharedPreferences. Never stores passwords.
class TokenStorage {
  static const String _keyIdToken = 'firebase_id_token';
  static const String _keyUserData = 'user_data';
  static const String _keyBaseUrl = 'custom_base_url';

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

  // Non-sensitive API Base URL
  static Future<void> saveBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, url);
  }

  static Future<String> getBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyBaseUrl) ?? ApiEndpoints.defaultBaseUrl;
  }

  // Clear all sensitive session data on logout (retains Base URL)
  static Future<void> clearAll() async {
    await _secureStorage.delete(key: _keyIdToken);
    await _secureStorage.delete(key: _keyUserData);
  }
}
