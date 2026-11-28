import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/app_privacy_service.dart';

class AppPrivacyController extends ChangeNotifier with WidgetsBindingObserver {
  AppPrivacyController() {
    if (AppPrivacyService.supported) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(load());
    }
  }

  final _service = const AppPrivacyService();
  bool _locked = false;
  bool _foreground = true;
  bool _verifiedAwaitingResume = false;
  bool _disposed = false;
  AppPrivacySettings? settings;
  bool busy = false;
  String? error;

  bool get obscured =>
      AppPrivacyService.supported && (settings == null || _locked);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _foreground = false;
        if (settings?.lockEnabled == true && !_locked) {
          _locked = true;
          _notify();
        }
      case AppLifecycleState.resumed:
        _foreground = true;
        if (_verifiedAwaitingResume) {
          _verifiedAwaitingResume = false;
          _locked = false;
          _notify();
        }
        unawaited(load());
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> load() => _run(() async {
        final previous = settings;
        final current = await _service.settings();
        settings = current;
        if (!current.lockEnabled) {
          _locked = false;
        } else if (previous?.lockEnabled != true || !_foreground) {
          _locked = true;
        }
      });

  Future<void> unlock() => _run(() async {
        if (settings?.lockEnabled != true || !_locked) return;
        if (await _service.unlock()) {
          if (_foreground) {
            _locked = false;
          } else {
            _verifiedAwaitingResume = true;
          }
        } else {
          settings = await _service.settings();
          error = 'No se completó la verificación de Android.';
        }
      });

  Future<void> setLock(bool enabled) => _run(() async {
        if (obscured) return;
        if (!await _service.setLock(enabled)) {
          settings = await _service.settings();
          error = 'No se completó la verificación de Android.';
          return;
        }
        final current = await _service.settings();
        settings = current;
        _locked = current.lockEnabled && !_foreground;
        _verifiedAwaitingResume = _locked;
      });

  Future<void> setHideScreen(bool enabled) => _run(() async {
        if (obscured) return;
        await _service.setHideScreen(enabled);
        settings = await _service.settings();
      });

  Future<void> openSecuritySettings() => _run(() async {
        if (!await _service.openSecuritySettings()) {
          error = 'No se pudieron abrir los ajustes de seguridad.';
        }
      });

  Future<void> _run(Future<void> Function() action) async {
    if (_disposed || busy) return;
    busy = true;
    error = null;
    _notify();
    try {
      await action();
    } catch (_) {
      error = 'No se pudo acceder a la protección de Android.';
    } finally {
      busy = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
