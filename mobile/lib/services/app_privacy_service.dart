import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppPrivacySettings {
  const AppPrivacySettings({
    this.lockEnabled = false,
    this.hideScreen = false,
    this.deviceSecure = false,
  });

  final bool lockEnabled;
  final bool hideScreen;
  final bool deviceSecure;
}

class AppPrivacyService {
  const AppPrivacyService();

  static const _channel = MethodChannel('financontrol/app_privacy');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<AppPrivacySettings> settings() async {
    final values = await _channel.invokeMapMethod<String, bool>('getSettings');
    final lockEnabled = values?['lockEnabled'];
    final hideScreen = values?['hideScreen'];
    final deviceSecure = values?['deviceSecure'];
    if (lockEnabled == null || hideScreen == null || deviceSecure == null) {
      throw StateError('Privacidad de Android no disponible');
    }
    return AppPrivacySettings(
      lockEnabled: lockEnabled,
      hideScreen: hideScreen,
      deviceSecure: deviceSecure,
    );
  }

  Future<bool> unlock() async =>
      await _channel.invokeMethod<bool>('unlock') ?? false;

  Future<bool> setLock(bool enabled) async =>
      await _channel.invokeMethod<bool>('setLock', {'enabled': enabled}) ??
      false;

  Future<void> setHideScreen(bool enabled) =>
      _channel.invokeMethod<void>('setHideScreen', {'enabled': enabled});

  Future<bool> openSecuritySettings() async =>
      await _channel.invokeMethod<bool>('openSecuritySettings') ?? false;
}
