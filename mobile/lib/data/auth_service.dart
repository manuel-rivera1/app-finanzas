import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'api_config.dart';

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

class SessionExpiredException extends AuthException {
  const SessionExpiredException(super.message);
}

class AuthService {
  static const _accessKey = 'financontrol.accessToken';
  static const _refreshKey = 'financontrol.refreshToken';
  static const _emailKey = 'financontrol.email';
  static const _userIdKey = 'financontrol.userId';
  static const _themeKey = 'financontrol.theme';
  static const _displayNameKey = 'financontrol.displayName';
  static const _hapticsKey = 'financontrol.haptics';
  static const _dashboardLayoutKey = 'financontrol.dashboardLayout';

  final FlutterSecureStorage _storage;
  Future<String>? _refreshInFlight;
  AuthService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  Future<String?> get email => _storage.read(key: _emailKey);
  Future<String?> get userId => _storage.read(key: _userIdKey);

  Future<ThemeMode> readThemeMode() async {
    final theme = await _storage.read(key: _themeKey);
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == theme,
      orElse: () => ThemeMode.system,
    );
  }

  Future<String?> readDisplayName() => _storage.read(key: _displayNameKey);

  Future<bool> readHaptics() async =>
      await _storage.read(key: _hapticsKey) != 'disabled';

  Future<void> saveHaptics(bool enabled) => enabled
      ? _storage.delete(key: _hapticsKey)
      : _storage.write(key: _hapticsKey, value: 'disabled');

  Future<String?> readDashboardLayout(String userId) =>
      _storage.read(key: '$_dashboardLayoutKey.$userId');

  Future<void> saveDashboardLayout(String userId, String layout) =>
      _storage.write(key: '$_dashboardLayoutKey.$userId', value: layout);

  Future<void> saveDisplayName(String? displayName) {
    if (displayName == null || displayName.isEmpty) {
      return _storage.delete(key: _displayNameKey);
    }
    return _storage.write(key: _displayNameKey, value: displayName);
  }

  Future<void> clearLocalPreferences() async {
    await _storage.delete(key: _themeKey);
    await _storage.delete(key: _displayNameKey);
  }

  Future<void> saveThemeMode(ThemeMode theme) =>
      _storage.write(key: _themeKey, value: theme.name);
  Future<String?> get accessToken => _storage.read(key: _accessKey);

  Future<String?> restoreEmail() async {
    final refreshToken = await _storage.read(key: _refreshKey);
    if (refreshToken == null || refreshToken.isEmpty) return null;
    final storedEmail = await email;
    final storedUserId = await userId;
    return storedEmail != null && storedUserId != null ? storedEmail : null;
  }

  Future<void> login(String email, String password) async {
    await _authenticate('/api/auth/login', email, password);
  }

  Future<void> register(String email, String password) async {
    await _authenticate('/api/auth/register', email, password);
  }

  Future<void> _authenticate(
    String path,
    String email,
    String password,
  ) async {
    final response = await http
        .post(
          ApiConfig.endpoint(path),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(ApiConfig.requestTimeout);
    final data = _decodeResponse(response);
    await _saveCredentials(data);
  }

  Future<String> refreshAccessToken() {
    final current = _refreshInFlight;
    if (current != null) return current;
    final refresh = _refreshAccessToken();
    _refreshInFlight = refresh;
    return refresh.whenComplete(() => _refreshInFlight = null);
  }

  Future<String> _refreshAccessToken() async {
    final refreshToken = await _storage.read(key: _refreshKey);
    if (refreshToken == null || refreshToken.isEmpty) {
      throw const AuthException('Inicia sesión para continuar.');
    }

    final response = await http
        .post(
          ApiConfig.endpoint('/api/auth/refresh'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'refreshToken': refreshToken}),
        )
        .timeout(ApiConfig.requestTimeout);
    if (response.statusCode == 401) {
      await clearCredentials();
      throw const SessionExpiredException('La sesión venció. Inicia sesión.');
    }
    final data = _decodeResponse(response);
    await _saveCredentials(data);
    return data['accessToken'] as String;
  }

  Future<void> logout() async {
    final refreshToken = await _storage.read(key: _refreshKey);
    try {
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await http
            .post(
              ApiConfig.endpoint('/api/auth/logout'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'refreshToken': refreshToken}),
            )
            .timeout(const Duration(seconds: 10));
      }
    } finally {
      await clearCredentials();
    }
  }

  Future<void> clearCredentials() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _emailKey);
    await _storage.delete(key: _userIdKey);
  }

  Future<void> _saveCredentials(Map<String, dynamic> data) async {
    final access = data['accessToken'];
    final refresh = data['refreshToken'];
    final user = data['user'];
    final userEmail = user is Map ? user['email'] : null;
    final id = user is Map ? user['id'] : null;
    if (access is! String ||
        refresh is! String ||
        userEmail is! String ||
        id is! String) {
      throw const AuthException('El servidor devolvió una respuesta inválida.');
    }
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
    await _storage.write(key: _emailKey, value: userEmail);
    await _storage.write(key: _userIdKey, value: id);
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final dynamic decoded;
    try {
      decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
    } on FormatException {
      throw AuthException('El servidor devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map && decoded['error'] is String
          ? decoded['error'] as String
          : 'No se pudo completar la autenticación.';
      throw AuthException(message);
    }
    if (decoded is! Map<String, dynamic>) {
      throw const AuthException('El servidor devolvió una respuesta inválida.');
    }
    return decoded;
  }
}
