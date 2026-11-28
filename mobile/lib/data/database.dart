import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/movement.dart';
import '../models/goal_entry.dart';
import '../models/goal_reservation.dart';
import '../models/financial_contact.dart';
import '../models/transfer.dart';
import '../models/transfer_conflict.dart';
import 'api_config.dart';
import 'auth_service.dart';
import '../utils/goal_ledger.dart';
import '../utils/goal_reservation_rules.dart';
import '../utils/local_categorizer.dart';
import '../utils/transfer_balance.dart';

class FinanceDatabase {
  static const _encryptionKey = 'financontrol.localDataKey';
  static final _algorithm = AesGcm.with256bits();

  final AuthService _auth;
  final Future<void> Function() _onSessionExpired;
  final FlutterSecureStorage _secureStorage;
  final String? _databasePath;
  final Future<List<int>> Function()? _encryptionKeyProvider;
  final Future<String?> Function()? _accountIdProvider;
  final Future<bool> Function()? _onlineProvider;
  final Future<String?> Function()? _accessTokenProvider;
  final Uri? _apiBaseUri;
  late final Future<Database> _database = _openDatabase();
  Future<void>? _syncInFlight;
  DateTime? nextRetryAt;
  String? syncError;
  String? recordsCacheNotice;

  FinanceDatabase(
    this._auth, {
    required Future<void> Function() onSessionExpired,
    FlutterSecureStorage? secureStorage,
    String? databasePath,
    Future<List<int>> Function()? encryptionKeyProvider,
    Future<String?> Function()? accountIdProvider,
    Future<bool> Function()? onlineProvider,
    Future<String?> Function()? accessTokenProvider,
    Uri? apiBaseUri,
  })  : _onSessionExpired = onSessionExpired,
        _secureStorage = secureStorage ?? const FlutterSecureStorage(),
        _databasePath = databasePath,
        _encryptionKeyProvider = encryptionKeyProvider,
        _accountIdProvider = accountIdProvider,
        _onlineProvider = onlineProvider,
        _accessTokenProvider = accessTokenProvider,
        _apiBaseUri = apiBaseUri;

