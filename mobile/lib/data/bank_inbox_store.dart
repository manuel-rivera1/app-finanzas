part of 'database.dart';

Future<void> _createBankReviewTable(DatabaseExecutor db) => db.execute('''
  CREATE TABLE bank_reviews (
    account_id TEXT NOT NULL,
    capture_id TEXT NOT NULL,
    encrypted_payload TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (account_id, capture_id)
  )
''');

extension BankInboxStore on FinanceDatabase {
  Future<List<BankReview>> bankReviews(String ownerId) async {
    await _verifyBankOwner(ownerId);
    final rows = await (await _database).query(
      'bank_reviews',
      where: 'account_id = ?',
      whereArgs: [ownerId],
      orderBy: 'updated_at DESC',
    );
    return Future.wait(
      rows.map((row) async => BankReview.fromMap(
          await _decrypt(row['encrypted_payload'] as String))),
    );
  }

  Future<void> storeBankCaptures(
    String ownerId,
    Iterable<BankCapture> captures,
  ) async {
    await _verifyBankOwner(ownerId);
    final database = await _database;
    await database.transaction((transaction) async {
      for (final capture in captures) {
        await transaction.insert(
          'bank_reviews',
          {
            'account_id': ownerId,
            'capture_id': capture.id,
            'encrypted_payload':
                await _encrypt(BankReview(capture: capture).toMap()),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<void> saveBankReviewDraft(
    String ownerId,
    String captureId,
    Movement draft,
  ) =>
      _updateBankReview(ownerId, captureId, (_, review) async {
        _requirePending(review);
        _validateReviewedMovement(draft);
        return BankReview(capture: review.capture, draft: draft);
      });

  Future<void> confirmBankReview(
    String ownerId,
    String captureId,
    Movement movement,
  ) =>
      _updateBankReview(ownerId, captureId, (transaction, review) async {
        if (review.status == BankReviewStatus.confirmed) return review;
        _requirePending(review);
        _validateReviewedMovement(movement);
        final movementId = _newId();
        final confirmed = Movement.fromMap(
          movement.toMap()..['id'] = movementId,
        );
        await _saveMovement(transaction, ownerId, confirmed);
        return BankReview(
          capture: review.capture,
          status: BankReviewStatus.confirmed,
          draft: confirmed,
          movementId: movementId,
        );
      });

  Future<void> resolveBankReview(
    String ownerId,
    String captureId,
    BankReviewStatus status, {
    String? movementId,
  }) =>
      _updateBankReview(ownerId, captureId, (transaction, review) async {
        _requirePending(review);
        if (status == BankReviewStatus.linked && movementId != null) {
          final rows = await transaction.query(
            'movements',
            columns: ['encrypted_payload'],
            where: 'account_id = ? AND local_id = ? AND deleted = 0',
            whereArgs: [ownerId, movementId],
            limit: 1,
          );
          if (rows.isEmpty ||
              !review.matchesMovement(Movement.fromMap(
                await _decrypt(rows.first['encrypted_payload'] as String),
              ))) {
            throw StateError('La operación seleccionada ya no coincide.');
          }
        } else if (movementId != null ||
            (status != BankReviewStatus.ignored &&
                status != BankReviewStatus.duplicate)) {
          throw ArgumentError('Resolución bancaria inválida.');
        }
        return BankReview(
          capture: review.capture,
          status: status,
          draft: review.draft,
          movementId: movementId,
        );
      });

  Future<void> _verifyBankOwner(String ownerId) async {
    if (await _requiredAccountId() != ownerId) {
      throw StateError('La sesión cambió durante la revisión bancaria.');
    }
  }

  void _requirePending(BankReview review) {
    if (review.status != BankReviewStatus.pending) {
      throw StateError('Esta captura ya fue revisada.');
    }
  }

  void _validateReviewedMovement(Movement movement) {
    if (movement.title.trim().isEmpty ||
        movement.title.length > 120 ||
        movement.category.trim().isEmpty ||
        movement.category.length > 80 ||
        movement.description.length > 500 ||
        movement.reason.length > 120 ||
        movement.amount <= 0 ||
        movement.amount > 1000000000000 ||
        movement.date.year < 2000 ||
        movement.date.year > 2100) {
      throw const FormatException('Los datos del movimiento no son válidos.');
    }
  }

  Future<void> _updateBankReview(
    String ownerId,
    String captureId,
    Future<BankReview> Function(Transaction, BankReview) update,
  ) async {
    await _verifyBankOwner(ownerId);
    final database = await _database;
    await database.transaction((transaction) async {
      const where = 'account_id = ? AND capture_id = ?';
      final arguments = [ownerId, captureId];
      final rows = await transaction.query(
        'bank_reviews',
        where: where,
        whereArgs: arguments,
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('La captura ya no está disponible.');
      final review = BankReview.fromMap(
        await _decrypt(rows.first['encrypted_payload'] as String),
      );
      final updated = await update(transaction, review);
      if (identical(updated, review)) return;
      await transaction.update(
        'bank_reviews',
        {
          'encrypted_payload': await _encrypt(updated.toMap()),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: where,
        whereArgs: arguments,
      );
    });
  }
}
