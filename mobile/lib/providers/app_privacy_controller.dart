import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/app_privacy_service.dart';

class AppPrivacyController extends ChangeNotifier with WidgetsBindingObserver {
  AppPrivacyController({Duration Function()? elapsed}) : _elapsedOverride = elapsed {
    if (AppPrivacyService.supported) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(load());
    }
  }

  final _service = const AppPrivacyService();
  final _clock = Stopwatch()..start();
  final Duration Function()? _elapsedOverride;
  Duration get _elapsed => _elapsedOverride?.call() ?? _clock.elapsed;
  Duration? _backgroundSince;
  Duration? _verifiedAt;
  bool _locked = false;
  bool _foreground = true;
  bool _verifiedAwaitingResume = false;
  bool _disposed = false;
  AppPrivacySettings? settings;
  bool busy = false;
  String? error;

  bool get obscured =>
      AppPrivacyService.supported && (settings == null || _locked ||
          (!_foreground && settings?.lockEnabled == true));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_foreground) _backgroundSince = _elapsed;
        _foreground = false;
        if (settings?.lockEnabled == true) {
          if (settings!.autoLockSeconds == 0 || state == AppLifecycleState.detached) {
            _locked = true;
          }
          _notify();
        }
      case AppLifecycleState.resumed:
        final background = _backgroundSince;
        final verifiedAt = _verifiedAt;
        _foreground = true;
        _backgroundSince = null;
        if (settings?.lockEnabled == true && background != null &&
            _elapsed - background >= Duration(seconds: settings!.autoLockSeconds)) {
          _locked = true;
        }
        if (_verifiedAwaitingResume && verifiedAt != null &&
            _elapsed - verifiedAt < const Duration(seconds: 15)) {
          _locked = false;
        }
        _verifiedAwaitingResume = false;
        _verifiedAt = null;
        _notify();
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
        } else if (previous?.lockEnabled != true || !current.deviceSecure || !_foreground) {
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
            _verifiedAt = _elapsed;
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
        _verifiedAt = _locked ? _elapsed : null;
      });

  Future<void> setAutoLockSeconds(int seconds) => _run(() async {
        if (obscured || settings?.lockEnabled != true ||
            !AppPrivacySettings.allowedLockDelays.contains(seconds)) return;
        if (!await _service.setAutoLockSeconds(seconds)) {
          settings = await _service.settings();
          error = 'Confirma tu identidad para cambiar el bloqueo.';
          return;
        }
        settings = await _service.settings();
        _locked = !_foreground;
        _verifiedAwaitingResume = _locked;
        _verifiedAt = _locked ? _elapsed : null;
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
