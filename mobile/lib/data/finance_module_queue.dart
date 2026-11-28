part of 'database.dart';

// Reference-bearing drafts stay in the management view until the server
// assigns their permanent ID. Never send a draft ID to a ledger endpoint.
const _referenceFinanceTypes = {'account', 'card', 'goal'};
const _queuedFinanceTypes = {
  'category', 'budget', 'debt', 'recurring', 'settings',
  ..._referenceFinanceTypes,
};
const _financeQueueTable = 'finance_module_queue';
const _financeCacheTable = 'finance_records_cache';
const _financeQueueKey = 'account_id = ? AND type = ? AND local_id = ?';

Future<void> _createFinanceModuleQueue(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE finance_module_queue (
      account_id TEXT NOT NULL,
      type TEXT NOT NULL,
      local_id TEXT NOT NULL,
      remote_id TEXT,
      base_version INTEGER NOT NULL,
      mutation_id TEXT NOT NULL,
      action TEXT NOT NULL,
      encrypted_payload TEXT NOT NULL,
      state TEXT NOT NULL DEFAULT 'pending',
      attempted INTEGER NOT NULL DEFAULT 0,
      attempts INTEGER NOT NULL DEFAULT 0,
      retry_at INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (account_id, type, local_id)
    )
  ''');
  await db.execute('CREATE INDEX finance_module_queue_ready ON '
      'finance_module_queue(account_id, state, retry_at)');
}

class FinanceModulePending {
  const FinanceModulePending({
    required this.type,
    required this.id,
    required this.action,
    required this.state,
    required this.attempted,
    required this.local,
    this.remote,
    this.message,
  });

  final String type;
  final String id;
  final String action;
  final String state;
  final bool attempted;
  final Map<String, Object?> local;
  final Map<String, Object?>? remote;
  final String? message;

  bool get requiresReview => state == 'review';
  bool get canKeepLocal => requiresReview && remote != null &&
      remote!['deletedAt'] == null && remote!['version'] is int &&
      action != 'create';
}

bool _financeText(Object? value, int max) =>
    value is String && value.trim().isNotEmpty && value.length <= max;
bool _financeInteger(Object? value, {int minimum = 0}) =>
    value is int && value >= minimum && value <= 9007199254740991;
bool _financeDate(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return false;
  }
  final parsed = DateTime.tryParse(value);
  return parsed != null && parsed.toIso8601String().substring(0, 10) == value;
}

bool _financeOptionalText(Object? value, int max) =>
    value == null || (value is String && value.length <= max);
bool _financeOptionalEnum(Object? value, Set<String> allowed) =>
    value == null || allowed.contains(value);
bool _financeOptionalDate(Object? value) =>
    value == null || value == '' || _financeDate(value);
bool _financeDay(Object? value) => value is int && value >= 1 && value <= 31;
bool _financeBankMetadata(Map<String, Object?> data) =>
    _financeOptionalText(data['alias'], 80) &&
    _financeOptionalEnum(data['institution'], {'other', 'nequi', 'bancolombia', 'nu'}) &&
    (data['last4'] == null || data['last4'] == '' ||
        (data['last4'] is String && RegExp(r'^\d{4}$').hasMatch(data['last4'] as String))) &&
    (data['archived'] == null || data['archived'] is bool);

bool _validFinanceModuleData(String type, Map<String, Object?> data) {
  final name = data['name'];
  final allowed = switch (type) {
    'category' => {'name', 'kind'},
    'account' => {'name', 'alias', 'institution', 'kind', 'last4',
        'initialBalance', 'verifiedBalance', 'verifiedOn', 'archived'},
    'card' => {'name', 'alias', 'institution', 'last4', 'creditLimit',
        'closingDay', 'dueDay', 'archived'},
    'goal' => {'name', 'targetAmount', 'savedAmount', 'monthlyContribution',
        'targetDate', 'startsOn', 'description', 'priority', 'status', 'icon'},
    'budget' => {'name', 'amount', 'period', 'category', 'startsOn', 'endsOn'},
    'debt' => {'name', 'totalAmount', 'remainingAmount', 'dueDate'},
    'recurring' => {'name', 'amount', 'category', 'frequency', 'nextDate', 'enabled'},
    'settings' => {'theme', 'displayName'},
    _ => <String>{},
  };
  if (!data.keys.every(allowed.contains)) return false;
  return switch (type) {
    'category' => _financeText(name, 80) &&
        const {'income', 'expense', 'both'}.contains(data['kind']),
    'account' => _financeText(name, 80) && _financeBankMetadata(data) &&
        const {'cash', 'checking', 'savings', 'debit', 'wallet', 'other'}.contains(data['kind']) &&
        _financeInteger(data['initialBalance']) &&
        (data['verifiedBalance'] == null
            ? data['verifiedOn'] == null || data['verifiedOn'] == ''
            : _financeInteger(data['verifiedBalance']) && _financeDate(data['verifiedOn'])),
    'card' => _financeText(name, 80) && _financeBankMetadata(data) &&
        _financeInteger(data['creditLimit']) && _financeDay(data['closingDay']) &&
        _financeDay(data['dueDay']),
    'goal' => _financeText(name, 120) &&
        _financeInteger(data['targetAmount'], minimum: 1) &&
        _financeInteger(data['savedAmount']) &&
        (data['monthlyContribution'] == null || _financeInteger(data['monthlyContribution'])) &&
        _financeOptionalDate(data['startsOn']) && data['targetDate'] is String && _financeOptionalDate(data['targetDate']) &&
        (data['startsOn'] == null || data['startsOn'] == '' ||
            data['targetDate'] == null || data['targetDate'] == '' ||
            (data['startsOn'] as String).compareTo(data['targetDate'] as String) <= 0) &&
        _financeOptionalText(data['description'], 500) &&
        _financeOptionalEnum(data['priority'], {'low', 'normal', 'high'}) &&
        _financeOptionalEnum(data['status'], {'active', 'paused', 'archived'}) &&
        _financeOptionalEnum(data['icon'], {'general', 'laptop', 'phone', 'motorcycle',
            'travel', 'home', 'education', 'emergency', 'investment', 'debt'}),
    'budget' => _financeText(name, 120) &&
        _financeInteger(data['amount'], minimum: 1) &&
        const {'weekly', 'fortnightly', 'monthly', 'custom'}.contains(data['period']) &&
        _financeDate(data['startsOn']) &&
        (data['period'] == 'custom'
            ? _financeDate(data['endsOn']) &&
                (data['endsOn'] as String).compareTo(data['startsOn'] as String) >= 0
            : data['endsOn'] == null || data['endsOn'] == '') &&
        (data['category'] == null || data['category'] == '' || _financeText(data['category'], 80)),
    'debt' => _financeText(name, 120) &&
        _financeInteger(data['totalAmount'], minimum: 1) &&
        _financeInteger(data['remainingAmount']) &&
        (data['remainingAmount'] as int) <= (data['totalAmount'] as int) &&
        (data['dueDate'] == '' || _financeDate(data['dueDate'])),
    'recurring' => _financeText(name, 120) &&
        _financeInteger(data['amount'], minimum: 1) &&
        _financeText(data['category'], 80) &&
        const {'weekly', 'fortnightly', 'monthly'}.contains(data['frequency']) &&
        _financeDate(data['nextDate']) && data['enabled'] is bool,
    'settings' => const {'system', 'dark', 'light'}.contains(data['theme']) &&
        (data['displayName'] == '' || _financeText(data['displayName'], 80)),
    _ => false,
  };
}

extension FinanceModuleQueue on FinanceDatabase {
  bool supportsOfflineRecord(String type) => _queuedFinanceTypes.contains(type);

  /// Admin screens may display drafts. Accounting screens use records(),
  /// which returns only confirmed accounts/cards/goals with permanent IDs.
  Future<List<Map<String, Object?>>> financeModuleManagementRecords(String type) =>
      _queuedModuleRecords(type);

  Future<List<Map<String, Object?>>> financeModuleLocalRecords(String type) async {
    if (!supportsOfflineRecord(type)) throw ArgumentError('Módulo no válido.');
    final accountId = await _requiredAccountId();
    final db = await _database;
    final result = await db.transaction((txn) => _moduleLocalView(txn, accountId, type));
    if (accountId != await _requiredAccountId()) {
      throw const AuthException('La cuenta activa cambió.');
    }
    return result;
  }

  Future<void> retryFinanceModuleWrites() async {
    final accountId = await _requiredAccountId();
    await (await _database).update(_financeQueueTable, {'retry_at': 0},
        where: "account_id = ? AND state = 'pending'", whereArgs: [accountId]);
  }


  Future<T> _serializeFinanceNetwork<T>(Future<T> Function() work) async {
    final previous = _financeNetworkTail;
    final done = Completer<void>();
    _financeNetworkTail = done.future;
    await previous;
    try {
      return await work();
    } finally {
      done.complete();
    }
  }

  Future<List<Map<String, Object?>>?> _readModuleCache(
    DatabaseExecutor db, String accountId, String type,
  ) async {
    final rows = await db.query(_financeCacheTable,
        columns: ['encrypted_payload'], where: 'account_id = ? AND type = ?',
        whereArgs: [accountId, type], limit: 1);
    if (rows.isEmpty) return null;
    final decoded = await _decrypt(rows.single['encrypted_payload'] as String);
    return (decoded['records'] as List)
        .map((record) => Map<String, Object?>.from(record as Map)).toList();
  }

  Future<void> _writeModuleCache(DatabaseExecutor db, String accountId,
      String type, List<Map<String, Object?>> records) async {
    if (type == 'goal') {
      await _preserveQueuedGoalLedger(db, accountId, records);
      await _mergeCachedGoalMilestones(db, accountId, records);
    }
    await db.insert(_financeCacheTable, {
      'account_id': accountId,
      'type': type,
      'encrypted_payload': await _encrypt({'records': records}),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // Metadata reads and edits must not erase an optimistic ledger balance.
  // The ordinary ledger reconciliation path remains authoritative after push.
  Future<void> _preserveQueuedGoalLedger(DatabaseExecutor db, String accountId,
      List<Map<String, Object?>> records) async {
    final pending = await db.query('goal_entries', columns: ['goal_id'],
        where: "account_id = ? AND pending_action IN ('upsert', 'edit', 'reverse')",
        whereArgs: [accountId]);
    final ids = pending.map((row) => row['goal_id']).toSet();
    if (ids.isEmpty) return;
    final previous = await _readModuleCache(db, accountId, 'goal');
    if (previous == null) return;
    for (final record in records) {
      if (!ids.contains(record['_id'])) continue;
      final old = previous.where((item) => item['_id'] == record['_id']).firstOrNull;
      if (old == null) continue;
      final oldData = old['data'] as Map;
      final data = Map<String, Object?>.from(record['data'] as Map);
      data['savedAmount'] = oldData['savedAmount'];
      record['data'] = data;
    }
  }

  Future<void> _applyModuleServerRecord(DatabaseExecutor db, String accountId,
      String type, String? remoteId, Map<String, Object?>? record) async {
    final existing = await _readModuleCache(db, accountId, type) ?? <Map<String, Object?>>[];
    final id = record?['_id'] ?? remoteId;
    existing.removeWhere((entry) => entry['_id'] == id);
    if (record != null && record['deletedAt'] == null) existing.insert(0, record);
    await _writeModuleCache(db, accountId, type, existing);
  }

  Future<List<Map<String, Object?>>> _moduleQueueRows(DatabaseExecutor db,
      String accountId, String type) => db.query(_financeQueueTable,
      where: 'account_id = ? AND type = ?', whereArgs: [accountId, type],
      orderBy: 'updated_at DESC, local_id');

  Future<List<Map<String, Object?>>> _moduleLocalView(
      DatabaseExecutor db, String accountId, String type) async {
    final records = await _readModuleCache(db, accountId, type) ?? <Map<String, Object?>>[];
    final rows = await _moduleQueueRows(db, accountId, type);
    for (final row in rows.reversed) {
      final id = row['local_id'];
      final payload = await _decrypt(row['encrypted_payload'] as String);
      final confirmed = records.where((record) => record['_id'] == id).firstOrNull;
      records.removeWhere((record) => record['_id'] == id);
      if (row['action'] == 'delete') continue;
      final data = Map<String, Object?>.from(payload['data'] as Map);
      if (type == 'goal' && confirmed != null) {
        final ledger = confirmed['data'] as Map;
        data['savedAmount'] = ledger['savedAmount'];
        data['milestones'] = ledger['milestones'];
        data['milestoneVersion'] = ledger['milestoneVersion'];
      }
      records.insert(0, {
        ...?confirmed,
        '_id': id,
        'type': type,
        'version': row['base_version'],
        'data': data,
        if (_referenceFinanceTypes.contains(type)) 'confirmedRecord': confirmed,
        'localPending': true,
        'localReview': row['state'] == 'review',
      });
    }
    return records;
  }

  Future<List<Map<String, Object?>>> _queuedModuleRecords(String type,
      {bool includePending = true}) async {
    final accountId = await _requiredAccountId();
    final db = await _database;
    final queued = await _moduleQueueRows(db, accountId, type);
    // No network wait after a local write, including during Render cold start.
    if (queued.isNotEmpty || !await _isOnline()) {
      final hasCache = await _readModuleCache(db, accountId, type) != null;
      recordsCacheNotice = queued.isNotEmpty
          ? 'Cambios locales pendientes de sincronizar. Revisa su estado en Finanzas.'
          : hasCache
              ? 'Sin conexión: se muestran los registros disponibles en este dispositivo.'
              : 'Sin conexión y sin una copia previa del servidor. Puedes crear registros locales.';
    } else {
      try {
        await _serializeFinanceNetwork(() async {
          final response = await _request((token) => http.get(_financeUri(type),
              headers: _headers(token)).timeout(ApiConfig.requestTimeout),
              accountId: accountId);
          final records = (_check(response) as List)
              .map((record) => Map<String, Object?>.from(record as Map)).toList();
          await db.transaction((txn) => _writeModuleCache(txn, accountId, type, records));
        });
        recordsCacheNotice = null;
      } catch (error) {
        final recoverable = error is SocketException || error is TimeoutException ||
            error is HttpException || error is HandshakeException ||
            error is http.ClientException || RegExp(r'API: 5\d\d').hasMatch(error.toString());
        if (!recoverable || error is SessionExpiredException) rethrow;
        recordsCacheNotice = 'Servidor no disponible: se muestran los registros locales.';
      }
    }
    if (accountId != await _requiredAccountId()) {
      throw const AuthException('La cuenta activa cambió.');
    }
    final result = includePending
        ? await db.transaction((txn) => _moduleLocalView(txn, accountId, type))
        : await _readModuleCache(db, accountId, type) ?? <Map<String, Object?>>[];
    if (accountId != await _requiredAccountId()) {
      throw const AuthException('La cuenta activa cambió.');
    }
    return result;
  }

  Future<void> _queueModuleWrite(String type, String? id,
      Map<String, Object?>? data, int? expectedVersion) async {
    if (!_queuedFinanceTypes.contains(type)) throw ArgumentError('Módulo no válido.');
    if (data != null && !_validFinanceModuleData(type, data)) {
      throw const FormatException('Los datos del módulo no son válidos.');
    }
    if (id == null && data == null) throw ArgumentError('Registro no válido.');
    if (type == 'goal' && data != null && (id == null || id.startsWith('draft-')) && data['savedAmount'] != 0) {
      throw const FormatException('Registra el ahorro mediante aportes, no al crear la meta.');
    }
    if (_referenceFinanceTypes.contains(type) && data == null &&
        id != null && !id.startsWith('draft-')) {
      throw StateError('Archiva el registro para conservar sus movimientos y su historial.');
    }
    final accountId = await _requiredAccountId();
    final db = await _database;
    final localId = id ?? 'draft-${_newId()}';
    final args = [accountId, type, localId];
    await db.transaction((txn) async {
      final queued = await txn.query(_financeQueueTable,
          where: _financeQueueKey, whereArgs: args, limit: 1);
      if (queued.isNotEmpty) {
        final row = queued.single;
        if (row['state'] != 'pending' || row['attempted'] == 1) {
          throw StateError('Este cambio ya se envió o necesita revisión. Sincroniza o resuelve antes de editarlo.');
        }
        if (expectedVersion != null && expectedVersion != row['base_version']) {
          throw StateError('Actualiza el registro antes de modificarlo.');
        }
        if (row['action'] == 'delete') {
          throw StateError('Este registro está pendiente de eliminación.');
        }
        if (data == null && row['action'] == 'create') {
          await txn.delete(_financeQueueTable, where: _financeQueueKey, whereArgs: args);
          return;
        }
        final payload = await _decrypt(row['encrypted_payload'] as String);
        await txn.update(_financeQueueTable, {
          'action': data == null ? 'delete' : row['action'],
          'encrypted_payload': await _encrypt({
            ...payload, if (data != null) 'data': data,
          }),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, where: _financeQueueKey, whereArgs: args);
        return;
      }
      Map<String, Object?>? original;
      if (id != null) {
        final cached = await _readModuleCache(txn, accountId, type) ?? <Map<String, Object?>>[];
        for (final record in cached) {
          if (record['_id'] == id) { original = record; break; }
        }
        if (original == null || original['version'] is! int ||
            (expectedVersion != null && expectedVersion != original['version'])) {
          throw StateError('Actualiza el registro antes de modificarlo.');
        }
      }
      await txn.insert(_financeQueueTable, {
        'account_id': accountId,
        'type': type,
        'local_id': localId,
        'remote_id': id,
        'base_version': original?['version'] ?? 0,
        'mutation_id': _newId(),
        'action': id == null ? 'create' : data == null ? 'delete' : 'update',
        'encrypted_payload': await _encrypt({
          'data': data ?? original?['data'], 'original': original,
        }),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<List<FinanceModulePending>> financeModulePending() async {
    final accountId = await _requiredAccountId();
    final rows = await (await _database).query(_financeQueueTable,
        where: 'account_id = ?', whereArgs: [accountId], orderBy: 'updated_at DESC');
    final result = <FinanceModulePending>[];
    for (final row in rows) {
      final payload = await _decrypt(row['encrypted_payload'] as String);
      result.add(FinanceModulePending(
        type: row['type'] as String, id: row['local_id'] as String,
        action: row['action'] as String, state: row['state'] as String,
        attempted: row['attempted'] == 1,
        local: Map<String, Object?>.from((payload['data'] as Map?) ?? {}),
        remote: payload['remote'] is Map
            ? Map<String, Object?>.from(payload['remote'] as Map) : null,
        message: payload['message'] as String?,
      ));
    }
    if (accountId != await _requiredAccountId()) {
      throw const AuthException('La cuenta activa cambió.');
    }
    return result;
  }

  Future<void> resolveFinanceModulePending(String type, String id,
      {required bool keepLocal}) async {
    final accountId = await _requiredAccountId();
    final db = await _database;
    final args = [accountId, type, id];
    await db.transaction((txn) async {
      final rows = await txn.query(_financeQueueTable,
          where: _financeQueueKey, whereArgs: args, limit: 1);
      if (rows.isEmpty) return;
      final row = rows.single;
      final payload = await _decrypt(row['encrypted_payload'] as String);
      final remote = payload['remote'] is Map
          ? Map<String, Object?>.from(payload['remote'] as Map) : null;
      if (row['state'] != 'review') {
        if (keepLocal || row['attempted'] == 1) {
          throw StateError('No se puede descartar una operación cuyo resultado aún es incierto.');
        }
        // Unsent operation: no server effects to undo.
        await txn.delete(_financeQueueTable, where: _financeQueueKey, whereArgs: args);
        return;
      }
      if (!keepLocal) {
        if (remote != null) {
          await _applyModuleServerRecord(txn, accountId, type,
              row['remote_id'] as String?, remote);
        }
        await txn.delete(_financeQueueTable, where: _financeQueueKey, whereArgs: args);
        return;
      }
      if (remote == null || remote['deletedAt'] != null ||
          remote['version'] is! int || row['action'] == 'create') {
        throw StateError('No se puede sobrescribir un registro eliminado o no verificado.');
      }
      await txn.update(_financeQueueTable, {
        'base_version': remote['version'], 'mutation_id': _newId(),
        'state': 'pending', 'attempted': 0, 'attempts': 0, 'retry_at': 0,
        'encrypted_payload': await _encrypt({'data': payload['data'], 'original': remote}),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, where: _financeQueueKey, whereArgs: args);
    });
  }

  Future<void> _pushPendingFinanceModules(String accountId) async {
    final db = await _database;
    final ready = await db.query(_financeQueueTable,
        where: "account_id = ? AND state = 'pending' AND retry_at <= ?",
        whereArgs: [accountId, DateTime.now().millisecondsSinceEpoch],
        orderBy: 'updated_at ASC');
    if (ready.isEmpty) return;
    if (!await _isOnline()) {
      nextRetryAt = DateTime.now().add(const Duration(seconds: 30));
      throw const SocketException('Sin conexión de red');
    }
    await _serializeFinanceNetwork(() async {
      for (final type in ready.map((row) => row['type'] as String).toSet()) {
        if (!_queuedFinanceTypes.contains(type)) continue;
        final response = await _request((token) => http.get(
            _financeUri(type).replace(queryParameters: {'sync': 'true'}),
            headers: _headers(token)).timeout(ApiConfig.requestTimeout), accountId: accountId);
        final all = (_check(response) as List)
            .map((item) => Map<String, Object?>.from(item as Map)).toList();
        await db.transaction((txn) => _writeModuleCache(txn, accountId, type,
            all.where((item) => item['deletedAt'] == null).toList()));
        if (response.headers['x-financontrol-finance-protocol'] != '1') {
          // Old Render release: retain the queue, never send an unguarded write.
          await db.update(_financeQueueTable, {
            'retry_at': DateTime.now().add(const Duration(seconds: 60)).millisecondsSinceEpoch,
          }, where: "account_id = ? AND type = ? AND state = 'pending'", whereArgs: [accountId, type]);
          continue;
        }
        for (final snapshot in ready.where((row) => row['type'] == type)) {
          final id = snapshot['local_id'] as String;
          final args = [accountId, type, id];
          // Read latest draft and claim it atomically. After this, neither edit
          // nor discard is allowed until the server outcome is known.
          final row = await db.transaction<Map<String, Object?>?>((txn) async {
            final rows = await txn.query(_financeQueueTable,
                where: _financeQueueKey, whereArgs: args, limit: 1);
            if (rows.isEmpty || rows.single['state'] != 'pending' ||
                (rows.single['retry_at'] as int) > DateTime.now().millisecondsSinceEpoch) return null;
            await txn.update(_financeQueueTable, {'attempted': 1},
                where: _financeQueueKey, whereArgs: args);
            return rows.single;
          });
          if (row == null) continue;
          final action = row['action'] as String;
          final remoteId = row['remote_id'] as String?;
          final payload = await _decrypt(row['encrypted_payload'] as String);
          final uri = _endpoint('/api/finance/$type${remoteId == null ? '' : '/$remoteId'}/versioned');
          try {
            final reply = await _request((token) {
              final headers = _headers(token);
              if (action == 'create') {
                return http.post(uri, headers: headers, body: jsonEncode({
                  'clientId': id, 'data': payload['data'],
                })).timeout(ApiConfig.requestTimeout);
              }
              final body = jsonEncode({
                'baseVersion': row['base_version'], 'mutationId': row['mutation_id'],
                if (action != 'delete') 'data': payload['data'],
              });
              return (action == 'delete'
                  ? http.delete(uri, headers: headers, body: body)
                  : http.put(uri, headers: headers, body: body)).timeout(ApiConfig.requestTimeout);
            }, accountId: accountId);
            if (reply.headers['x-financontrol-finance-protocol'] != '1') {
              throw StateError('El backend actualizado todavía no está disponible.');
            }
            if (const {400, 404, 409}.contains(reply.statusCode)) {
              Map<String, Object?>? remote;
              if (reply.statusCode == 409) {
                final body = jsonDecode(reply.body);
                if (body is Map && body['current'] is Map) {
                  remote = Map<String, Object?>.from(body['current'] as Map);
                }
              }
              await db.update(_financeQueueTable, {
                'state': 'review',
                'encrypted_payload': await _encrypt({
                  ...payload, 'remote': remote,
                  'message': reply.statusCode == 409
                      ? 'El registro cambió en el servidor. Compara ambas versiones.'
                      : 'El servidor rechazó el cambio (${reply.statusCode}). Revisa y corrige el registro.',
                }),
              }, where: _financeQueueKey, whereArgs: args);
              continue;
            }
            final decoded = _check(reply);
            final record = action == 'delete' ? null : Map<String, Object?>.from(decoded as Map);
            if (record != null && (record['_id'] is! String || record['version'] is! int)) {
              throw const FormatException('Respuesta de módulo inválida.');
            }
            await db.transaction((txn) async {
              await _applyModuleServerRecord(txn, accountId, type, remoteId, record);
              await txn.delete(_financeQueueTable, where: _financeQueueKey, whereArgs: args);
            });
          } catch (error) {
            final attempts = (row['attempts'] as int) + 1;
            final delay = min(300, 5 * (1 << min(attempts, 6)));
            final retry = DateTime.now().add(Duration(seconds: delay));
            await db.update(_financeQueueTable, {
              'attempts': attempts, 'retry_at': retry.millisecondsSinceEpoch,
            }, where: _financeQueueKey, whereArgs: args);
            nextRetryAt = retry;
            rethrow;
          }
        }
      }
    });
  }
}
