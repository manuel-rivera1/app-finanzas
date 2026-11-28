import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

const _accountId = 'offline-test-user';
final _testKey = List<int>.generate(32, (index) => index);
final _algorithm = AesGcm.with256bits();

Future<String> _encryptForSeed(Map<String, Object?> data) async {
  final box = await _algorithm.encrypt(
    utf8.encode(jsonEncode(data)),
    secretKey: SecretKey(_testKey),
  );
  return base64Encode([...box.nonce, ...box.cipherText, ...box.mac.bytes]);
}

FinanceDatabase _database(String path) => FinanceDatabase(
      AuthService(),
      onSessionExpired: () async {},
      databasePath: path,
      accountIdProvider: () async => _accountId,
      encryptionKeyProvider: () async => _testKey,
      onlineProvider: () async => false,
    );

void main() {
  setUpAll(() {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  });

  test('migrates a v4 database through the current goal queue schema',
      () async {
    final directory = await Directory.systemTemp.createTemp('financontrol-db-');
    final path = '${directory.path}\\legacy.db';
    final legacy = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE movements (
              local_id TEXT NOT NULL, account_id TEXT NOT NULL, remote_id TEXT,
              server_version INTEGER NOT NULL DEFAULT 1,
              encrypted_payload TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0,
              pending_action TEXT, attempts INTEGER NOT NULL DEFAULT 0,
              retry_at INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, local_id)
            )
          ''');
          await db.execute('''
            CREATE TABLE transfers (
              local_id TEXT NOT NULL, account_id TEXT NOT NULL, remote_id TEXT,
              server_version INTEGER NOT NULL DEFAULT 1,
              encrypted_payload TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0,
              pending_action TEXT, attempts INTEGER NOT NULL DEFAULT 0,
              retry_at INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, local_id)
            )
          ''');
          await db.execute('''
            CREATE TABLE finance_records_cache (
              account_id TEXT NOT NULL, type TEXT NOT NULL,
              encrypted_payload TEXT NOT NULL, updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, type)
            )
          ''');
        },
      ),
    );
    await legacy.close();

    final database = _database(path);
    try {
      await database.all();
      final migrated = await databaseFactory.openDatabase(path);
      final tables = await migrated.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final names = tables.map((row) => row['name']).toSet();
      expect(
          names,
          containsAll(
              ['transfer_conflicts', 'goal_entries', 'goal_reservations']));
      await migrated.close();
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });

  test('stores reservations encrypted and keeps offline release/conflict state',
      () async {
    final directory = await Directory.systemTemp.createTemp('financontrol-db-');
    final path = '${directory.path}\\offline.db';
    final database = _database(path);
    try {
      await database.all();
      final seed = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await seed.insert('finance_records_cache', {
        'account_id': _accountId,
        'type': 'account',
        'encrypted_payload': await _encryptForSeed({
          'records': [
            {
              '_id': 'account-1',
              'data': {'name': 'Cuenta', 'initialBalance': 100000},
            },
          ],
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      await seed.insert('finance_records_cache', {
        'account_id': _accountId,
        'type': 'goal',
        'encrypted_payload': await _encryptForSeed({
          'records': [
            {
              '_id': 'goal-1',
              'data': {'targetAmount': 50000, 'savedAmount': 0},
            },
          ],
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      await seed.close();

      final saved = await database.saveGoalReservation(
        goalId: 'goal-1',
        accountId: 'account-1',
        amount: 30000,
      );
      expect(saved.pending, isTrue);
      var reservations = await database.goalReservations('goal-1');
      expect(reservations.single.amount, 30000);
      expect(reservations.single.pending, isTrue);

      final inspect = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final row = (await inspect.query('goal_reservations')).single;
      expect(row['encrypted_payload'], isNot(contains('accountId')));
      await inspect.update(
        'goal_reservations',
        {'pending_action': 'conflict'},
        where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
        whereArgs: [_accountId, 'goal-1', 'account-1'],
      );
      await inspect.close();

      reservations = await database.goalReservations('goal-1');
      expect(reservations.single.conflicted, isTrue);
      await database.resolveGoalReservationConflict(
        goalId: 'goal-1',
        accountId: 'account-1',
        keepLocal: true,
      );
      reservations = await database.goalReservations('goal-1');
      expect(reservations.single.pending, isTrue);
      expect(reservations.single.conflicted, isFalse);

      await database.removeGoalReservation(
        goalId: 'goal-1',
        accountId: 'account-1',
      );
      reservations = await database.goalReservations('goal-1');
      expect(reservations.single.pendingRemoval, isTrue);
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });
}
