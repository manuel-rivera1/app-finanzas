import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:financontrol/models/financial_contact.dart';
import 'package:financontrol/models/transfer.dart';
import 'package:financontrol/utils/local_categorizer.dart';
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

FinanceDatabase _database(
  String path, {
  Uri? apiBaseUri,
  Future<bool> Function()? onlineProvider,
}) =>
    FinanceDatabase(
      AuthService(),
      onSessionExpired: () async {},
      databasePath: path,
      accountIdProvider: () async => _accountId,
      encryptionKeyProvider: () async => _testKey,
      onlineProvider: onlineProvider ?? (() async => false),
      accessTokenProvider: () async => 'test-token',
      apiBaseUri: apiBaseUri,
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
          containsAll([
            'transfer_conflicts',
            'goal_entries',
            'goal_reservations',
            'classification_rules',
            'financial_contacts',
          ]));
      await migrated.close();
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });

  test('stores remembered merchant rules encrypted and isolates user rows',
      () async {
    final directory = await Directory.systemTemp.createTemp('financontrol-db-');
    final path = '${directory.path}\\classification.db';
    var database = _database(path);
    try {
      await database.all();
      await database.saveClassificationRule(const ClassificationRule(
        merchant: 'Éxito',
        category: 'Alimentación',
        mode: ClassificationRuleMode.remember,
      ));
      await database.saveClassificationRule(const ClassificationRule(
        merchant: 'EXITO',
        category: 'Hogar personalizado',
        mode: ClassificationRuleMode.alwaysAsk,
      ));

      final seed = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await seed.insert('classification_rules', {
        'account_id': 'another-test-user',
        'local_id': 'other-rule',
        'encrypted_payload': await _encryptForSeed({
          'merchant': 'Nequi contacto',
          'category': 'Transferencias personales',
          'mode': 'alwaysAsk',
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      final rawRule = (await seed.query(
        'classification_rules',
        where: 'account_id = ?',
        whereArgs: [_accountId],
      ))
          .single;
      expect(rawRule['encrypted_payload'], isNot(contains('EXITO')));
      expect(rawRule['encrypted_payload'], isNot(contains('Hogar')));
      await seed.close();

      await database.close();
      database = _database(path);
      final rules = await database.classificationRules();
      expect(rules, hasLength(1));
      expect(rules.single.category, 'Hogar personalizado');
      expect(rules.single.mode, ClassificationRuleMode.alwaysAsk);
      await database.removeClassificationRule('éxito');
      expect(await database.classificationRules(), isEmpty);
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });

  test('keeps financial contacts encrypted, user-scoped and editable offline',
      () async {
    final directory = await Directory.systemTemp.createTemp('financontrol-db-');
    final path = '${directory.path}\\contacts.db';
    var database = _database(path);
    try {
      await database.all();
      final saved = await database.saveFinancialContact(
        const FinancialContact(
          name: 'María Pérez',
          alias: 'Mamá',
          institution: 'nequi',
          category: 'Apoyo familiar',
          note: 'Alias elegido por la usuaria',
        ),
      );
      expect(saved.id, isNotNull);

      final inspect = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final raw = (await inspect.query(
        'financial_contacts',
        where: 'account_id = ?',
        whereArgs: [_accountId],
      ))
          .single;
      expect(raw['encrypted_payload'], isNot(contains('María')));
      expect(raw['encrypted_payload'], isNot(contains('Mamá')));
      await inspect.insert('financial_contacts', {
        'account_id': 'another-test-user',
        'local_id': 'other-contact',
        'encrypted_payload': await _encryptForSeed({
          'name': 'Otro usuario',
          'alias': '',
          'institution': 'other',
          'category': '',
          'note': '',
          'archived': false,
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      await inspect.close();

      await database.close();
      database = _database(path);
      var contacts = await database.financialContacts();
      expect(contacts, hasLength(1));
      expect(contacts.single.name, 'María Pérez');
      expect(contacts.single.category, 'Apoyo familiar');
      await database.saveFinancialContact(FinancialContact(
        id: saved.id,
        name: saved.name,
        alias: saved.alias,
        institution: saved.institution,
        category: saved.category,
        note: saved.note,
        archived: true,
      ));
      contacts = await database.financialContacts();
      expect(contacts.single.archived, isTrue);
      await database.deleteFinancialContact(saved.id!);
      expect(await database.financialContacts(), isEmpty);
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

  test('retries authenticated goal sync failures without creating duplicates',
      () async {
    final directory = await Directory.systemTemp.createTemp('financontrol-db-');
    final path = '${directory.path}\\sync.db';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final remoteEntries = <Map<String, Object?>>[];
    var postCount = 0;
    server.listen((request) async {
      final response = request.response;
      Future<void> reply(int status, [Object? body]) async {
        response.statusCode = status;
        if (body != null) {
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode(body));
        }
        await response.close();
      }

      if (request.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer test-token') {
        await reply(HttpStatus.unauthorized, {'error': 'Unauthorized'});
        return;
      }
      final bodyText = await utf8.decoder.bind(request).join();
      final body = bodyText.isEmpty
          ? <String, Object?>{}
          : Map<String, Object?>.from(jsonDecode(bodyText) as Map);
      final requestPath = request.uri.path;
      if (request.method == 'GET' &&
          (requestPath == '/api/movements' ||
              requestPath == '/api/transfers' ||
              requestPath.startsWith('/api/classification/'))) {
        await reply(HttpStatus.ok, []);
      } else if (request.method == 'GET' &&
          requestPath == '/api/finance/goal') {
        await reply(HttpStatus.ok, [
          {
            '_id': 'goal-sync',
            'data': {
              'name': 'Meta sincronizada',
              'targetAmount': 50000,
              'savedAmount': 5000
            },
          },
        ]);
      } else if (request.method == 'GET' &&
          requestPath == '/api/goals/goal-sync/entries') {
        await reply(HttpStatus.ok, remoteEntries);
      } else if (request.method == 'GET' &&
          requestPath == '/api/goals/goal-sync/reservations') {
        await reply(HttpStatus.ok, []);
      } else if (request.method == 'POST' &&
          requestPath == '/api/goals/goal-sync/entries') {
        postCount++;
        if (postCount == 1) {
          await reply(HttpStatus.serviceUnavailable, {'error': 'retry'});
          return;
        }
        final entry = <String, Object?>{
          '_id': 'remote-entry-sync',
          'goalId': 'goal-sync',
          ...body,
          'version': 1,
        };
        remoteEntries.add(entry);
        await reply(HttpStatus.created, {
          'entry': entry,
          'savedAmount': 5000,
        });
      } else {
        await reply(HttpStatus.notFound, {'error': 'not found'});
      }
    });

    var database = _database(
      path,
      apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      onlineProvider: () async => true,
    );
    try {
      await database.all();
      final seed = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await seed.insert('finance_records_cache', {
        'account_id': _accountId,
        'type': 'goal',
        'encrypted_payload': await _encryptForSeed({
          'records': [
            {
              '_id': 'goal-sync',
              'data': {
                'name': 'Meta sincronizada',
                'targetAmount': 50000,
                'savedAmount': 0
              },
            },
          ],
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      await seed.close();

      final queued = await database.saveGoalEntry(
        goalId: 'goal-sync',
        operation: 'contribution',
        kind: 'manual',
        amount: 5000,
        date: DateTime(2026, 11, 28),
        note: 'Prueba local',
      );
      expect(queued.pending, isTrue);
      await database.synchronize();
      expect(database.syncError, isNotNull);
      expect(postCount, 1);
      await database.close();
      database = _database(
        path,
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        onlineProvider: () async => true,
      );
      final retryDb = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await retryDb.update(
        'goal_entries',
        {'retry_at': 0},
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, queued.id],
      );
      await retryDb.close();
      await database.synchronize();
      expect(database.syncError, isNull);
      expect(postCount, 2);
      final synced = await database.goalEntries('goal-sync');
      expect(synced.single.clientId, queued.clientId);
      expect(synced.single.pending, isFalse);
      await database.synchronize();
      expect(postCount, 2);
      expect(remoteEntries, hasLength(1));
    } finally {
      await database.close();
      await server.close(force: true);
      await directory.delete(recursive: true);
    }
  });

  test('persists transfer conflicts across restart and resolves either version',
      () async {
    final directory = await Directory.systemTemp.createTemp('financontrol-db-');
    final path = '${directory.path}\\transfer-conflict.db';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final serverVersions = {
      'remote-alpha': {
        '_id': 'remote-alpha',
        'sourceAccountId': 'account-a',
        'destinationAccountId': 'account-b',
        'amount': 1500,
        'fee': 25,
        'description': 'Versión servidor A',
        'date': '2026-11-28',
        'version': 2,
      },
      'remote-beta': {
        '_id': 'remote-beta',
        'sourceAccountId': 'account-a',
        'destinationAccountId': 'account-c',
        'amount': 2500,
        'fee': 0,
        'description': 'Versión servidor B',
        'date': '2026-11-28',
        'version': 2,
      },
    };
    server.listen((request) async {
      final response = request.response;
      Future<void> reply(int status, [Object? body]) async {
        response.statusCode = status;
        if (body != null) {
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode(body));
        }
        await response.close();
      }

      if (request.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer test-token') {
        await reply(HttpStatus.unauthorized, {'error': 'Unauthorized'});
        return;
      }
      if (request.method == 'PUT' &&
          request.uri.path.startsWith('/api/transfers/')) {
        await utf8.decoder.bind(request).join();
        final transferId = request.uri.path.split('/').last;
        await reply(HttpStatus.conflict, {
          'error': 'Versión desactualizada',
          'current': serverVersions[transferId],
        });
      } else if (request.method == 'GET' &&
          (request.uri.path == '/api/movements' ||
              request.uri.path == '/api/transfers' ||
              request.uri.path.startsWith('/api/classification/') ||
              request.uri.path == '/api/finance/goal')) {
        await reply(HttpStatus.ok, []);
      } else {
        await reply(HttpStatus.notFound, {'error': 'not found'});
      }
    });

    var database = _database(
      path,
      apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      onlineProvider: () async => true,
    );
    try {
      await database.all();
      final seed = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final initialTransfers = [
        Transfer(
          id: 'local-alpha',
          version: 1,
          sourceAccountId: 'account-a',
          destinationAccountId: 'account-b',
          amount: 1000,
          date: DateTime(2026, 11, 28),
        ),
        Transfer(
          id: 'local-beta',
          version: 1,
          sourceAccountId: 'account-a',
          destinationAccountId: 'account-c',
          amount: 2000,
          date: DateTime(2026, 11, 28),
        ),
      ];
      for (var index = 0; index < initialTransfers.length; index++) {
        final transfer = initialTransfers[index];
        final remoteId = index == 0 ? 'remote-alpha' : 'remote-beta';
        await seed.insert('transfers', {
          'local_id': transfer.id,
          'account_id': _accountId,
          'remote_id': remoteId,
          'server_version': 1,
          'encrypted_payload': await _encryptForSeed(transfer.toMap()),
          'deleted': 0,
          'pending_action': null,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
      await seed.close();
      for (final transfer in [
        Transfer(
          id: 'local-alpha',
          version: 1,
          sourceAccountId: 'account-a',
          destinationAccountId: 'account-b',
          amount: 2000,
          fee: 100,
          description: 'Versión local A',
          date: DateTime(2026, 11, 28),
        ),
        Transfer(
          id: 'local-beta',
          version: 1,
          sourceAccountId: 'account-a',
          destinationAccountId: 'account-c',
          amount: 3000,
          description: 'Versión local B',
          date: DateTime(2026, 11, 28),
        ),
      ]) {
        await database.saveTransfer(transfer);
      }

      await database.synchronize();
      expect(database.syncError, contains('conflicto'));
      expect(await database.transferConflicts(), hasLength(2));
      await database.close();
      database = _database(
        path,
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        onlineProvider: () async => true,
      );
      final conflicts = await database.transferConflicts();
      expect(
        conflicts.map((conflict) => conflict.localId).toSet(),
        {'local-alpha', 'local-beta'},
      );

      await database.resolveTransferConflict('local-alpha', keepLocal: true);
      await database.resolveTransferConflict('local-beta', keepLocal: false);
      final transferDb = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final alpha = (await transferDb.query(
        'transfers',
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, 'local-alpha'],
      ))
          .single;
      final beta = (await transferDb.query(
        'transfers',
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [_accountId, 'local-beta'],
      ))
          .single;
      expect(alpha['pending_action'], 'upsert');
      expect(alpha['server_version'], 2);
      expect(
        (await _decryptForSeed(alpha['encrypted_payload'] as String))['amount'],
        2000,
      );
      expect(beta['pending_action'], isNull);
      expect(beta['server_version'], 2);
      expect(
        (await _decryptForSeed(beta['encrypted_payload'] as String))['amount'],
        2500,
      );
      expect(await database.transferConflicts(), isEmpty);
      await transferDb.close();
    } finally {
      await database.close();
      await server.close(force: true);
      await directory.delete(recursive: true);
    }
  });
}
