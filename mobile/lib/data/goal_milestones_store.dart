part of 'database.dart';

const _goalCacheSelector = 'account_id = ? AND type = ?';

extension GoalMilestonesStore on FinanceDatabase {
  Future<int> saveGoalMilestones({
    required String goalId,
    required int version,
    required List<GoalMilestone> milestones,
  }) async {
    if (!await _isOnline()) {
      throw const SocketException('Se necesita conexión para editar hitos.');
    }
    final accountId = await _requiredAccountId();
    final response = await _request(
      (token) => http
          .put(
            _endpoint('/api/goals/$goalId/milestones'),
            headers: _headers(token),
            body: jsonEncode({
              'version': version,
              'milestones': milestones.map((item) => item.toMap()).toList(),
            }),
          )
          .timeout(ApiConfig.requestTimeout),
    );
    if (response.statusCode == 409) {
      throw StateError('Los hitos cambiaron. Actualiza la meta y reintenta.');
    }
    if (response.statusCode == 400) {
      throw const FormatException(
          'Los hitos superan el objetivo o se repiten.');
    }
    final updated = _check(response) as Map;
    final updatedVersion = updated['version'] as int;
    final updatedMilestones = updated['milestones'] as List;
    await (await _database).transaction((txn) async {
      final payload = await _readMilestoneGoalCache(txn, accountId);
      if (payload == null) return;
      final records = payload['records'] as List;
      for (final record in records.whereType<Map>()) {
        if (record['_id'] != goalId) continue;
        final data = record['data'] as Map;
        if ((data['milestoneVersion'] as int? ?? 0) > updatedVersion) return;
        data['milestones'] = updatedMilestones;
        data['milestoneVersion'] = updatedVersion;
        await txn.update(
          'finance_records_cache',
          {
            'encrypted_payload': await _encrypt(payload),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: _goalCacheSelector,
          whereArgs: [accountId, 'goal'],
        );
        return;
      }
    });
    return updatedVersion;
  }

  Future<Map<String, Object?>?> _readMilestoneGoalCache(
    DatabaseExecutor executor,
    String accountId,
  ) async {
    final rows = await executor.query(
      'finance_records_cache',
      columns: ['encrypted_payload'],
      where: _goalCacheSelector,
      whereArgs: [accountId, 'goal'],
    );
    return rows.isEmpty
        ? null
        : _decrypt(rows.single['encrypted_payload'] as String);
  }

  Future<void> _mergeCachedGoalMilestones(
    DatabaseExecutor executor,
    String accountId,
    List<Map<String, Object?>> records,
  ) async {
    final payload = await _readMilestoneGoalCache(executor, accountId);
    if (payload == null) return;
    final cached = {
      for (final item in (payload['records'] as List).whereType<Map>())
        item['_id']: item['data'] as Map,
    };
    for (final record in records) {
      GoalMilestone.preserveLatest(
        record['data'] as Map,
        cached[record['_id']],
      );
    }
  }
}
