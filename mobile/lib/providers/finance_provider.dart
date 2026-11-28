import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../models/goal_entry.dart';
import '../models/goal_reservation.dart';
import '../models/movement.dart';
import '../models/transfer.dart';
import '../models/transfer_conflict.dart';

class FinanceProvider extends ChangeNotifier {
  final FinanceDatabase db;
  late final StreamSubscription<List<ConnectivityResult>> _networkSubscription;
  Timer? _syncRetryTimer;
  FinanceProvider(this.db) {
    _networkSubscription = Connectivity().onConnectivityChanged.listen(
      (results) {
        if (results.any((result) => result != ConnectivityResult.none)) {
          unawaited(synchronize());
        }
      },
      onError: (Object exception) {
        syncError = 'No se pudo detectar la conexión de red: $exception';
        _notify();
      },
    );
  }

  List<Movement> movements = [];
  List<Transfer> transfers = [];
  List<TransferConflict> transferConflicts = [];
  bool loading = true;
  bool syncing = false;
  String? error;
  String? syncError;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncRetryTimer?.cancel();
    unawaited(_networkSubscription.cancel());
    super.dispose();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    _notify();
    try {
      movements = await db.all();
      transfers = await db.transfers();
      transferConflicts = await db.transferConflicts();
    } catch (exception) {
      error = 'No se pudieron leer los datos locales: $exception';
    } finally {
      loading = false;
      _notify();
    }
    if (error == null) unawaited(synchronize());
  }

  Future<void> synchronize() async {
    syncing = true;
    _notify();
    try {
      await db.synchronize();
      syncError = db.syncError;
      if (syncError == null) {
        _syncRetryTimer?.cancel();
        _syncRetryTimer = null;
      } else if (db.nextRetryAt != null) {
        _scheduleRetry();
      } else {
        _syncRetryTimer?.cancel();
        _syncRetryTimer = null;
      }
      try {
        movements = await db.all();
        transfers = await db.transfers();
        transferConflicts = await db.transferConflicts();
      } catch (exception) {
        error = 'No se pudieron leer los datos locales: $exception';
      }
    } finally {
      syncing = false;
      _notify();
    }
  }

  void _scheduleRetry() {
    if (_disposed || (_syncRetryTimer?.isActive ?? false)) return;
    final retryAt = db.nextRetryAt;
    final delay = retryAt == null
        ? const Duration(seconds: 5)
        : retryAt.difference(DateTime.now());
    _syncRetryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        _syncRetryTimer = null;
        if (!_disposed) unawaited(synchronize());
      },
    );
  }

  Future<void> save(Movement movement) async {
    await db.save(movement);
    await refreshMovementsAfterLocalWrite();
  }

  Future<void> refreshMovementsAfterLocalWrite() async {
    movements = await db.all();
    error = null;
    _notify();
    unawaited(synchronize());
  }

  Future<void> remove(String id) async {
    await db.remove(id);
    movements = await db.all();
    _notify();
    unawaited(synchronize());
  }

  Future<void> saveTransfer(Transfer transfer) async {
    await db.saveTransfer(transfer);
    transfers = await db.transfers();
    error = null;
    _notify();
    unawaited(synchronize());
  }

  Future<void> removeTransfer(String id) async {
    await db.removeTransfer(id);
    transfers = await db.transfers();
    _notify();
    unawaited(synchronize());
  }

  Future<void> reverseTransfer(String id) async {
    await db.reverseTransfer(id);
    transfers = await db.transfers();
    _notify();
    unawaited(synchronize());
  }

  Future<void> resolveTransferConflict(
    String localId, {
    required bool keepLocal,
  }) async {
    await db.resolveTransferConflict(localId, keepLocal: keepLocal);
    transfers = await db.transfers();
    transferConflicts = await db.transferConflicts();
    _notify();
    await synchronize();
  }

  Future<List<GoalEntry>> goalEntries(String goalId) => db.goalEntries(goalId);

  Future<GoalEntry> saveGoalEntry({
    required String goalId,
    required String operation,
    required String kind,
    required int amount,
    required DateTime date,
    String note = '',
  }) async {
    final entry = await db.saveGoalEntry(
      goalId: goalId,
      operation: operation,
      kind: kind,
      amount: amount,
      date: date,
      note: note,
    );
    unawaited(synchronize());
    return entry;
  }

  Future<GoalEntry> editGoalEntry({
    required GoalEntry entry,
    required String operation,
    required String kind,
    required int amount,
    required DateTime date,
    required String note,
  }) async {
    final updated = await db.editGoalEntry(
      entry: entry,
      operation: operation,
      kind: kind,
      amount: amount,
      date: date,
      note: note,
    );
    _notify();
    unawaited(synchronize());
    return updated;
  }

  Future<GoalEntry> reverseGoalEntry(
    GoalEntry entry, {
    required DateTime date,
    required String note,
  }) async {
    final reversal = await db.reverseGoalEntry(
      entry,
      date: date,
      note: note,
    );
    _notify();
    unawaited(synchronize());
    return reversal;
  }

  Future<List<GoalReservation>> goalReservations(String goalId) =>
      db.goalReservations(goalId);

  Future<GoalReservation> saveGoalReservation({
    required String goalId,
    required String accountId,
    required int amount,
  }) async {
    final reservation = await db.saveGoalReservation(
      goalId: goalId,
      accountId: accountId,
      amount: amount,
    );
    _notify();
    unawaited(synchronize());
    return reservation;
  }

  Future<void> removeGoalReservation({
    required String goalId,
    required String accountId,
  }) async {
    await db.removeGoalReservation(goalId: goalId, accountId: accountId);
    _notify();
    unawaited(synchronize());
  }

  Future<void> resolveGoalReservationConflict({
    required String goalId,
    required String accountId,
    required bool keepLocal,
  }) async {
    await db.resolveGoalReservationConflict(
      goalId: goalId,
      accountId: accountId,
      keepLocal: keepLocal,
    );
    _notify();
    if (keepLocal) unawaited(synchronize());
  }

  Future<void> resolveGoalEntryConflict({
    required String localId,
    required bool keepLocal,
  }) async {
    await db.resolveGoalEntryConflict(
      localId: localId,
      keepLocal: keepLocal,
    );
    _notify();
    if (keepLocal) unawaited(synchronize());
  }

  List<Movement> period(DateTime month, int half) => movements
      .where((movement) =>
          movement.date.year == month.year &&
          movement.date.month == month.month &&
          (half == 0 ||
              (half == 1 ? movement.date.day <= 15 : movement.date.day > 15)))
      .toList();

  int total(List<Movement> items, bool income) => items
      .where((movement) => movement.income == income)
      .fold(0, (sum, movement) => sum + movement.amount);
}