  Future<Database> _openDatabase() async {
    final path =
        _databasePath ?? p.join(await getDatabasesPath(), 'financontrol.db');
    return openDatabase(
      path,
      version: 9,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE movements (
            local_id TEXT NOT NULL,
            account_id TEXT NOT NULL,
            remote_id TEXT,
            server_version INTEGER NOT NULL DEFAULT 1,
            encrypted_payload TEXT NOT NULL,
            deleted INTEGER NOT NULL DEFAULT 0,
            pending_action TEXT,
            attempts INTEGER NOT NULL DEFAULT 0,
            retry_at INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, local_id)
          )
        ''');
        await db.execute(
          'CREATE UNIQUE INDEX movements_remote_id ON movements(account_id, remote_id) WHERE remote_id IS NOT NULL',
        );
        await db.execute('''
          CREATE TABLE transfers (
            local_id TEXT NOT NULL,
            account_id TEXT NOT NULL,
            remote_id TEXT,
            server_version INTEGER NOT NULL DEFAULT 1,
            encrypted_payload TEXT NOT NULL,
            deleted INTEGER NOT NULL DEFAULT 0,
            pending_action TEXT,
            attempts INTEGER NOT NULL DEFAULT 0,
            retry_at INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, local_id)
          )
        ''');
        await db.execute(
          'CREATE UNIQUE INDEX transfers_remote_id ON transfers(account_id, remote_id) WHERE remote_id IS NOT NULL',
        );
        await db.execute('''
          CREATE TABLE transfer_conflicts (
            account_id TEXT NOT NULL,
            local_id TEXT NOT NULL,
            encrypted_payload TEXT NOT NULL,
            created_at TEXT NOT NULL,
            PRIMARY KEY (account_id, local_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE finance_records_cache (
            account_id TEXT NOT NULL,
            type TEXT NOT NULL,
            encrypted_payload TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, type)
          )
        ''');
        await db.execute('''
          CREATE TABLE goal_entries (
            account_id TEXT NOT NULL,
            local_id TEXT NOT NULL,
            goal_id TEXT NOT NULL,
            remote_id TEXT,
            encrypted_payload TEXT NOT NULL,
            pending_action TEXT,
            attempts INTEGER NOT NULL DEFAULT 0,
            retry_at INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, local_id)
          )
        ''');
        await db.execute(
          'CREATE UNIQUE INDEX goal_entries_remote_id ON goal_entries(account_id, remote_id) WHERE remote_id IS NOT NULL',
        );
        await db.execute('''
          CREATE TABLE goal_reservations (
            account_id TEXT NOT NULL,
            goal_id TEXT NOT NULL,
            account_ref TEXT NOT NULL,
            encrypted_payload TEXT NOT NULL,
            pending_action TEXT,
            attempts INTEGER NOT NULL DEFAULT 0,
            retry_at INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, goal_id, account_ref)
          )
        ''');
        await db.execute('''
          CREATE TABLE classification_rules (
            account_id TEXT NOT NULL,
            local_id TEXT NOT NULL,
            encrypted_payload TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, local_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE financial_contacts (
            account_id TEXT NOT NULL,
            local_id TEXT NOT NULL,
            encrypted_payload TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (account_id, local_id)
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE movements ADD COLUMN server_version INTEGER NOT NULL DEFAULT 1',
          );
        }
        if (oldVersion < 3) {
          await db.execute('''
            CREATE TABLE transfers (
              local_id TEXT NOT NULL,
              account_id TEXT NOT NULL,
              remote_id TEXT,
              server_version INTEGER NOT NULL DEFAULT 1,
              encrypted_payload TEXT NOT NULL,
              deleted INTEGER NOT NULL DEFAULT 0,
              pending_action TEXT,
              attempts INTEGER NOT NULL DEFAULT 0,
              retry_at INTEGER NOT NULL DEFAULT 0,
              updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, local_id)
            )
          ''');
          await db.execute(
            'CREATE UNIQUE INDEX transfers_remote_id ON transfers(account_id, remote_id) WHERE remote_id IS NOT NULL',
          );
        }
        if (oldVersion < 4) {
          await db.execute('''
            CREATE TABLE finance_records_cache (
              account_id TEXT NOT NULL,
              type TEXT NOT NULL,
              encrypted_payload TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, type)
            )
          ''');
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE transfer_conflicts (
              account_id TEXT NOT NULL,
              local_id TEXT NOT NULL,
              encrypted_payload TEXT NOT NULL,
              created_at TEXT NOT NULL,
              PRIMARY KEY (account_id, local_id)
            )
          ''');
        }
        if (oldVersion < 6) {
          await db.execute('''
            CREATE TABLE goal_entries (
              account_id TEXT NOT NULL,
              local_id TEXT NOT NULL,
              goal_id TEXT NOT NULL,
              remote_id TEXT,
              encrypted_payload TEXT NOT NULL,
              pending_action TEXT,
              attempts INTEGER NOT NULL DEFAULT 0,
              retry_at INTEGER NOT NULL DEFAULT 0,
              updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, local_id)
            )
          ''');
          await db.execute(
            'CREATE UNIQUE INDEX goal_entries_remote_id ON goal_entries(account_id, remote_id) WHERE remote_id IS NOT NULL',
          );
        }
        if (oldVersion < 7) {
          await db.execute('''
            CREATE TABLE goal_reservations (
              account_id TEXT NOT NULL,
              goal_id TEXT NOT NULL,
              account_ref TEXT NOT NULL,
              encrypted_payload TEXT NOT NULL,
              pending_action TEXT,
              attempts INTEGER NOT NULL DEFAULT 0,
              retry_at INTEGER NOT NULL DEFAULT 0,
              updated_at TEXT NOT NULL,
              PRIMARY KEY (account_id, goal_id, account_ref)
            )
          ''');
        }
        if (oldVersion < 8) {
          await db.execute('''
              CREATE TABLE classification_rules (
                account_id TEXT NOT NULL,
                local_id TEXT NOT NULL,
                encrypted_payload TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                PRIMARY KEY (account_id, local_id)
              )
            ''');
        }
        if (oldVersion < 9) {
          await db.execute('''
              CREATE TABLE financial_contacts (
                account_id TEXT NOT NULL,
                local_id TEXT NOT NULL,
                encrypted_payload TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                PRIMARY KEY (account_id, local_id)
              )
            ''');
        }
      },
    );
  }

  Future<SecretKey> _key() async {
    final encryptionKeyProvider = _encryptionKeyProvider;
    if (encryptionKeyProvider != null) {
      return SecretKey(await encryptionKeyProvider());
    }
    var encoded = await _secureStorage.read(key: _encryptionKey);
    if (encoded == null) {
      final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
      encoded = base64UrlEncode(bytes);
      await _secureStorage.write(key: _encryptionKey, value: encoded);
    }
    return SecretKey(base64Url.decode(encoded));
  }

  Future<String> _encrypt(Map<String, Object?> payload) async {
    final secretBox = await _algorithm.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: await _key(),
    );
    return base64Encode([
      ...secretBox.nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ]);
  }

  Future<Map<String, Object?>> _decrypt(String encoded) async {
    final bytes = base64Decode(encoded);
    if (bytes.length < 28)
      throw const FormatException('Registro cifrado inválido');
    final plaintext = await _algorithm.decrypt(
      SecretBox(
        bytes.sublist(12, bytes.length - 16),
        nonce: bytes.sublist(0, 12),
        mac: Mac(bytes.sublist(bytes.length - 16)),
      ),
      secretKey: await _key(),
    );
    return Map<String, Object?>.from(jsonDecode(utf8.decode(plaintext)) as Map);
  }

  Future<List<Movement>> all() async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'movements',
      where: 'account_id = ? AND deleted = 0',
      whereArgs: [accountId],
      orderBy: 'updated_at DESC',
    );
    final result = <Movement>[];
    for (final row in rows) {
      result.add(Movement.fromMap(
        await _decrypt(row['encrypted_payload'] as String),
      ));
    }
    return result;
  }

  Future<void> save(Movement movement) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final localId = movement.id ?? _newId();
    final payload = movement.toMap()..['id'] = localId;
    final encrypted = await _encrypt(payload);
    final existing = await database.query(
      'movements',
      columns: ['remote_id', 'server_version'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, localId],
      limit: 1,
    );
    await database.insert(
      'movements',
      {
        'local_id': localId,
        'account_id': accountId,
        'remote_id': existing.isEmpty ? null : existing.first['remote_id'],
        'server_version':
            existing.isEmpty ? 1 : existing.first['server_version'],
        'encrypted_payload': encrypted,
        'deleted': 0,
        'pending_action': 'upsert',
        'attempts': 0,
        'retry_at': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove(String id) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'movements',
      columns: ['remote_id', 'pending_action'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    await database.update(
      'movements',
      {
        'deleted': 1,
        'pending_action': 'delete',
        'attempts': 0,
        'retry_at': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, id],
    );
  }

  Future<List<Transfer>> transfers() async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'transfers',
      where: 'account_id = ? AND deleted = 0',
      whereArgs: [accountId],
      orderBy: 'updated_at DESC',
    );
    final result = <Transfer>[];
    for (final row in rows) {
      result.add(Transfer.fromMap(
        await _decrypt(row['encrypted_payload'] as String),
      ));
    }
    return result;
  }

  Future<List<TransferConflict>> transferConflicts() async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'transfer_conflicts',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'created_at ASC',
    );
    final conflicts = <TransferConflict>[];
    for (final row in rows) {
      final payload = await _decrypt(row['encrypted_payload'] as String);
      conflicts.add(TransferConflict(
        localId: row['local_id'] as String,
        local: Transfer.fromMap(
            Map<String, Object?>.from(payload['local'] as Map)),
        remote: Transfer.fromMap(
            Map<String, Object?>.from(payload['remote'] as Map)),
        createdAt: DateTime.parse(row['created_at'] as String),
      ));
    }
    return conflicts;
  }

  Future<void> resolveTransferConflict(
    String localId, {
    required bool keepLocal,
  }) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final conflictRows = await database.query(
      'transfer_conflicts',
      columns: ['encrypted_payload'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, localId],
      limit: 1,
    );
    if (conflictRows.isEmpty) throw StateError('Conflicto no encontrado.');
    final payload =
        await _decrypt(conflictRows.first['encrypted_payload'] as String);
    final local = Transfer.fromMap(
      Map<String, Object?>.from(payload['local'] as Map),
    );
    final remote = Transfer.fromMap(
      Map<String, Object?>.from(payload['remote'] as Map),
    );
    if (keepLocal && !remote.isActive) {
      throw StateError(
        'La versión del servidor está revertida o eliminada; conserva esa versión para evitar reactivar un traslado.',
      );
    }
    final selected = keepLocal ? local : remote;
    await database.transaction((txn) async {
      final updated = await txn.update(
        'transfers',
        {
          'remote_id': remote.id,
          'server_version': remote.version,
          'encrypted_payload':
              await _encrypt(selected.toMap()..['id'] = localId),
          'deleted': selected.deletedAt == null ? 0 : 1,
          'pending_action': keepLocal ? 'upsert' : null,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'account_id = ? AND local_id = ? AND pending_action = ?',
        whereArgs: [accountId, localId, 'conflict'],
      );
      if (updated != 1) {
        throw StateError(
            'La transferencia ya no tiene un conflicto pendiente.');
      }
      await txn.delete(
        'transfer_conflicts',
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, localId],
      );
    });
  }

  Future<void> saveTransfer(Transfer transfer) async {
    if (transfer.sourceAccountId.toLowerCase() ==
            transfer.destinationAccountId.toLowerCase() ||
        transfer.amount <= 0 ||
        transfer.fee < 0 ||
        transfer.amount > 1000000000000 ||
        transfer.fee > 1000000000000 ||
        transfer.amount + transfer.fee > 2000000000000) {
      throw ArgumentError('Datos de transferencia inválidos.');
    }
    final accountId = await _requiredAccountId();
    final database = await _database;
    final localId = transfer.id ?? _newId();
    await _ensureNoTransferConflict(database, accountId, localId);
    final encrypted = await _encrypt(transfer.toMap()..['id'] = localId);
    final existing = await database.query(
      'transfers',
      columns: ['remote_id', 'server_version'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, localId],
      limit: 1,
    );
    await database.insert(
      'transfers',
      {
        'local_id': localId,
        'account_id': accountId,
        'remote_id': existing.isEmpty ? null : existing.first['remote_id'],
        'server_version': existing.isEmpty
            ? transfer.version
            : existing.first['server_version'],
        'encrypted_payload': encrypted,
        'deleted': 0,
        'pending_action': 'upsert',
        'attempts': 0,
        'retry_at': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeTransfer(String id) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    await _ensureNoTransferConflict(database, accountId, id);
    await database.update(
      'transfers',
      {
        'deleted': 1,
        'pending_action': 'delete',
        'attempts': 0,
        'retry_at': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, id],
    );
  }

  Future<void> reverseTransfer(String id) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    await _ensureNoTransferConflict(database, accountId, id);
    final rows = await database.query(
      'transfers',
      columns: ['encrypted_payload'],
      where: 'account_id = ? AND local_id = ? AND deleted = 0',
      whereArgs: [accountId, id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('No se encontró la transferencia.');
    final transfer = Transfer.fromMap(
      await _decrypt(rows.first['encrypted_payload'] as String),
    );
    if (!transfer.isActive) {
      throw StateError('La transferencia ya fue revertida o eliminada.');
    }

    final reversed = Transfer.fromMap({
      ...transfer.toMap(),
      'reversedAt': DateTime.now().toUtc().toIso8601String(),
    });
    await database.update(
      'transfers',
      {
        'encrypted_payload': await _encrypt(reversed.toMap()..['id'] = id),
        'pending_action': 'reverse',
        'attempts': 0,
        'retry_at': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, id],
    );
  }

  Future<void> _ensureNoTransferConflict(
    DatabaseExecutor database,
    String accountId,
    String localId,
  ) async {
    final conflicts = await database.query(
      'transfer_conflicts',
      columns: ['local_id'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, localId],
      limit: 1,
    );
    if (conflicts.isNotEmpty) {
      throw StateError(
        'Resuelve primero el conflicto de sincronización de esta transferencia.',
      );
    }
  }

  Future<List<GoalEntry>> goalEntries(String goalId) async {
    final accountId = await _requiredAccountId();
    try {
      if (!await _isOnline()) {
        throw const SocketException('Sin conexión de red');
      }
      final response = await _request(
        (token) => http
            .get(_goalEntriesUri(goalId), headers: _headers(token))
            .timeout(ApiConfig.requestTimeout),
      );
      final remoteEntries = _check(response) as List;
      final database = await _database;
      for (final item in remoteEntries) {
        final remote = Map<String, Object?>.from(item as Map);
        final localId =
            remote['clientId'] as String? ?? remote['_id'] as String;
        final localRows = await database.query(
          'goal_entries',
          columns: ['pending_action'],
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, localId],
          limit: 1,
        );
        if (localRows.isNotEmpty && localRows.first['pending_action'] != null) {
          continue;
        }
        remote['id'] = localId;
        remote['goalId'] = goalId;
        await database.insert(
          'goal_entries',
          {
            'account_id': accountId,
            'local_id': localId,
            'goal_id': goalId,
            'remote_id': remote['_id'] as String,
            'encrypted_payload': await _encrypt(remote),
            'pending_action': null,
            'attempts': 0,
            'retry_at': 0,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (error) {
      final recoverable = error is SocketException ||
          error is TimeoutException ||
          error is HttpException ||
          error is HandshakeException ||
          RegExp(r'API: 5\d\d').hasMatch(error.toString());
      if (!recoverable || error is SessionExpiredException) rethrow;
    }

    final rows = await (await _database).query(
      'goal_entries',
      where: 'account_id = ? AND goal_id = ?',
      whereArgs: [accountId, goalId],
      orderBy: 'updated_at DESC',
    );
    final result = <GoalEntry>[];
    for (final row in rows) {
      final payload = await _decrypt(row['encrypted_payload'] as String);
      payload['pending'] = row['pending_action'] != null;
      payload['conflicted'] = row['pending_action'] == 'conflict';
      result.add(GoalEntry.fromMap(payload));
    }
    return result..sort((left, right) => right.date.compareTo(left.date));
  }

  Future<GoalEntry> editGoalEntry({
    required GoalEntry entry,
    required String operation,
    required String kind,
    required int amount,
    required DateTime date,
    required String note,
  }) async {
    if (!entry.affectsBalance ||
        amount <= 0 ||
        amount > 1000000000000 ||
        note.length > 500 ||
        !const {'contribution', 'withdrawal'}.contains(operation) ||
        !const {'manual', 'recurring', 'extraordinary'}.contains(kind)) {
      throw ArgumentError('Datos del aporte o retiro inválidos.');
    }
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'goal_entries',
      columns: ['remote_id', 'pending_action', 'encrypted_payload'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, entry.id],
      limit: 1,
    );
    if (rows.isEmpty ||
        rows.first['remote_id'] == null ||
        rows.first['pending_action'] != null) {
      throw StateError(
        'Sincroniza el aporte antes de editarlo; los cambios pendientes no se pueden reemplazar.',
      );
    }
    final clientId = _newId();
    final original = await _decrypt(rows.first['encrypted_payload'] as String);
    final delta = goalEntryDelta(operation: operation, amount: amount) -
        goalEntryDelta(operation: entry.operation, amount: entry.amount);
    final payload = <String, Object?>{
      'id': clientId,
      'goalId': entry.goalId,
      'clientId': clientId,
      'operation': operation,
      'kind': kind,
      'amount': amount,
      'date': _dateOnly(date),
      'note': note.trim(),
      'version': 1,
      'supersedes': entry.id,
      'pending': true,
      'conflicted': false,
      'baseVersion': entry.version,
      'targetRemoteId': rows.first['remote_id'],
      'originalLocalId': entry.id,
      'pendingOriginal': original,
      'optimisticDelta': delta,
      if (entry.linkedMovementId != null)
        'linkedMovementId': entry.linkedMovementId,
    };
    await _queueGoalEntryChange(
      entry: entry,
      payload: payload,
      action: 'edit',
      delta: delta,
      superseded: true,
    );
    return GoalEntry.fromMap(payload);
  }

  Future<GoalEntry> reverseGoalEntry(
    GoalEntry entry, {
    required DateTime date,
    required String note,
  }) async {
    if (!entry.affectsBalance || note.length > 500) {
      throw ArgumentError('La nota no puede superar 500 caracteres.');
    }
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'goal_entries',
      columns: ['remote_id', 'pending_action', 'encrypted_payload'],
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, entry.id],
      limit: 1,
    );
    if (rows.isEmpty ||
        rows.first['remote_id'] == null ||
        rows.first['pending_action'] != null) {
      throw StateError(
        'Sincroniza el aporte antes de revertirlo; los cambios pendientes no se pueden reemplazar.',
      );
    }
    final clientId = _newId();
    final original = await _decrypt(rows.first['encrypted_payload'] as String);
    final operation =
        entry.operation == 'contribution' ? 'withdrawal' : 'contribution';
    final delta = -goalEntryDelta(
      operation: entry.operation,
      amount: entry.amount,
    );
    final payload = <String, Object?>{
      'id': clientId,
      'goalId': entry.goalId,
      'clientId': clientId,
      'operation': operation,
      'kind': entry.kind,
      'amount': entry.amount,
      'date': _dateOnly(date),
      'note': note.trim(),
      'version': 1,
      'reversalOf': entry.id,
      'pending': true,
      'conflicted': false,
      'baseVersion': entry.version,
      'targetRemoteId': rows.first['remote_id'],
      'originalLocalId': entry.id,
      'pendingOriginal': original,
      'optimisticDelta': delta,
    };
    await _queueGoalEntryChange(
      entry: entry,
      payload: payload,
      action: 'reverse',
      delta: delta,
      superseded: false,
    );
    return GoalEntry.fromMap(payload);
  }

  Future<void> _queueGoalEntryChange({
    required GoalEntry entry,
    required Map<String, Object?> payload,
    required String action,
    required int delta,
    required bool superseded,
  }) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final now = DateTime.now().toUtc().toIso8601String();
    final localId = payload['clientId'] as String;
    await database.transaction((txn) async {
      final originalRows = await txn.query(
        'goal_entries',
        columns: ['remote_id', 'pending_action', 'encrypted_payload'],
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, entry.id],
        limit: 1,
      );
      if (originalRows.isEmpty ||
          originalRows.first['remote_id'] == null ||
          originalRows.first['pending_action'] != null) {
        throw StateError('El registro cambió antes de guardar la edición.');
      }
      final original = await _decrypt(
        originalRows.first['encrypted_payload'] as String,
      );
      if ((original['version'] as num?)?.toInt() != entry.version ||
          original['supersededAt'] != null ||
          original['reversedAt'] != null) {
        throw StateError('El registro cambió; actualiza el historial primero.');
      }

      final cacheRows = await txn.query(
        'finance_records_cache',
        columns: ['encrypted_payload'],
        where: 'account_id = ? AND type = ?',
        whereArgs: [accountId, 'goal'],
        limit: 1,
      );
      if (cacheRows.isEmpty) {
        throw StateError('Sincroniza la meta antes de editar su historial.');
      }
      final cache =
          await _decrypt(cacheRows.first['encrypted_payload'] as String);
      final records = (cache['records'] as List)
          .map((item) => Map<String, Object?>.from(item as Map))
          .toList();
      final goalIndex =
          records.indexWhere((item) => item['_id'] == entry.goalId);
      if (goalIndex < 0)
        throw StateError('Meta no encontrada en la copia local.');
      final goal = records[goalIndex];
      final data = Map<String, Object?>.from(goal['data'] as Map);
      data['savedAmount'] = goalBalanceAfterDelta(
        savedAmount: (data['savedAmount'] as num?)?.toInt() ?? 0,
        delta: delta,
      );
      records[goalIndex] = {...goal, 'data': data};
      await txn.update(
        'finance_records_cache',
        {
          'encrypted_payload': await _encrypt({'records': records}),
          'updated_at': now,
        },
        where: 'account_id = ? AND type = ?',
        whereArgs: [accountId, 'goal'],
      );

      final originalPayload = Map<String, Object?>.from(original);
      originalPayload[superseded ? 'supersededAt' : 'reversedAt'] = now;
      await txn.update(
        'goal_entries',
        {
          'encrypted_payload': await _encrypt(originalPayload),
          'updated_at': now,
        },
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, entry.id],
      );
      payload['targetRemoteId'] = originalRows.first['remote_id'];
      payload['pendingOriginal'] = original;
      await txn.insert(
        'goal_entries',
        {
          'account_id': accountId,
          'local_id': localId,
          'goal_id': entry.goalId,
          'remote_id': null,
          'encrypted_payload': await _encrypt(payload),
          'pending_action': action,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': now,
        },
      );
    });
  }

  Future<List<GoalReservation>> goalReservations(String goalId) async {
    final accountId = await _requiredAccountId();
    try {
      if (!await _isOnline()) {
        throw const SocketException('Sin conexión de red');
      }
      final response = await _request(
        (token) => http
            .get(
              _goalReservationsUri(goalId),
              headers: _headers(token),
            )
            .timeout(ApiConfig.requestTimeout),
      );
      final remote = (_check(response) as List)
          .map((item) => Map<String, Object?>.from(item as Map))
          .toList();
      final database = await _database;
      final remoteAccounts =
          remote.map((item) => item['accountId'] as String).toSet();
      await database.transaction((txn) async {
        final local = await txn.query(
          'goal_reservations',
          columns: ['account_ref', 'pending_action'],
          where: 'account_id = ? AND goal_id = ?',
          whereArgs: [accountId, goalId],
        );
        for (final row in local) {
          final accountRef = row['account_ref'] as String;
          if (row['pending_action'] == null &&
              !remoteAccounts.contains(accountRef)) {
            await txn.delete(
              'goal_reservations',
              where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
              whereArgs: [accountId, goalId, accountRef],
            );
          }
        }
        for (final item in remote) {
          final accountRef = item['accountId'] as String;
          final pending = await txn.query(
            'goal_reservations',
            columns: ['pending_action'],
            where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
            whereArgs: [accountId, goalId, accountRef],
            limit: 1,
          );
          if (pending.isNotEmpty && pending.first['pending_action'] != null) {
            continue;
          }
          item['id'] = '${goalId}_$accountRef';
          item['goalId'] = goalId;
          await txn.insert(
            'goal_reservations',
            {
              'account_id': accountId,
              'goal_id': goalId,
              'account_ref': accountRef,
              'encrypted_payload': await _encrypt(item),
              'pending_action': null,
              'attempts': 0,
              'retry_at': 0,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      });
    } catch (error) {
      final recoverable = error is SocketException ||
          error is TimeoutException ||
          error is HttpException ||
          error is HandshakeException ||
          RegExp(r'API: 5\d\d').hasMatch(error.toString());
      if (!recoverable || error is SessionExpiredException) rethrow;
    }

    final rows = await (await _database).query(
      'goal_reservations',
      where: 'account_id = ? AND goal_id = ?',
      whereArgs: [accountId, goalId],
      orderBy: 'updated_at ASC',
    );
    final reservations = <GoalReservation>[];
    for (final row in rows) {
      final payload = await _decrypt(row['encrypted_payload'] as String);
      payload['pending'] = row['pending_action'] != null;
      payload['conflicted'] = row['pending_action'] == 'conflict';
      payload['pendingRemoval'] = row['pending_action'] == 'delete';
      reservations.add(GoalReservation.fromMap(payload));
    }
    return reservations;
  }

  Future<GoalReservation> saveGoalReservation({
    required String goalId,
    required String accountId,
    required int amount,
  }) async {
    final userId = await _requiredAccountId();
    final database = await _database;
    final accountRecords = await _cachedRecords('account');
    final goalRecords = await _cachedRecords('goal');
    if (accountRecords == null || goalRecords == null) {
      throw StateError(
        'Sincroniza tus cuentas y metas antes de reservar dinero sin conexión.',
      );
    }
    final account = accountRecords.where((item) => item['_id'] == accountId);
    final goal = goalRecords.where((item) => item['_id'] == goalId);
    if (account.isEmpty ||
        goal.isEmpty ||
        (account.first['data'] as Map)['archived'] == true) {
      throw StateError('La cuenta o la meta no está disponible localmente.');
    }
    final movementRecords = await all();
    final transferRecords = await transfers();
    final accountData = account.first['data'] as Map;
    var calculatedBalance =
        (accountData['initialBalance'] as num?)?.toInt() ?? 0;
    for (final movement
        in movementRecords.where((item) => item.accountId == accountId)) {
      calculatedBalance += movement.income ? movement.amount : -movement.amount;
    }
    for (final transfer in transferRecords.where((item) => item.isActive)) {
      calculatedBalance += TransferBalance.accountDelta(transfer, accountId);
    }

    final payload = <String, Object?>{
      'id': '${goalId}_$accountId',
      'goalId': goalId,
      'accountId': accountId,
      'amount': amount,
      'pending': true,
      'conflicted': false,
      'pendingRemoval': false,
    };
    final now = DateTime.now().toUtc().toIso8601String();
    await database.transaction((txn) async {
      final rows = await txn.query(
        'goal_reservations',
        columns: ['account_ref', 'encrypted_payload'],
        where: 'account_id = ?',
        whereArgs: [userId],
      );
      var reservedForOtherGoals = 0;
      var reservedFromOtherAccounts = 0;
      for (final row in rows) {
        final reservation = await _decrypt(row['encrypted_payload'] as String);
        final action = await txn.query(
          'goal_reservations',
          columns: ['pending_action'],
          where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
          whereArgs: [
            userId,
            reservation['goalId'],
            reservation['accountId'],
          ],
          limit: 1,
        );
        if (action.isNotEmpty && action.first['pending_action'] == 'delete') {
          continue;
        }
        final reservedAmount = (reservation['amount'] as num).toInt();
        if (reservation['accountId'] == accountId &&
            reservation['goalId'] != goalId) {
          reservedForOtherGoals += reservedAmount;
        }
        if (reservation['goalId'] == goalId &&
            reservation['accountId'] != accountId) {
          reservedFromOtherAccounts += reservedAmount;
        }
      }
      final goalData = goal.first['data'] as Map;
      final target = (goalData['targetAmount'] as num?)?.toInt() ?? 0;
      final saved = (goalData['savedAmount'] as num?)?.toInt() ?? 0;
      validateGoalReservation(
        amount: amount,
        calculatedAccountBalance: calculatedBalance,
        reservedForOtherGoals: reservedForOtherGoals,
        goalRemaining: (target - saved).clamp(0, target),
        reservedFromOtherAccounts: reservedFromOtherAccounts,
      );
      await txn.insert(
        'goal_reservations',
        {
          'account_id': userId,
          'goal_id': goalId,
          'account_ref': accountId,
          'encrypted_payload': await _encrypt(payload),
          'pending_action': 'upsert',
          'attempts': 0,
          'retry_at': 0,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    return GoalReservation.fromMap(payload);
  }

  Future<void> removeGoalReservation({
    required String goalId,
    required String accountId,
  }) async {
    final userId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'goal_reservations',
      columns: ['encrypted_payload'],
      where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
      whereArgs: [userId, goalId, accountId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final payload = await _decrypt(rows.first['encrypted_payload'] as String);
    payload['pending'] = true;
    payload['pendingRemoval'] = true;
    await database.update(
      'goal_reservations',
      {
        'encrypted_payload': await _encrypt(payload),
        'pending_action': 'delete',
        'attempts': 0,
        'retry_at': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
      whereArgs: [userId, goalId, accountId],
    );
  }

  Future<void> resolveGoalReservationConflict({
    required String goalId,
    required String accountId,
    required bool keepLocal,
  }) async {
    final userId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'goal_reservations',
      columns: ['encrypted_payload'],
      where:
          "account_id = ? AND goal_id = ? AND account_ref = ? AND pending_action = 'conflict'",
      whereArgs: [userId, goalId, accountId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('No hay una reserva en conflicto.');
    if (keepLocal) {
      final payload = await _decrypt(rows.first['encrypted_payload'] as String);
      final action = payload['pendingRemoval'] == true ? 'delete' : 'upsert';
      payload['conflicted'] = false;
      payload.remove('syncIssue');
      await database.update(
        'goal_reservations',
        {
          'encrypted_payload': await _encrypt(payload),
          'pending_action': action,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
        whereArgs: [userId, goalId, accountId],
      );
      return;
    }

    await database.delete(
      'goal_reservations',
      where:
          "account_id = ? AND goal_id = ? AND account_ref = ? AND pending_action = 'conflict'",
      whereArgs: [userId, goalId, accountId],
    );
    await goalReservations(goalId);
  }

  Future<void> resolveGoalEntryConflict({
    required String localId,
    required bool keepLocal,
  }) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'goal_entries',
      columns: ['goal_id', 'encrypted_payload'],
      where: "account_id = ? AND local_id = ? AND pending_action = 'conflict'",
      whereArgs: [accountId, localId],
      limit: 1,
    );
    if (rows.isEmpty)
      throw StateError('No hay una entrada de meta en conflicto.');
    final payload = await _decrypt(rows.first['encrypted_payload'] as String);
    final action = payload['conflictedAction'] as String?;
    if (action == null) {
      throw StateError('No se pudo identificar la operación en conflicto.');
    }
    if (keepLocal) {
      payload['conflicted'] = false;
      payload.remove('conflictedAction');
      payload.remove('syncIssue');
      await database.update(
        'goal_entries',
        {
          'encrypted_payload': await _encrypt(payload),
          'pending_action': action,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, localId],
      );
      return;
    }

    await database.transaction((txn) async {
      final optimisticDelta = (payload['optimisticDelta'] as num?)?.toInt();
      if (payload['cacheReconciled'] != true && optimisticDelta != null) {
        final cacheRows = await txn.query(
          'finance_records_cache',
          columns: ['encrypted_payload'],
          where: 'account_id = ? AND type = ?',
          whereArgs: [accountId, 'goal'],
          limit: 1,
        );
        if (cacheRows.isNotEmpty) {
          final cache =
              await _decrypt(cacheRows.first['encrypted_payload'] as String);
          final records = (cache['records'] as List)
              .map((item) => Map<String, Object?>.from(item as Map))
              .toList();
          final goalId = rows.first['goal_id'];
          final index = records.indexWhere((item) => item['_id'] == goalId);
          if (index >= 0) {
            final goal = records[index];
            final data = Map<String, Object?>.from(goal['data'] as Map);
            data['savedAmount'] = goalBalanceAfterDelta(
              savedAmount: (data['savedAmount'] as num?)?.toInt() ?? 0,
              delta: -optimisticDelta,
            );
            records[index] = {...goal, 'data': data};
            await txn.update(
              'finance_records_cache',
              {
                'encrypted_payload': await _encrypt({'records': records}),
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              },
              where: 'account_id = ? AND type = ?',
              whereArgs: [accountId, 'goal'],
            );
          }
        }
      }

      final originalLocalId = payload['originalLocalId'] as String?;
      if (originalLocalId != null) {
        final originalRows = await txn.query(
          'goal_entries',
          columns: ['encrypted_payload'],
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, originalLocalId],
          limit: 1,
        );
        if (originalRows.isNotEmpty) {
          final original = payload['cacheReconciled'] == true
              ? await _decrypt(
                  originalRows.first['encrypted_payload'] as String,
                )
              : Map<String, Object?>.from(
                  payload['pendingOriginal'] as Map,
                );
          original
            ..remove('supersededAt')
            ..remove('reversedAt');
          await txn.update(
            'goal_entries',
            {
              'encrypted_payload': await _encrypt(original),
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            where: 'account_id = ? AND local_id = ?',
            whereArgs: [accountId, originalLocalId],
          );
        }
      }
      await txn.delete(
        'goal_entries',
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, localId],
      );
    });
  }

  Future<GoalEntry> saveGoalEntry({
    required String goalId,
    required String operation,
    required String kind,
    required int amount,
    required DateTime date,
    String note = '',
  }) async {
    if (!const {'contribution', 'withdrawal'}.contains(operation) ||
        !const {'manual', 'recurring', 'extraordinary'}.contains(kind) ||
        amount <= 0 ||
        amount > 1000000000000 ||
        note.length > 500) {
      throw ArgumentError('Datos del aporte o retiro inválidos.');
    }
    final accountId = await _requiredAccountId();
    final database = await _database;
    final clientId = _newId();
    final now = DateTime.now().toUtc().toIso8601String();
    final payload = <String, Object?>{
      'id': clientId,
      'goalId': goalId,
      'clientId': clientId,
      'operation': operation,
      'kind': kind,
      'amount': amount,
      'date': _dateOnly(date),
      'note': note.trim(),
      'version': 1,
      'pending': true,
      'conflicted': false,
    };
    await database.transaction((txn) async {
      final cacheRows = await txn.query(
        'finance_records_cache',
        columns: ['encrypted_payload'],
        where: 'account_id = ? AND type = ?',
        whereArgs: [accountId, 'goal'],
        limit: 1,
      );
      if (cacheRows.isEmpty) {
        throw StateError(
            'Sincroniza la meta antes de registrar un aporte offline.');
      }
      final cache =
          await _decrypt(cacheRows.first['encrypted_payload'] as String);
      final records = (cache['records'] as List)
          .map((item) => Map<String, Object?>.from(item as Map))
          .toList();
      final index = records.indexWhere((record) => record['_id'] == goalId);
      if (index < 0) throw StateError('Meta no encontrada en la copia local.');
      final goal = records[index];
      final data = Map<String, Object?>.from(goal['data'] as Map);
      final savedAmount = (data['savedAmount'] as num?)?.toInt() ?? 0;
      data['savedAmount'] = goalBalanceAfterEntry(
        savedAmount: savedAmount,
        operation: operation,
        amount: amount,
      );
      records[index] = {...goal, 'data': data};
      await txn.update(
        'finance_records_cache',
        {
          'encrypted_payload': await _encrypt({'records': records}),
          'updated_at': now,
        },
        where: 'account_id = ? AND type = ?',
        whereArgs: [accountId, 'goal'],
      );
      await txn.insert(
        'goal_entries',
        {
          'account_id': accountId,
          'local_id': clientId,
          'goal_id': goalId,
          'remote_id': null,
          'encrypted_payload': await _encrypt(payload),
          'pending_action': 'upsert',
          'attempts': 0,
          'retry_at': 0,
          'updated_at': now,
        },
      );
    });
    return GoalEntry.fromMap(payload);
  }

  Future<List<ClassificationRule>> classificationRules() async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'classification_rules',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'updated_at DESC',
    );
    final rules = <ClassificationRule>[];
    for (final row in rows) {
      rules.add(ClassificationRule.fromMap(
        await _decrypt(row['encrypted_payload'] as String),
      ));
    }
    return rules;
  }

  Future<void> saveClassificationRule(ClassificationRule rule) async {
    final merchant = rule.merchant.trim();
    final category = rule.category.trim();
    if (merchant.isEmpty ||
        merchant.length > 120 ||
        category.isEmpty ||
        category.length > 80) {
      throw ArgumentError('El comercio o la categoría no son válidos.');
    }
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'classification_rules',
      columns: ['local_id', 'encrypted_payload'],
      where: 'account_id = ?',
      whereArgs: [accountId],
    );
    final matchingIds = <String>[];
    for (final row in rows) {
      final saved = ClassificationRule.fromMap(
        await _decrypt(row['encrypted_payload'] as String),
      );
      if (LocalCategorizer.normalize(saved.merchant) ==
          LocalCategorizer.normalize(merchant)) {
        matchingIds.add(row['local_id'] as String);
      }
    }
    final localId = _newId();
    await database.transaction((txn) async {
      for (final matchingId in matchingIds) {
        await txn.delete(
          'classification_rules',
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, matchingId],
        );
      }
      await txn.insert('classification_rules', {
        'account_id': accountId,
        'local_id': localId,
        'encrypted_payload': await _encrypt({
          'merchant': merchant,
          'category': category,
          'mode': rule.mode.name,
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<void> removeClassificationRule(String merchant) async {
    final normalizedMerchant = LocalCategorizer.normalize(merchant);
    if (normalizedMerchant.isEmpty) return;
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'classification_rules',
      columns: ['local_id', 'encrypted_payload'],
      where: 'account_id = ?',
      whereArgs: [accountId],
    );
    for (final row in rows) {
      final saved = ClassificationRule.fromMap(
        await _decrypt(row['encrypted_payload'] as String),
      );
      if (LocalCategorizer.normalize(saved.merchant) == normalizedMerchant) {
        await database.delete(
          'classification_rules',
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, row['local_id']],
        );
      }
    }
  }

  Future<List<FinancialContact>> financialContacts() async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'financial_contacts',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'updated_at DESC',
    );
    final contacts = <FinancialContact>[];
    for (final row in rows) {
      contacts.add(FinancialContact.fromMap(
        await _decrypt(row['encrypted_payload'] as String),
        id: row['local_id'] as String,
      ));
    }
    return contacts;
  }

  Future<FinancialContact> saveFinancialContact(
    FinancialContact contact,
  ) async {
    final name = contact.name.trim();
    final alias = contact.alias.trim();
    final category = contact.category.trim();
    final note = contact.note.trim();
    if (name.isEmpty ||
        name.length > 100 ||
        alias.length > 80 ||
        category.length > 80 ||
        note.length > 300 ||
        !const {'other', 'nequi', 'bancolombia', 'nu'}
            .contains(contact.institution)) {
      throw ArgumentError('Los datos del contacto no son válidos.');
    }
    final accountId = await _requiredAccountId();
    final localId = contact.id ?? _newId();
    await (await _database).insert(
      'financial_contacts',
      {
        'account_id': accountId,
        'local_id': localId,
        'encrypted_payload': await _encrypt({
          'name': name,
          'alias': alias,
          'institution': contact.institution,
          'category': category,
          'note': note,
          'archived': contact.archived,
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return FinancialContact(
      id: localId,
      name: name,
      alias: alias,
      institution: contact.institution,
      category: category,
      note: note,
      archived: contact.archived,
    );
  }

  Future<void> deleteFinancialContact(String localId) async {
    final accountId = await _requiredAccountId();
    await (await _database).delete(
      'financial_contacts',
      where: 'account_id = ? AND local_id = ?',
      whereArgs: [accountId, localId],
    );
  }

  Future<List<Map<String, Object?>>> records(String type) async {
    try {
      if (!await _isOnline()) {
        throw const SocketException('Sin conexión de red');
      }
      final response = await _request(
        (token) => http
            .get(_financeUri(type), headers: _headers(token))
            .timeout(ApiConfig.requestTimeout),
      );
      final result = (_check(response) as List)
          .map((item) => Map<String, Object?>.from(item as Map))
          .toList();
      await _cacheRecords(type, result);
      recordsCacheNotice = null;
      return result;
    } catch (error) {
      final recoverable = error is SocketException ||
          error is TimeoutException ||
          error is HttpException ||
          error is HandshakeException ||
          RegExp(r'API: 5\d\d').hasMatch(error.toString());
      if (!recoverable || error is SessionExpiredException) rethrow;
      final cached = await _cachedRecords(type);
      if (cached == null) rethrow;
      recordsCacheNotice =
          'Sin conexión: se muestran los últimos datos sincronizados de tus módulos.';
      return cached;
    }
  }

  Future<void> _cacheRecords(
    String type,
    List<Map<String, Object?>> records,
  ) async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final encrypted = await _encrypt({'records': records});
    await database.insert(
      'finance_records_cache',
      {
        'account_id': accountId,
        'type': type,
        'encrypted_payload': encrypted,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, Object?>>?> _cachedRecords(String type) async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(
      'finance_records_cache',
      columns: ['encrypted_payload'],
      where: 'account_id = ? AND type = ?',
      whereArgs: [accountId, type],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final decoded = await _decrypt(rows.first['encrypted_payload'] as String);
    final records = decoded['records'];
    if (records is! List) {
      throw const FormatException('Caché de módulos inválida');
    }
    return records
        .map((record) => Map<String, Object?>.from(record as Map))
        .toList();
  }

  Future<void> saveRecord(
    String type, {
    String? id,
    required Map<String, Object?> data,
  }) async {
    final body = jsonEncode({'data': data});
    final response = await _request(
      (token) => id == null
          ? http
              .post(
                _financeUri(type),
                headers: _headers(token),
                body: body,
              )
              .timeout(ApiConfig.requestTimeout)
          : http
              .put(
                _financeUri(type, id),
                headers: _headers(token),
                body: body,
              )
              .timeout(ApiConfig.requestTimeout),
    );
    _check(response);
  }

  Future<void> removeRecord(String type, String id) async {
    final response = await _request(
      (token) => http
          .delete(_financeUri(type, id), headers: _headers(token))
          .timeout(ApiConfig.requestTimeout),
    );
    _check(response);
  }

  Future<void> synchronize() {
    final running = _syncInFlight;
    if (running != null) return running;
    final sync = _synchronize();
    _syncInFlight = sync;
    return sync.whenComplete(() => _syncInFlight = null);
  }

  Future<void> _synchronize() async {
    syncError = null;
    nextRetryAt = null;
    try {
      for (var pass = 0; pass < 10; pass++) {
        await _pushPending();
        await _pushPendingTransfers();
        await _pushPendingGoalEntries();
        await _pushPendingGoalReservations();
        final accountId = await _requiredAccountId();
        final now = DateTime.now().millisecondsSinceEpoch;
        final pending = await (await _database).rawQuery(
          '''SELECT
            (SELECT COUNT(*) FROM movements
              WHERE account_id = ? AND pending_action IN ('upsert', 'delete') AND retry_at <= ?)
            +
            (SELECT COUNT(*) FROM transfers
              WHERE account_id = ? AND pending_action IN ('upsert', 'delete', 'reverse') AND retry_at <= ?)
            +
            (SELECT COUNT(*) FROM goal_entries
              WHERE account_id = ? AND pending_action IN ('upsert', 'edit', 'reverse') AND retry_at <= ?)
            +
            (SELECT COUNT(*) FROM goal_reservations
              WHERE account_id = ? AND pending_action IN ('upsert', 'delete') AND retry_at <= ?)
            AS count''',
          [
            accountId,
            now,
            accountId,
            now,
            accountId,
            now,
            accountId,
            now,
          ],
        );
        if ((pending.first['count'] as int) == 0) break;
      }
      await _pullRemote();
      await _pullRemoteTransfers();
      await _pullGoalRecords();
      await _pullGoalReservations();
      final pending = await (await _database).rawQuery(
        '''SELECT
          (SELECT COUNT(*) FROM movements
            WHERE account_id = ? AND pending_action IS NOT NULL)
          +
          (SELECT COUNT(*) FROM transfers
            WHERE account_id = ? AND pending_action IS NOT NULL)
          +
          (SELECT COUNT(*) FROM goal_entries
            WHERE account_id = ? AND pending_action IS NOT NULL)
          +
          (SELECT COUNT(*) FROM goal_reservations
            WHERE account_id = ? AND pending_action IS NOT NULL)
          AS count,
          (SELECT COUNT(*) FROM transfers
            WHERE account_id = ? AND pending_action = 'conflict')
          +
          (SELECT COUNT(*) FROM goal_entries
            WHERE account_id = ? AND pending_action = 'conflict')
          +
          (SELECT COUNT(*) FROM goal_reservations
            WHERE account_id = ? AND pending_action = 'conflict')
          AS conflict_count,
          (SELECT MIN(retry_at) FROM (
            SELECT retry_at FROM movements
              WHERE account_id = ? AND pending_action IN ('upsert', 'delete')
            UNION ALL
            SELECT retry_at FROM transfers
              WHERE account_id = ? AND pending_action IN ('upsert', 'delete', 'reverse')
            UNION ALL
            SELECT retry_at FROM goal_entries
              WHERE account_id = ? AND pending_action IN ('upsert', 'edit', 'reverse')
            UNION ALL
            SELECT retry_at FROM goal_reservations
              WHERE account_id = ? AND pending_action IN ('upsert', 'delete')
          )) AS retry_at''',
        List<String>.filled(11, await _requiredAccountId()),
      );
      if ((pending.first['count'] as int) > 0) {
        final retryAt = pending.first['retry_at'] as int?;
        nextRetryAt = retryAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(retryAt);
        syncError = (pending.first['conflict_count'] as int) > 0
            ? 'Hay cambios financieros en conflicto. Revisa las transferencias o metas para resolverlos.'
            : 'Hay cambios pendientes. Se conservaron en este dispositivo y se reintentarán automáticamente.';
      } else {
        nextRetryAt = null;
      }
    } catch (error) {
      nextRetryAt ??= DateTime.now().add(const Duration(seconds: 5));
      syncError =
          'Sin sincronizar; los cambios siguen guardados en este dispositivo. '
          '${apiErrorMessage(error)}';
    }
  }

  Future<void> _pushPending() async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'movements',
      where: 'account_id = ? AND pending_action IS NOT NULL AND retry_at <= ?',
      whereArgs: [accountId, DateTime.now().millisecondsSinceEpoch],
      orderBy: 'updated_at ASC',
    );
    for (final row in rows) {
      try {
        final action = row['pending_action'] as String;
        final localId = row['local_id'] as String;
        final remoteId = row['remote_id'] as String?;
        if (action == 'delete') {
          if (remoteId != null) {
            final response = await _request(
              (token) => http
                  .delete(_movementUri(remoteId), headers: _headers(token))
                  .timeout(ApiConfig.requestTimeout),
            );
            if (response.statusCode >= 300 && response.statusCode != 404) {
              _check(response);
            }
          }
          await database.delete(
            'movements',
            where: 'account_id = ? AND local_id = ?',
            whereArgs: [accountId, localId],
          );
          continue;
        }

        final payload = await _decrypt(row['encrypted_payload'] as String);
        payload.remove('id');
        payload['clientUpdatedAt'] = row['updated_at'];
        http.Response response;
        if (remoteId == null) {
          payload['clientId'] = localId;
          response = await _request(
            (token) => http
                .post(
                  _movementUri(''),
                  headers: _headers(token),
                  body: jsonEncode(payload),
                )
                .timeout(ApiConfig.requestTimeout),
          );
        } else {
          payload['baseVersion'] = row['server_version'];
          response = await _request(
            (token) => http
                .put(
                  _movementUri(remoteId),
                  headers: _headers(token),
                  body: jsonEncode(payload),
                )
                .timeout(ApiConfig.requestTimeout),
          );
        }

        final remote = _check(response) as Map;
        if (remote['_conflictResolved'] != null) {
          syncError =
              'Se detectó una edición simultánea. Se aplicó la versión más reciente y se conservaron las dos versiones para revisión.';
        }
        final remoteDeleted = remote['deletedAt'] != null;
        final remoteUpdatedAt = remote['clientUpdatedAt'] as String? ??
            DateTime.now().toUtc().toIso8601String();
        final updatedPayload = Map<String, Object?>.from(remote)
          ..['id'] = localId;
        final encrypted = await _encrypt(updatedPayload);
        await database.update(
          'movements',
          {
            'remote_id': remote['_id'] as String,
            'server_version': remote['version'] as int? ?? 1,
            'encrypted_payload': encrypted,
            'deleted': remoteDeleted ? 1 : 0,
            if (remoteDeleted ||
                remote['_conflictResolved'] != null ||
                row['updated_at'] == updatedPayload['clientUpdatedAt']) ...{
              'pending_action': null,
              'attempts': 0,
              'retry_at': 0,
              'updated_at': remoteUpdatedAt,
            },
          },
          where: 'account_id = ? AND local_id = ? AND updated_at = ?',
          whereArgs: [accountId, localId, row['updated_at']],
        );
        final current = await database.query(
          'movements',
          columns: ['pending_action', 'updated_at'],
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, localId],
          limit: 1,
        );
        if (!remoteDeleted &&
            current.isNotEmpty &&
            row['updated_at'] != current.first['updated_at']) {
          await database.update(
            'movements',
            {'remote_id': remote['_id'] as String},
            where: 'account_id = ? AND local_id = ?',
            whereArgs: [accountId, localId],
          );
        }
      } catch (error) {
        final attempts = (row['attempts'] as int) + 1;
        final delaySeconds =
            min(3600, 5 * pow(2, min(attempts - 1, 10)).toInt());
        await database.update(
          'movements',
          {
            'attempts': attempts,
            'retry_at': DateTime.now()
                .add(Duration(seconds: delaySeconds))
                .millisecondsSinceEpoch,
          },
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, row['local_id']],
        );
        nextRetryAt = DateTime.now().add(Duration(seconds: delaySeconds));
        rethrow;
      }
    }
  }

  Future<void> _pullRemote() async {
    final accountId = await _requiredAccountId();
    final response = await _request(
      (token) => http
          .get(_movementUri('', sync: true), headers: _headers(token))
          .timeout(ApiConfig.requestTimeout),
    );
    final remoteMovements = _check(response) as List;
    final database = await _database;
    for (final value in remoteMovements) {
      final remote = Map<String, Object?>.from(value as Map);
      final remoteId = remote['_id'] as String;
      final localId = remote['clientId'] as String? ?? remoteId;
      final rows = await database.query(
        'movements',
        columns: ['pending_action'],
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, localId],
        limit: 1,
      );
      if (rows.isNotEmpty && rows.first['pending_action'] != null) continue;
      remote['id'] = localId;
      final deleted = remote['deletedAt'] != null;
      await database.insert(
        'movements',
        {
          'local_id': localId,
          'account_id': accountId,
          'remote_id': remoteId,
          'server_version': remote['version'] as int? ?? 1,
          'encrypted_payload': await _encrypt(remote),
          'deleted': deleted ? 1 : 0,
          'pending_action': null,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': remote['clientUpdatedAt'] as String? ??
              DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> _pushPendingTransfers() async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'transfers',
      where:
          "account_id = ? AND pending_action IN ('upsert', 'delete', 'reverse') AND retry_at <= ?",
      whereArgs: [accountId, DateTime.now().millisecondsSinceEpoch],
      orderBy: 'updated_at ASC',
    );
    for (final row in rows) {
      try {
        final action = row['pending_action'] as String;
        final localId = row['local_id'] as String;
        final remoteId = row['remote_id'] as String?;
        http.Response response;
        if (action == 'delete') {
          if (remoteId != null) {
            response = await _request(
              (token) => http
                  .delete(_transferUri(remoteId), headers: _headers(token))
                  .timeout(ApiConfig.requestTimeout),
            );
            if (response.statusCode >= 300 && response.statusCode != 404) {
              _check(response);
            }
          }
          await database.update(
            'transfers',
            {'pending_action': null, 'attempts': 0, 'retry_at': 0},
            where: 'account_id = ? AND local_id = ?',
            whereArgs: [accountId, localId],
          );
          continue;
        }

        final payload = await _decrypt(row['encrypted_payload'] as String);
        payload.remove('id');
        payload.remove('reversedAt');
        payload.remove('deletedAt');
        if (action == 'reverse') {
          if (remoteId != null) {
            response = await _request(
              (token) => http
                  .post(
                    _transferUri('$remoteId/reverse'),
                    headers: _headers(token),
                  )
                  .timeout(ApiConfig.requestTimeout),
            );
          } else {
            payload['clientId'] = localId;
            response = await _request(
              (token) => http
                  .post(
                    _transferUri(''),
                    headers: _headers(token),
                    body: jsonEncode(payload),
                  )
                  .timeout(ApiConfig.requestTimeout),
            );
            final created = _check(response) as Map;
            response = await _request(
              (token) => http
                  .post(
                    _transferUri('${created['_id']}/reverse'),
                    headers: _headers(token),
                  )
                  .timeout(ApiConfig.requestTimeout),
            );
          }
        } else if (remoteId == null) {
          payload['clientId'] = localId;
          response = await _request(
            (token) => http
                .post(
                  _transferUri(''),
                  headers: _headers(token),
                  body: jsonEncode(payload),
                )
                .timeout(ApiConfig.requestTimeout),
          );
        } else {
          payload['baseVersion'] = row['server_version'];
          response = await _request(
            (token) => http
                .put(
                  _transferUri(remoteId),
                  headers: _headers(token),
                  body: jsonEncode(payload),
                )
                .timeout(ApiConfig.requestTimeout),
          );
        }

        if (response.statusCode == 409 &&
            action == 'upsert' &&
            remoteId != null) {
          final responseBody = Map<String, Object?>.from(
            jsonDecode(response.body) as Map,
          );
          final current = responseBody['current'];
          if (current is! Map) _check(response);
          final remotePayload = Map<String, Object?>.from(current as Map);
          final localPayload = Map<String, Object?>.from(payload)
            ..['id'] = localId;
          final now = DateTime.now().toUtc().toIso8601String();
          var recordedConflict = false;
          await database.transaction((txn) async {
            final changed = await txn.update(
              'transfers',
              {
                'pending_action': 'conflict',
                'attempts': 0,
                'retry_at': 0,
                'updated_at': now,
              },
              where: 'account_id = ? AND local_id = ? AND updated_at = ?',
              whereArgs: [accountId, localId, row['updated_at']],
            );
            if (changed != 1) return;
            await txn.insert(
              'transfer_conflicts',
              {
                'account_id': accountId,
                'local_id': localId,
                'encrypted_payload': await _encrypt({
                  'local': localPayload,
                  'remote': remotePayload,
                }),
                'created_at': now,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            recordedConflict = true;
          });
          if (recordedConflict) {
            syncError =
                'Una transferencia cambió en otro dispositivo. Ambas versiones se guardaron cifradas para que elijas cuál conservar.';
          }
          continue;
        }

        final remote = _check(response) as Map;
        final updatedPayload = Map<String, Object?>.from(remote)
          ..['id'] = localId;
        await database.update(
          'transfers',
          {
            'remote_id': remote['_id'] as String,
            'server_version': (remote['version'] as num?)?.toInt() ?? 1,
            'encrypted_payload': await _encrypt(updatedPayload),
            'deleted': remote['deletedAt'] == null ? 0 : 1,
            'pending_action': null,
            'attempts': 0,
            'retry_at': 0,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'account_id = ? AND local_id = ? AND updated_at = ?',
          whereArgs: [accountId, localId, row['updated_at']],
        );
      } catch (error) {
        final attempts = (row['attempts'] as int) + 1;
        final delaySeconds =
            min(3600, 5 * pow(2, min(attempts - 1, 10)).toInt());
        await database.update(
          'transfers',
          {
            'attempts': attempts,
            'retry_at': DateTime.now()
                .add(Duration(seconds: delaySeconds))
                .millisecondsSinceEpoch,
          },
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, row['local_id']],
        );
        nextRetryAt = DateTime.now().add(Duration(seconds: delaySeconds));
        rethrow;
      }
    }
  }

  Future<void> _pullRemoteTransfers() async {
    final accountId = await _requiredAccountId();
    final response = await _request(
      (token) => http
          .get(_transferUri('', sync: true), headers: _headers(token))
          .timeout(ApiConfig.requestTimeout),
    );
    final remoteTransfers = _check(response) as List;
    final database = await _database;
    for (final value in remoteTransfers) {
      final remote = Map<String, Object?>.from(value as Map);
      final remoteId = remote['_id'] as String;
      final localId = remote['clientId'] as String? ?? remoteId;
      final rows = await database.query(
        'transfers',
        columns: ['pending_action'],
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, localId],
        limit: 1,
      );
      if (rows.isNotEmpty && rows.first['pending_action'] != null) continue;
      remote['id'] = localId;
      await database.insert(
        'transfers',
        {
          'local_id': localId,
          'account_id': accountId,
          'remote_id': remoteId,
          'server_version': (remote['version'] as num?)?.toInt() ?? 1,
          'encrypted_payload': await _encrypt(remote),
          'deleted': remote['deletedAt'] == null ? 0 : 1,
          'pending_action': null,
          'attempts': 0,
          'retry_at': 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> _pushPendingGoalEntries() async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'goal_entries',
      where:
          "account_id = ? AND pending_action IN ('upsert', 'edit', 'reverse') AND retry_at <= ?",
      whereArgs: [accountId, DateTime.now().millisecondsSinceEpoch],
      orderBy: 'updated_at ASC',
    );
    for (final row in rows) {
      try {
        final localId = row['local_id'] as String;
        final goalId = row['goal_id'] as String;
        final action = row['pending_action'] as String;
        final payload = await _decrypt(row['encrypted_payload'] as String);
        final String targetRemoteId =
            payload['targetRemoteId'] as String? ?? '';
        final Map<String, Object?> request;
        final Future<http.Response> Function(String) send;
        if (action == 'edit') {
          request = {
            'clientId': payload['clientId'],
            'baseVersion': payload['baseVersion'],
            'operation': payload['operation'],
            'kind': payload['kind'],
            'amount': payload['amount'],
            'date': payload['date'],
            'note': payload['note'],
            if (payload['linkedMovementId'] != null)
              'linkedMovementId': payload['linkedMovementId'],
          };
          send = (token) => http
              .put(
                _goalEntryUri(goalId, targetRemoteId),
                headers: _headers(token),
                body: jsonEncode(request),
              )
              .timeout(ApiConfig.requestTimeout);
        } else if (action == 'reverse') {
          request = {
            'clientId': payload['clientId'],
            'baseVersion': payload['baseVersion'],
            'date': payload['date'],
            'note': payload['note'],
          };
          send = (token) => http
              .post(
                _goalEntryUri(goalId, targetRemoteId, reverse: true),
                headers: _headers(token),
                body: jsonEncode(request),
              )
              .timeout(ApiConfig.requestTimeout);
        } else {
          request = Map<String, Object?>.from(payload)
            ..remove('id')
            ..remove('goalId')
            ..remove('pending')
            ..remove('conflicted')
            ..remove('version')
            ..remove('supersededAt')
            ..remove('supersedes')
            ..remove('reversedAt')
            ..remove('reversalOf')
            ..remove('baseVersion')
            ..remove('targetRemoteId')
            ..remove('originalLocalId')
            ..remove('pendingOriginal')
            ..remove('optimisticDelta')
            ..remove('conflictedAction')
            ..remove('cacheReconciled')
            ..remove('syncIssue');
          send = (token) => http
              .post(
                _goalEntriesUri(goalId),
                headers: _headers(token),
                body: jsonEncode(request),
              )
              .timeout(ApiConfig.requestTimeout);
        }
        if (targetRemoteId.isEmpty && action != 'upsert') {
          throw StateError('No se encontró el registro remoto a modificar.');
        }
        final response = await _request(send);
        if (response.statusCode >= 400 && response.statusCode < 500) {
          final conflictPayload = Map<String, Object?>.from(payload)
            ..['conflicted'] = true
            ..['conflictedAction'] = action
            ..['syncIssue'] = 'API: ${response.statusCode}';
          await database.update(
            'goal_entries',
            {
              'encrypted_payload': await _encrypt(conflictPayload),
              'pending_action': 'conflict',
              'attempts': 0,
              'retry_at': 0,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            where: 'account_id = ? AND local_id = ? AND updated_at = ?',
            whereArgs: [accountId, localId, row['updated_at']],
          );
          continue;
        }
        final result = Map<String, Object?>.from(_check(response) as Map);
        final remote = Map<String, Object?>.from(result['entry'] as Map)
          ..['id'] = localId
          ..['goalId'] = goalId;
        final remoteId = remote['_id'] as String;
        await database.update(
          'goal_entries',
          {
            'remote_id': remoteId,
            'encrypted_payload': await _encrypt(remote),
            'pending_action': null,
            'attempts': 0,
            'retry_at': 0,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'account_id = ? AND local_id = ? AND updated_at = ?',
          whereArgs: [accountId, localId, row['updated_at']],
        );
      } catch (error) {
        final attempts = (row['attempts'] as int) + 1;
        final delaySeconds =
            min(3600, 5 * pow(2, min(attempts - 1, 10)).toInt());
        await database.update(
          'goal_entries',
          {
            'attempts': attempts,
            'retry_at': DateTime.now()
                .add(Duration(seconds: delaySeconds))
                .millisecondsSinceEpoch,
          },
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, row['local_id']],
        );
        nextRetryAt = DateTime.now().add(Duration(seconds: delaySeconds));
        rethrow;
      }
    }
  }

  Future<void> _pushPendingGoalReservations() async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final rows = await database.query(
      'goal_reservations',
      where:
          "account_id = ? AND pending_action IN ('upsert', 'delete') AND retry_at <= ?",
      whereArgs: [accountId, DateTime.now().millisecondsSinceEpoch],
      orderBy: 'updated_at ASC',
    );
    for (final row in rows) {
      final goalId = row['goal_id'] as String;
      final accountRef = row['account_ref'] as String;
      final action = row['pending_action'] as String;
      final payload = await _decrypt(row['encrypted_payload'] as String);
      try {
        final response = action == 'delete'
            ? await _request(
                (token) => http
                    .delete(
                      _goalReservationUri(goalId, accountRef),
                      headers: _headers(token),
                    )
                    .timeout(ApiConfig.requestTimeout),
              )
            : await _request(
                (token) => http
                    .put(
                      _goalReservationUri(goalId, accountRef),
                      headers: _headers(token),
                      body: jsonEncode({'amount': payload['amount']}),
                    )
                    .timeout(ApiConfig.requestTimeout),
              );
        if (response.statusCode >= 400 && response.statusCode < 500) {
          final conflictPayload = Map<String, Object?>.from(payload)
            ..['conflicted'] = true
            ..['syncIssue'] = 'API: ${response.statusCode}';
          await database.update(
            'goal_reservations',
            {
              'encrypted_payload': await _encrypt(conflictPayload),
              'pending_action': 'conflict',
              'attempts': 0,
              'retry_at': 0,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            where:
                'account_id = ? AND goal_id = ? AND account_ref = ? AND updated_at = ?',
            whereArgs: [accountId, goalId, accountRef, row['updated_at']],
          );
          continue;
        }
        _check(response);
        if (action == 'delete') {
          await database.delete(
            'goal_reservations',
            where:
                'account_id = ? AND goal_id = ? AND account_ref = ? AND updated_at = ?',
            whereArgs: [accountId, goalId, accountRef, row['updated_at']],
          );
        } else {
          final remote = Map<String, Object?>.from(
            _check(response) as Map,
          )
            ..['id'] = '${goalId}_$accountRef'
            ..['goalId'] = goalId
            ..['accountId'] = accountRef;
          await database.update(
            'goal_reservations',
            {
              'encrypted_payload': await _encrypt(remote),
              'pending_action': null,
              'attempts': 0,
              'retry_at': 0,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            where:
                'account_id = ? AND goal_id = ? AND account_ref = ? AND updated_at = ?',
            whereArgs: [accountId, goalId, accountRef, row['updated_at']],
          );
        }
      } catch (error) {
        final attempts = (row['attempts'] as int) + 1;
        final delaySeconds =
            min(3600, 5 * pow(2, min(attempts - 1, 10)).toInt());
        await database.update(
          'goal_reservations',
          {
            'attempts': attempts,
            'retry_at': DateTime.now()
                .add(Duration(seconds: delaySeconds))
                .millisecondsSinceEpoch,
          },
          where: 'account_id = ? AND goal_id = ? AND account_ref = ?',
          whereArgs: [accountId, goalId, accountRef],
        );
        nextRetryAt = DateTime.now().add(Duration(seconds: delaySeconds));
        rethrow;
      }
    }
  }

  Future<void> _pullGoalRecords() async {
    final response = await _request(
      (token) => http
          .get(_financeUri('goal'), headers: _headers(token))
          .timeout(ApiConfig.requestTimeout),
    );
    final records = (_check(response) as List)
        .map((item) => Map<String, Object?>.from(item as Map))
        .toList();
    await _cacheRecords('goal', records);
    final accountId = await _requiredAccountId();
    final database = await _database;
    final conflicts = await database.query(
      'goal_entries',
      columns: ['local_id', 'encrypted_payload'],
      where: "account_id = ? AND pending_action = 'conflict'",
      whereArgs: [accountId],
    );
    for (final conflict in conflicts) {
      final payload = await _decrypt(conflict['encrypted_payload'] as String);
      if (payload.containsKey('optimisticDelta')) {
        payload['cacheReconciled'] = true;
        await database.update(
          'goal_entries',
          {'encrypted_payload': await _encrypt(payload)},
          where: 'account_id = ? AND local_id = ? AND pending_action = ?',
          whereArgs: [accountId, conflict['local_id'], 'conflict'],
        );
      }
    }
  }

  Future<void> _pullGoalReservations() async {
    final goals = await _cachedRecords('goal');
    if (goals == null) return;
    for (final goal in goals) {
      final goalId = goal['_id'];
      if (goalId is String) await goalReservations(goalId);
    }
  }

  Future<http.Response> _request(
    Future<http.Response> Function(String token) request,
  ) async {
    var token = await (_accessTokenProvider?.call() ?? _auth.accessToken);
    token ??= await _refreshSession();
    var response = await request(token);
    if (response.statusCode == 401) {
      token = await _refreshSession();
      response = await request(token);
      if (response.statusCode == 401) {
        await _onSessionExpired();
        throw const SessionExpiredException('La sesión venció. Inicia sesión.');
      }
    }
    return response;
  }

  Future<String> _refreshSession() async {
    try {
      return await _auth.refreshAccessToken();
    } on SessionExpiredException {
      await _onSessionExpired();
      rethrow;
    }
  }

  dynamic _check(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('API: ${response.statusCode}');
    }
    return response.body.isEmpty ? null : jsonDecode(response.body);
  }

  Uri _movementUri(String id, {bool sync = false}) {
    final uri = _endpoint('/api/movements${id.isEmpty ? '' : '/$id'}');
    return sync ? uri.replace(queryParameters: {'sync': 'true'}) : uri;
  }

  Uri _transferUri(String id, {bool sync = false}) {
    final uri = _endpoint('/api/transfers${id.isEmpty ? '' : '/$id'}');
    return sync ? uri.replace(queryParameters: {'sync': 'true'}) : uri;
  }

  Uri _goalEntriesUri(String goalId) => _endpoint('/api/goals/$goalId/entries');

  Uri _goalEntryUri(String goalId, String entryId, {bool reverse = false}) =>
      _endpoint(
        '/api/goals/$goalId/entries/$entryId${reverse ? '/reverse' : ''}',
      );

  Uri _goalReservationsUri(String goalId) =>
      _endpoint('/api/goals/$goalId/reservations');

  Uri _goalReservationUri(String goalId, String accountId) =>
      _endpoint('/api/goals/$goalId/reservations/$accountId');

  Uri _financeUri(String type, [String id = '']) =>
      _endpoint('/api/finance/$type${id.isEmpty ? '' : '/$id'}');

  Uri _endpoint(String path) {
    final base = _apiBaseUri;
    if (base == null) return ApiConfig.endpoint(path);
    return base.replace(path: '${base.path}$path');
  }

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Future<String> _requiredAccountId() async =>
      await (_accountIdProvider?.call() ?? _auth.userId) ??
      (throw const AuthException('Inicia sesión para continuar.'));

  Future<bool> _isOnline() async {
    final onlineProvider = _onlineProvider;
    if (onlineProvider != null) return onlineProvider();
    final connectivity = await Connectivity().checkConnectivity();
    return connectivity.any((result) => result != ConnectivityResult.none);
  }

  Future<void> close() async {
    await (await _database).close();
  }

  String _newId() => List<int>.generate(16, (_) => Random.secure().nextInt(256))
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();

  String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
