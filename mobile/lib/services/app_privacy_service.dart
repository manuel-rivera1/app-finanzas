import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppPrivacySettings {
  const AppPrivacySettings({
    this.lockEnabled = false,
    this.hideScreen = false,
    this.deviceSecure = false,
    this.autoLockSeconds = 0,
  });

  final bool lockEnabled;
  final bool hideScreen;
  final bool deviceSecure;
  final int autoLockSeconds;
  static const allowedLockDelays = {0, 30, 60, 300};
}

class AppPrivacyService {
  const AppPrivacyService();

  static const _channel = MethodChannel('financontrol/app_privacy');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<AppPrivacySettings> settings() async {
    final values = await _channel.invokeMapMethod<String, Object?>('getSettings');
    final lockEnabled = values?['lockEnabled'];
    final hideScreen = values?['hideScreen'];
    final deviceSecure = values?['deviceSecure'];
    if (lockEnabled is! bool || hideScreen is! bool || deviceSecure is! bool) {
      throw StateError('Privacidad de Android no disponible');
    }
    final delay = values?['autoLockSeconds'];
    return AppPrivacySettings(
      lockEnabled: lockEnabled,
      hideScreen: hideScreen,
      deviceSecure: deviceSecure,
      autoLockSeconds: delay is int && AppPrivacySettings.allowedLockDelays.contains(delay) ? delay : 0,
    );
  }

  Future<bool> unlock() async =>
      await _channel.invokeMethod<bool>('unlock') ?? false;

  Future<bool> setLock(bool enabled) async =>
      await _channel.invokeMethod<bool>('setLock', {'enabled': enabled}) ??
      false;

  Future<bool> setAutoLockSeconds(int seconds) async =>
      await _channel.invokeMethod<bool>('setAutoLockSeconds', {'seconds': seconds}) ?? false;

  Future<void> setHideScreen(bool enabled) =>
      _channel.invokeMethod<void>('setHideScreen', {'enabled': enabled});

  Future<bool> openSecuritySettings() async =>
      await _channel.invokeMethod<bool>('openSecuritySettings') ?? false;
}
