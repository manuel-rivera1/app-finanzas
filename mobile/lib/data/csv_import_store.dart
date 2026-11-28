part of 'database.dart';

extension CsvImportStore on FinanceDatabase {
  Future<CsvMovementImportResult> importCsvMovements(
    CsvMovementPreview preview, {
    String? expectedAccountId,
  }) async {
    if (!preview.canImport) {
      throw ArgumentError('Corrige las filas del archivo antes de importarlo.');
    }
    final accountId = await _requiredAccountId();
    if (expectedAccountId != null && accountId != expectedAccountId) {
      throw StateError('La sesión cambió durante la revisión del archivo.');
    }
    final hash =
        await Sha256().hash(utf8.encode('$accountId:${preview.digest}'));
    final batchId = base64UrlEncode(hash.bytes).replaceAll('=', '');
    final prefix = 'csv_${batchId}_';
    final database = await _database;
    return database.transaction((txn) async {
      final importedRows = await txn.query(
        'movements',
        columns: ['local_id'],
        where: 'account_id = ? AND local_id GLOB ?',
        whereArgs: [accountId, '$prefix*'],
      );
      final existing = importedRows.map((row) => row['local_id']).toSet();
      var imported = 0;
      for (final row in preview.rows) {
        final id = '$prefix${row.number}';
        if (existing.contains(id)) continue;
        final movement = Movement.fromMap(row.movement!.toMap()..['id'] = id);
        await _saveMovement(txn, accountId, movement);
        imported++;
      }
      return (imported: imported, skipped: preview.rows.length - imported);
    });
  }
}
