import 'package:material_ui/material_ui.dart';

import '../data/api_config.dart';
import '../data/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService service;
  AuthProvider({AuthService? service}) : service = service ?? AuthService();

  bool initializing = true;
  bool busy = false;
  String? userEmail;
  String? displayName;
  String? error;
  ThemeMode themeMode = ThemeMode.system;

  bool get authenticated => userEmail != null;

  Future<void> initialize() async {
    try {
      userEmail = await service.restoreEmail();
      themeMode = await service.readThemeMode();
      displayName = await service.readDisplayName();
    } catch (exception) {
      error = 'No se pudo restaurar la sesión: $exception';
    } finally {
      initializing = false;
      notifyListeners();
    }
  }

  Future<void> login(String email, String password) =>
      _authenticate(() => service.login(email, password));

  Future<void> register(String email, String password) =>
      _authenticate(() => service.register(email, password));

  Future<void> _authenticate(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
      userEmail = await service.email;
    } catch (exception) {
      error = apiErrorMessage(exception);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    busy = true;
    notifyListeners();
    try {
      await service.logout();
      userEmail = null;
      error = null;
    } catch (exception) {
      error = 'La sesión local no se pudo cerrar por completo: $exception';
      userEmail = null;
    } finally {
      try {
        await service.clearLocalPreferences();
      } catch (exception) {
        error = 'No se pudieron borrar las preferencias locales: $exception';
      }
      themeMode = ThemeMode.system;
      displayName = null;
      busy = false;
      notifyListeners();
    }
  }

  Future<void> expireSession() async {
    try {
      await service.clearCredentials();
    } finally {
      userEmail = null;
      error = 'La sesión venció. Inicia sesión de nuevo.';
      notifyListeners();
    }
  }

  Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    notifyListeners();
    await service.saveThemeMode(value);
  }

  Future<void> setDisplayName(String? value) async {
    displayName = value?.trim().isEmpty == true ? null : value?.trim();
    notifyListeners();
    await service.saveDisplayName(displayName);
  }
}
