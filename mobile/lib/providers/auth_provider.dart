import 'package:material_ui/material_ui.dart';

import '../data/api_config.dart';
import '../data/auth_service.dart';
import '../services/bank_capture_service.dart';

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
      if (userEmail == null) await _suspendBankCapture();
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
    userEmail = null;
    error = null;
    notifyListeners();
    await _suspendBankCapture();
    try {
      await service.logout();
    } catch (exception) {
      error = 'La sesión local no se pudo cerrar por completo: $exception';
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
    userEmail = null;
    await _suspendBankCapture();
    try {
      await service.clearCredentials();
    } finally {
      error ??= 'La sesión venció. Inicia sesión de nuevo.';
      notifyListeners();
    }
  }

  Future<void> _suspendBankCapture() async {
    try {
      await const BankCaptureService().suspend();
    } catch (_) {
      error = 'Desactiva el acceso a notificaciones en los ajustes de Android.';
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
