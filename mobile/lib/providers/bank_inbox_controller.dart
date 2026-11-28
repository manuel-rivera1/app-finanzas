import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/database.dart';
import '../models/bank_review.dart';
import '../models/movement.dart';
import '../services/bank_capture_service.dart';

class BankInboxController extends ChangeNotifier with WidgetsBindingObserver {
  BankInboxController(this._database, this._readUserId) {
    WidgetsBinding.instance.addObserver(this);
    if (captureSupported) {
      _events = _capture.changes.listen(
        (_) => unawaited(_refreshAfterCurrent()),
        onError: (Object exception) {
          captureError = 'No se pudo escuchar cambios de la captura Android.';
          _notify();
        },
      );
    }
    unawaited(refresh());
  }

  final FinanceDatabase _database;
  final Future<String?> Function() _readUserId;
  final _capture = const BankCaptureService();
  StreamSubscription<dynamic>? _events;
  Future<void>? _refreshInFlight;
  String? _ownerId;
  bool _disposed = false;

  List<BankReview> reviews = [];
  BankCaptureStatus status = const BankCaptureStatus();
  String? captureError;
  String? storeError;
  bool loading = true;
  bool changingSettings = false;

  bool get captureSupported => _capture.supported;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshAfterCurrent());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_events?.cancel());
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<String> _requireOwner() async {
    final current = await _readUserId();
    if (_disposed ||
        current == null ||
        _ownerId != null && current != _ownerId) {
      throw StateError('Inicia sesión para revisar estas capturas.');
    }
    return _ownerId ??= current;
  }

  Future<void> _refreshAfterCurrent() async {
    await _refreshInFlight;
    if (!_disposed) await refresh();
  }

  Future<void> refresh() => _refreshInFlight ??=
      _refresh().whenComplete(() => _refreshInFlight = null);

  Future<void> _refresh() async {
    try {
      final ownerId = await _requireOwner();
      if (captureSupported) await _importCaptures(ownerId);
      reviews = await _database.bankReviews(ownerId);
      storeError = null;
    } catch (_) {
      storeError = 'No se pudo leer la bandeja local.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> _importCaptures(String ownerId) async {
    try {
      await _capture.configure(ownerId);
      status = await _capture.status();
      final captures = await _capture.drain(ownerId);
      if (captures.isNotEmpty) {
        await _requireOwner();
        await _database.storeBankCaptures(ownerId, captures);
        await _requireOwner();
        await _capture.acknowledge(ownerId, captures);
      }
      captureError = null;
    } catch (_) {
      captureError = 'No se pudieron incorporar capturas de Android.';
    }
  }

  Future<void> setBankEnabled(BankInstitution bank, bool enabled) async {
    if (!captureSupported || changingSettings) return;
    changingSettings = true;
    _notify();
    try {
      await _refreshInFlight;
      final ownerId = await _requireOwner();
      final current = await _capture.status();
      final banks = {...current.enabledBanks};
      if (enabled) {
        banks.add(bank);
      } else {
        banks.remove(bank);
      }
      await _requireOwner();
      await _capture.configure(ownerId, banks: banks);
      await _refreshAfterCurrent();
    } catch (_) {
      captureError = 'No se pudo cambiar el consentimiento para esta entidad.';
    } finally {
      changingSettings = false;
      _notify();
    }
  }

  Future<void> openSettings() async {
    try {
      await _requireOwner();
      if (await _capture.openSettings()) return;
    } catch (_) {
      // Android may not provide a notification access settings activity.
    }
    captureError = 'No se pudo abrir el acceso a notificaciones en Android.';
    _notify();
  }

  Future<void> saveDraft(BankReview review, Movement movement) async {
    final ownerId = await _requireOwner();
    await _database.saveBankReviewDraft(ownerId, review.capture.id, movement);
    await _refreshAfterCurrent();
  }

  Future<void> confirm(BankReview review, Movement movement) async {
    final ownerId = await _requireOwner();
    await _database.confirmBankReview(ownerId, review.capture.id, movement);
    await _refreshAfterCurrent();
  }

  Future<void> resolve(
    BankReview review,
    BankReviewStatus status, {
    String? movementId,
  }) async {
    final ownerId = await _requireOwner();
    await _database.resolveBankReview(
      ownerId,
      review.capture.id,
      status,
      movementId: movementId,
    );
    await _refreshAfterCurrent();
  }
}
