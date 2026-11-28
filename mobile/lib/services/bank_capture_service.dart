import 'dart:io';

import 'package:flutter/services.dart';

import '../models/bank_review.dart';

class BankCaptureStatus {
  const BankCaptureStatus({
    this.permissionGranted = false,
    this.listenerConnected = false,
    this.enabledBanks = const {},
  });

  final bool permissionGranted;
  final bool listenerConnected;
  final Set<BankInstitution> enabledBanks;
}

class BankCaptureService {
  const BankCaptureService();

  static const _channel = MethodChannel('financontrol/bank_capture');
  static const _events = EventChannel('financontrol/bank_capture_events');

  bool get supported => Platform.isAndroid;
  Stream<dynamic> get changes => _events.receiveBroadcastStream();

  Future<void> configure(
    String? ownerId, {
    Set<BankInstitution>? banks,
  }) =>
      _channel.invokeMethod<void>('configure', {
        'ownerId': ownerId,
        if (banks != null)
          'enabledBanks': banks.map((bank) => bank.name).toList(),
      });

  Future<void> suspend() async {
    if (supported) await configure(null);
  }

  Future<BankCaptureStatus> status() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('getStatus');
    final enabled = result?['enabledBanks'];
    return BankCaptureStatus(
      permissionGranted: result?['permissionGranted'] == true,
      listenerConnected: result?['listenerConnected'] == true,
      enabledBanks: {
        if (enabled is List)
          for (final name in enabled)
            if (BankInstitution.fromName(name) case final bank?) bank,
      },
    );
  }

  Future<bool> openSettings() async =>
      await _channel.invokeMethod<bool>('openSettings') ?? false;

  Future<List<BankCapture>> drain(String ownerId) async {
    final payloads = await _channel.invokeListMethod<dynamic>('drain', {
      'ownerId': ownerId,
    });
    return [
      for (final payload in payloads ?? const [])
        if (BankCapture.fromMap(payload) case final capture?) capture,
    ];
  }

  Future<void> acknowledge(String ownerId, List<BankCapture> captures) =>
      _channel.invokeMethod<void>('ack', {
        'ownerId': ownerId,
        'captureIds': captures.map((capture) => capture.id).toList(),
      });
}
