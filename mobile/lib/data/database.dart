import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/movement.dart';
import 'api_config.dart';
import 'auth_service.dart';

class FinanceDatabase {
  static const _encryptionKey = 'financontrol.localDataKey';
  static final _algorithm = AesGcm.with256bits();

  final AuthService _auth;
  final Future<void> Function() _onSessionExpired;
  final FlutterSecureStorage _secureStorage;
  late final Future<Database> _database = _openDatabase();
  Future<void>? _syncInFlight;
  DateTime? nextRetryAt;
  String? syncError;

  FinanceDatabase(
    this._auth, {
    required Future<void> Function() onSessionExpired,
    FlutterSecureStorage? secureStorage,
  })  : _onSessionExpired = onSessionExpired,
        _secureStorage = secureStorage ?? const FlutterSecureStorage();

  Future<Database> _openDatabase() async {
    final directory = await getDatabasesPath();
    return openDatabase(
      p.join(directory, 'financontrol.db'),
      version: 2,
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
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE movements ADD COLUMN server_version INTEGER NOT NULL DEFAULT 1',
          );
        }
      },
    );
  }

  Future<SecretKey> _key() async {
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

  Future<List<Map<String, Object?>>> records(String type) async {
    final response = await _request(
      (token) => http
          .get(_financeUri(type), headers: _headers(token))
          .timeout(ApiConfig.requestTimeout),
    );
    final result = _check(response) as List;
    return result
        .map((item) => Map<String, Object?>.from(item as Map))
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
        final accountId = await _requiredAccountId();
        final pending = await (await _database).rawQuery(
          'SELECT COUNT(*) AS count FROM movements WHERE account_id = ? AND pending_action IS NOT NULL AND retry_at <= ?',
          [accountId, DateTime.now().millisecondsSinceEpoch],
        );
        if ((pending.first['count'] as int) == 0) break;
      }
      await _pullRemote();
      final pending = await (await _database).rawQuery(
        'SELECT COUNT(*) AS count, MIN(retry_at) AS retry_at FROM movements WHERE account_id = ? AND pending_action IS NOT NULL',
        [await _requiredAccountId()],
      );
      if ((pending.first['count'] as int) > 0) {
        final retryAt = pending.first['retry_at'] as int?;
        nextRetryAt = retryAt == null
            ? DateTime.now().add(const Duration(seconds: 5))
            : DateTime.fromMillisecondsSinceEpoch(retryAt);
        syncError =
            'Hay cambios pendientes. Se conservaron en este dispositivo y se reintentarán automáticamente.';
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

  Future<http.Response> _request(
    Future<http.Response> Function(String token) request,
  ) async {
    var token = await _auth.accessToken;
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
    final uri = ApiConfig.endpoint('/api/movements${id.isEmpty ? '' : '/$id'}');
    return sync ? uri.replace(queryParameters: {'sync': 'true'}) : uri;
  }

  Uri _financeUri(String type, [String id = '']) =>
      ApiConfig.endpoint('/api/finance/$type${id.isEmpty ? '' : '/$id'}');

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Future<String> _requiredAccountId() async =>
      await _auth.userId ??
      (throw const AuthException('Inicia sesión para continuar.'));

  String _newId() => List<int>.generate(16, (_) => Random.secure().nextInt(256))
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}
