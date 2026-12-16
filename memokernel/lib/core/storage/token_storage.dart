import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class TokenStorage {
  Future<String?> getToken();
  Future<void> saveToken(String token);
  Future<void> clearToken();
  Future<bool> isDarkMode();
  Future<void> setDarkMode(bool isDark);
}

class TokenStorageImpl implements TokenStorage {
  static const String _jwtKey = 'memokernel_jwt_token';
  static const String _themeKey = 'memokernel_dark_mode';

  final FlutterSecureStorage _secureStorage;
  final SharedPreferences _prefs;

  TokenStorageImpl(this._secureStorage, this._prefs);

  @override
  Future<String?> getToken() async {
    try {
      return await _secureStorage.read(key: _jwtKey);
    } catch (_) {
      return _prefs.getString(_jwtKey);
    }
  }

  @override
  Future<void> saveToken(String token) async {
    try {
      await _secureStorage.write(key: _jwtKey, value: token);
    } catch (_) {
      await _prefs.setString(_jwtKey, token);
    }
  }

  @override
  Future<void> clearToken() async {
    try {
      await _secureStorage.delete(key: _jwtKey);
    } catch (_) {
      await _prefs.remove(_jwtKey);
    }
  }

  @override
  Future<bool> isDarkMode() async {
    return _prefs.getBool(_themeKey) ?? false;
  }

  @override
  Future<void> setDarkMode(bool isDark) async {
    await _prefs.setBool(_themeKey, isDark);
  }
}
