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

Future<Map<String, Object?>> _decryptForSeed(String encoded) async {
  final bytes = base64Decode(encoded);
  final plaintext = await _algorithm.decrypt(
    SecretBox(
      bytes.sublist(12, bytes.length - 16),
      nonce: bytes.sublist(0, 12),
      mac: Mac(bytes.sublist(bytes.length - 16)),
    ),
    secretKey: SecretKey(_testKey),
  );
  return Map<String, Object?>.from(jsonDecode(utf8.decode(plaintext)) as Map);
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
              'data': {'targetAmount': 60000, 'savedAmount': 10000},
            },
          ],
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      for (final entryId in ['entry-a', 'entry-b']) {
        await seed.insert('goal_entries', {
          'account_id': _accountId,
          'local_id': entryId,
          'goal_id': 'goal-1',
          'remote_id': 'remote-$entryId',
          'encrypted_payload': await _encryptForSeed({
            'id': entryId,
            'goalId': 'goal-1',
            'clientId': entryId,
            'operation': 'contribution',
            'kind': 'manual',
            'amount': 5000,
            'date': '2026-11-28',
            'note': '',
            'version': 1,
          }),
          'pending_action': null,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
      await seed.close();

      final saved = await database.saveGoalReservation(
        goalId: 'goal-1',
        accountId: 'account-1',
        amount: 20000,
      );
      expect(saved.pending, isTrue);
      var reservations = await database.goalReservations('goal-1');
      expect(reservations.single.amount, 20000);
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

      final entries = await database.goalEntries('goal-1');
      final edited = await database.editGoalEntry(
        entry: entries.singleWhere((entry) => entry.id == 'entry-a'),
        operation: 'contribution',
        kind: 'manual',
        amount: 7000,
        date: DateTime(2026, 11, 28),
        note: 'Editado sin conexión',
      );
      expect(edited.pending, isTrue);
      final reversal = await database.reverseGoalEntry(
        entries.singleWhere((entry) => entry.id == 'entry-b'),
        date: DateTime(2026, 11, 29),
        note: 'Reversión offline',
      );
      expect(reversal.operation, 'withdrawal');
      expect(reversal.pending, isTrue);
      final goalData = (await database.records('goal')).single['data'] as Map;
      expect(goalData['savedAmount'], 7000);
      final localEntries = await database.goalEntries('goal-1');
      expect(
          localEntries
              .singleWhere((entry) => entry.id == 'entry-a')
              .supersededAt,
          isNotNull);
      expect(
          localEntries.singleWhere((entry) => entry.id == 'entry-b').reversedAt,
          isNotNull);

      final conflictDb = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final editedRow = (await conflictDb.query(
        'goal_entries',
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, edited.id],
      ))
          .single;
      final editedPayload =
          await _decryptForSeed(editedRow['encrypted_payload'] as String)
            ..['conflicted'] = true
            ..['conflictedAction'] = 'edit';
      await conflictDb.update(
        'goal_entries',
        {
          'encrypted_payload': await _encryptForSeed(editedPayload),
          'pending_action': 'conflict',
        },
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, edited.id],
      );
      final reversalRow = (await conflictDb.query(
        'goal_entries',
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, reversal.id],
      ))
          .single;
      final reversalPayload =
          await _decryptForSeed(reversalRow['encrypted_payload'] as String)
            ..['conflicted'] = true
            ..['conflictedAction'] = 'reverse';
      await conflictDb.update(
        'goal_entries',
        {
          'encrypted_payload': await _encryptForSeed(reversalPayload),
          'pending_action': 'conflict',
        },
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, reversal.id],
      );
      await conflictDb.close();

      await database.resolveGoalEntryConflict(
        localId: edited.id,
        keepLocal: true,
      );
      expect(
        (await database.goalEntries('goal-1'))
            .singleWhere((entry) => entry.id == edited.id)
            .pending,
        isTrue,
      );
      await database.resolveGoalEntryConflict(
        localId: reversal.id,
        keepLocal: false,
      );
      final restoredEntries = await database.goalEntries('goal-1');
      expect(
        restoredEntries
            .singleWhere((entry) => entry.id == 'entry-b')
            .reversedAt,
        isNull,
      );
      expect(restoredEntries.any((entry) => entry.id == reversal.id), isFalse);
      final restoredGoalData =
          (await database.records('goal')).single['data'] as Map;
      expect(restoredGoalData['savedAmount'], 12000);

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
