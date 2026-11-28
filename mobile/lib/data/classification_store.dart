part of 'database.dart';

const _directoryTables = {
  'contacts': 'financial_contacts',
  'rules': 'classification_rules',
};
final _directoryIdFormat = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

Future<void> _addDirectorySyncColumns(Database db) async {
  for (final table in _directoryTables.values) {
    await db.execute(
      'ALTER TABLE $table ADD COLUMN server_version INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('ALTER TABLE $table ADD COLUMN mutation_id TEXT');
    await db.execute(
      'ALTER TABLE $table ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('ALTER TABLE $table ADD COLUMN conflict_payload TEXT');
    await db.execute(
      'ALTER TABLE $table ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'ALTER TABLE $table ADD COLUMN retry_at INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('UPDATE $table SET mutation_id = local_id');
  }
}

class ClassificationConflict {
  const ClassificationConflict({
    required this.collection,
    required this.id,
    required this.local,
    required this.remote,
  });

  final String collection;
  final String id;
  final Map<String, Object?>? local;
  final Map<String, Object?>? remote;
}

extension ClassificationStore on FinanceDatabase {
  Future<List<ClassificationRule>> classificationRules() async {
    final rows = await (await _database).query(
      'classification_rules',
      where: 'account_id = ? AND deleted = 0',
      whereArgs: [await _requiredAccountId()],
      orderBy: 'updated_at DESC, local_id',
    );
    return [
      for (final row in rows)
        ClassificationRule.fromMap(
          await _decrypt(row['encrypted_payload'] as String),
        ),
    ];
  }

  Future<String> _classificationId(ClassificationRule rule) async {
    final hash = await Sha256().hash(utf8.encode(jsonEncode(rule.scope)));
    return 'rule-${base64UrlEncode(hash.bytes).replaceAll('=', '')}';
  }

  Future<void> _migrateRuleIds(String accountId) async {
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        'classification_rules',
        where: "account_id = ? AND local_id NOT LIKE 'rule-%'",
        whereArgs: [accountId],
        orderBy: 'updated_at DESC, local_id',
      );
      for (final row in rows) {
        final rule = ClassificationRule.fromMap(
          await _decrypt(row['encrypted_payload'] as String),
        );
        if (rule.scope.every((value) => value.isEmpty)) {
          await txn.update(
            'classification_rules',
            {'mutation_id': null},
            where: 'account_id = ? AND local_id = ?',
            whereArgs: [accountId, row['local_id']],
          );
          continue;
        }
        await txn.insert(
          'classification_rules',
          {
            ...row,
            'local_id': await _classificationId(rule),
            'encrypted_payload': await _encrypt(rule.toMap()),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        await txn.delete(
          'classification_rules',
          where: 'account_id = ? AND local_id = ?',
          whereArgs: [accountId, row['local_id']],
        );
      }
    });
  }

  Future<void> saveClassificationRule(ClassificationRule rule) async {
    final clean = ClassificationRule(
      merchant: rule.merchant.trim(),
      recipientId: rule.recipientId,
      reason: rule.reason.trim(),
      category: rule.category.trim(),
      mode: rule.mode,
    );
    final [merchant, recipient, reason] = clean.scope;
    if ((merchant.isEmpty && recipient.isEmpty && reason.isEmpty) ||
        (clean.merchant.isNotEmpty &&
            (merchant.isEmpty ||
                recipient.isNotEmpty ||
                clean.reason.isNotEmpty)) ||
        (clean.reason.isNotEmpty && reason.isEmpty) ||
        (recipient.isNotEmpty && !_directoryIdFormat.hasMatch(recipient)) ||
        clean.merchant.length > 120 ||
        clean.reason.length > 120 ||
        clean.category.isEmpty ||
        clean.category.length > 80) {
      throw ArgumentError('La regla de categorización no es válida.');
    }
    final accountId = await _requiredAccountId();
    await _migrateRuleIds(accountId);
    await _writeDirectoryItem(
      'rules',
      accountId,
      await _classificationId(clean),
      clean.toMap(),
    );
  }

  Future<void> removeClassificationRule(String merchant) =>
      forgetClassificationRule(ClassificationRule(
        merchant: merchant,
        category: '',
        mode: ClassificationRuleMode.remember,
      ));

  Future<void> forgetClassificationRule(ClassificationRule rule) async {
    if (rule.scope.every((value) => value.isEmpty)) return;
    final accountId = await _requiredAccountId();
    await _migrateRuleIds(accountId);
    await _writeDirectoryItem(
      'rules',
      accountId,
      await _classificationId(rule),
      null,
    );
  }

  Future<List<FinancialContact>> financialContacts() async {
    final rows = await (await _database).query(
      'financial_contacts',
      where: 'account_id = ? AND deleted = 0',
      whereArgs: [await _requiredAccountId()],
      orderBy: 'updated_at DESC, local_id',
    );
    return [
      for (final row in rows)
        FinancialContact.fromMap(
          await _decrypt(row['encrypted_payload'] as String),
          id: row['local_id'] as String,
        ),
    ];
  }

  Future<FinancialContact> saveFinancialContact(
      FinancialContact contact) async {
    final clean = FinancialContact(
      id: contact.id ?? _newId(),
      name: contact.name.trim(),
      alias: contact.alias.trim(),
      institution: contact.institution,
      category: contact.category.trim(),
      note: contact.note.trim(),
      archived: contact.archived,
    );
    if (!_directoryIdFormat.hasMatch(clean.id!) ||
        clean.name.isEmpty ||
        clean.name.length > 100 ||
        clean.alias.length > 80 ||
        clean.category.length > 80 ||
        clean.note.length > 300 ||
        !const {'other', 'nequi', 'bancolombia', 'nu'}
            .contains(clean.institution)) {
      throw ArgumentError('Los datos del contacto no son válidos.');
    }
    await _writeDirectoryItem(
      'contacts',
      await _requiredAccountId(),
      clean.id!,
      clean.toMap(),
    );
    return clean;
  }

  Future<void> deleteFinancialContact(String localId) async {
    await _writeDirectoryItem(
      'contacts',
      await _requiredAccountId(),
      localId,
      null,
    );
  }

  Future<void> _writeDirectoryItem(
    String collection,
    String accountId,
    String id,
    Map<String, Object?>? data,
  ) async {
    final table = _directoryTables[collection]!;
    final values = {
      'encrypted_payload': await _encrypt(data ?? {}),
      'deleted': data == null ? 1 : 0,
      'mutation_id': _newId(),
      'attempts': 0,
      'retry_at': 0,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    await (await _database).transaction((txn) async {
      final updated = await txn.update(
        table,
        values,
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, id],
      );
      if (updated == 0 && data != null) {
        await txn.insert(table, {
          ...values,
          'account_id': accountId,
          'local_id': id,
        });
      }
    });
  }

  Future<List<ClassificationConflict>> classificationConflicts() async {
    final accountId = await _requiredAccountId();
    final database = await _database;
    final conflicts = <ClassificationConflict>[];
    for (final entry in _directoryTables.entries) {
      final rows = await database.query(
        entry.value,
        where: 'account_id = ? AND conflict_payload IS NOT NULL',
        whereArgs: [accountId],
      );
      for (final row in rows) {
        final remote = await _decrypt(row['conflict_payload'] as String);
        conflicts.add(ClassificationConflict(
          collection: entry.key,
          id: row['local_id'] as String,
          local: row['deleted'] == 1
              ? null
              : await _decrypt(row['encrypted_payload'] as String),
          remote: _directoryData(remote),
        ));
      }
    }
    return conflicts;
  }

  Future<void> resolveClassificationConflict(
    ClassificationConflict conflict, {
    required bool keepLocal,
  }) async {
    final accountId = await _requiredAccountId();
    final table = _directoryTables[conflict.collection]!;
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        table,
        where:
            'account_id = ? AND local_id = ? AND conflict_payload IS NOT NULL',
        whereArgs: [accountId, conflict.id],
      );
      if (rows.isEmpty) return;
      final remote = await _decrypt(rows.single['conflict_payload'] as String);
      await txn.update(
        table,
        {
          if (!keepLocal) ...await _directoryRemoteValues(remote),
          'server_version': remote['version'],
          'conflict_payload': null,
          'mutation_id': keepLocal ? _newId() : null,
          'attempts': 0,
          'retry_at': 0,
        },
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, conflict.id],
      );
    });
  }

  Map<String, Object?>? _directoryData(Map<String, Object?> remote) =>
      remote['deleted'] == true
          ? null
          : Map<String, Object?>.from(remote['data'] as Map);

  Future<Map<String, Object?>> _directoryRemoteValues(
    Map<String, Object?> remote,
  ) async =>
      {
        'server_version': remote['version'],
        'deleted': remote['deleted'] == true ? 1 : 0,
        'encrypted_payload': await _encrypt(_directoryData(remote) ?? {}),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  Future<void> _syncDirectory(String accountId) async {
    await _migrateRuleIds(accountId);
    final database = await _database;
    for (final entry in _directoryTables.entries) {
      final path = '/api/classification/${entry.key}';
      final table = entry.value;
      final pending = await database.query(
        table,
        where: 'account_id = ? AND mutation_id IS NOT NULL '
            'AND conflict_payload IS NULL AND retry_at <= ?',
        whereArgs: [accountId, DateTime.now().millisecondsSinceEpoch],
        orderBy: 'updated_at, local_id',
      );
      for (final row in pending) {
        await _pushDirectoryItem(database, table, path, accountId, row);
      }
      final response = await _request(
        (token) => http
            .get(_endpoint(path), headers: _headers(token))
            .timeout(ApiConfig.requestTimeout),
        accountId: accountId,
      );
      final records = _check(response) as List;
      await database.transaction((txn) async {
        for (final record in records) {
          final remote = Map<String, Object?>.from(record as Map);
          final id = remote['id'] as String;
          final version = remote['version'] as int;
          final rows = await txn.query(
            table,
            columns: ['server_version', 'mutation_id', 'conflict_payload'],
            where: 'account_id = ? AND local_id = ?',
            whereArgs: [accountId, id],
          );
          if (rows.isNotEmpty &&
              (rows.single['mutation_id'] != null ||
                  rows.single['conflict_payload'] != null ||
                  (rows.single['server_version'] as int) >= version)) {
            continue;
          }
          await txn.insert(
            table,
            {
              ...await _directoryRemoteValues(remote),
              'account_id': accountId,
              'local_id': id,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      });
    }
  }

  Future<void> _pushDirectoryItem(
    Database database,
    String table,
    String path,
    String accountId,
    Map<String, Object?> row,
  ) async {
    final id = row['local_id'] as String;
    final baseVersion = row['server_version'] as int;
    final mutation = row['mutation_id'] as String;
    final data = row['deleted'] == 1
        ? null
        : await _decrypt(row['encrypted_payload'] as String);
    final http.Response response;
    try {
      response = await _request(
        (token) => http
            .put(
              _endpoint('$path/$id'),
              headers: _headers(token),
              body: jsonEncode({
                'data': data,
                'baseVersion': baseVersion,
                'mutationId': mutation,
              }),
            )
            .timeout(ApiConfig.requestTimeout),
        accountId: accountId,
      );
      if (response.statusCode != 409) _check(response);
    } on SessionExpiredException {
      rethrow;
    } catch (_) {
      final attempts = (row['attempts'] as int) + 1;
      final delay =
          Duration(seconds: min(300, 5 * (1 << min(attempts - 1, 6))));
      await database.update(
        table,
        {
          'attempts': attempts,
          'retry_at': DateTime.now().add(delay).millisecondsSinceEpoch,
        },
        where: 'account_id = ? AND local_id = ? AND mutation_id = ?',
        whereArgs: [accountId, id, mutation],
      );
      return;
    }
    final body = jsonDecode(response.body) as Map;
    final snapshot =
        response.statusCode == 409 ? body['current'] as Map? : body;
    final remote = snapshot == null
        ? <String, Object?>{'id': id, 'version': 0, 'deleted': true}
        : Map<String, Object?>.from(snapshot);
    await database.transaction((txn) async {
      final rows = await txn.query(
        table,
        columns: ['mutation_id', 'server_version'],
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, id],
      );
      if (rows.isEmpty || rows.single['server_version'] != baseVersion) return;
      final sameMutation = rows.single['mutation_id'] == mutation;
      final remoteData = _directoryData(remote);
      final alreadyMatches = sameMutation &&
          (data == null
              ? remoteData == null
              : remoteData != null &&
                  data.length == remoteData.length &&
                  data.entries
                      .every((entry) => remoteData[entry.key] == entry.value));
      final values = <String, Object?>{
        if (response.statusCode == 409 && !alreadyMatches)
          'conflict_payload': await _encrypt(remote)
        else if (sameMutation) ...{
          ...await _directoryRemoteValues(remote),
          'mutation_id': null,
          'attempts': 0,
          'retry_at': 0,
        } else
          'server_version': remote['version'],
      };
      await txn.update(
        table,
        values,
        where: 'account_id = ? AND local_id = ?',
        whereArgs: [accountId, id],
      );
    });
  }
}
