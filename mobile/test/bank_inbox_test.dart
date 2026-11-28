import 'dart:io';

import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:financontrol/models/bank_review.dart';
import 'package:financontrol/models/movement.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

const _originalOwner = 'original-owner';
final _testKey = List<int>.generate(32, (index) => index);

BankCapture _capture(String digit) => BankCapture.fromMap({
      'captureId': digit * 64,
      'bank': 'nequi',
      'amount': 19700,
      'type': 'expense',
      'dateMs': DateTime.utc(2026, 11, 28, 18).millisecondsSinceEpoch,
    })!;

Movement _movement(BankCapture capture, {int? amount}) => Movement(
      title: 'Pago registrado',
      category: 'Hogar',
      amount: amount ?? capture.amount,
      income: capture.income,
      date: capture.capturedAt.toLocal(),
      reason: 'Motivo elegido',
    );

void main() {
  late Directory directory;
  late String path;
  late FinanceDatabase database;
  late String activeOwner;

  FinanceDatabase openDatabase() => FinanceDatabase(
        AuthService(),
        onSessionExpired: () async {},
        databasePath: path,
        accountIdProvider: () async => activeOwner,
        encryptionKeyProvider: () async => _testKey,
        onlineProvider: () async => false,
      );

  setUpAll(() {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('financontrol-inbox-');
    path = p.join(directory.path, 'inbox.db');
    activeOwner = _originalOwner;
    database = openDatabase();
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  test('deduplica por captura y conserva los borradores cifrados por cuenta',
      () async {
    final capture = _capture('a');
    final distinctCapture = _capture('b');
    await database.storeBankCaptures(
      _originalOwner,
      [capture, capture, distinctCapture],
    );
    expect(await database.bankReviews(_originalOwner), hasLength(2));
    await database.saveBankReviewDraft(
      _originalOwner,
      capture.id,
      _movement(capture),
    );
    await database.storeBankCaptures(_originalOwner, [capture]);
    expect(await database.all(), isEmpty);

    final raw = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await raw.query('bank_reviews');
      final ciphertext = rows.firstWhere(
              (row) => row['capture_id'] == capture.id)['encrypted_payload']
          as String;
      expect(ciphertext, isNot(contains('nequi')));
      expect(ciphertext, isNot(contains('Motivo elegido')));
    } finally {
      await raw.close();
    }

    await database.close();
    database = openDatabase();
    final reviews = await database.bankReviews(_originalOwner);
    final review = reviews.firstWhere((row) => row.capture.id == capture.id);
    expect(review.status, BankReviewStatus.pending);
    expect(review.draft?.reason, 'Motivo elegido');
    activeOwner = 'different-owner';
    expect(await database.bankReviews(activeOwner), isEmpty);
    await expectLater(
      database.storeBankCaptures(_originalOwner, [capture]),
      throwsStateError,
    );
    await expectLater(
      database.confirmBankReview(
          _originalOwner, capture.id, _movement(capture)),
      throwsStateError,
    );
    expect(await database.all(), isEmpty);
  });

  test('confirma con una sola escritura y revierte la cola si falla el estado',
      () async {
    final capture = _capture('c');
    final movement = _movement(capture);
    await database.storeBankCaptures(_originalOwner, [capture]);
    final raw = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await raw.execute('''
        CREATE TRIGGER reject_review BEFORE UPDATE ON bank_reviews
        BEGIN SELECT RAISE(ABORT, 'test rollback'); END
      ''');
      await expectLater(
        database.confirmBankReview(_originalOwner, capture.id, movement),
        throwsA(isA<DatabaseException>()),
      );
      expect(await database.all(), isEmpty);
      expect(
        (await database.bankReviews(_originalOwner)).single.status,
        BankReviewStatus.pending,
      );
      await raw.execute('DROP TRIGGER reject_review');
    } finally {
      await raw.close();
    }

    await Future.wait([
      database.confirmBankReview(_originalOwner, capture.id, movement),
      database.confirmBankReview(_originalOwner, capture.id, movement),
    ]);
    final created = (await database.all()).single;
    expect(created.id, isNot(capture.id));
    expect(created.reason, movement.reason);
    expect(created.amount, movement.amount);
    final review = (await database.bankReviews(_originalOwner)).single;
    expect(review.status, BankReviewStatus.confirmed);
    expect(review.movementId, created.id);
  });

  test('vincular, ignorar y descartar duplicados conserva los movimientos',
      () async {
    final capture = _capture('d');
    final ignored = _capture('e');
    final duplicate = _capture('f');
    await database.storeBankCaptures(
      _originalOwner,
      [capture, ignored, duplicate],
    );
    await database.save(_movement(capture, amount: capture.amount + 1));
    await database.save(_movement(capture));
    final movements = await database.all();
    final match = movements.firstWhere((item) => item.amount == capture.amount);
    final mismatch = movements.firstWhere((item) => item.id != match.id);
    await expectLater(
      database.resolveBankReview(
        _originalOwner,
        capture.id,
        BankReviewStatus.linked,
        movementId: mismatch.id,
      ),
      throwsStateError,
    );
    await database.resolveBankReview(
      _originalOwner,
      capture.id,
      BankReviewStatus.linked,
      movementId: match.id,
    );
    await database.resolveBankReview(
      _originalOwner,
      ignored.id,
      BankReviewStatus.ignored,
    );
    await database.resolveBankReview(
      _originalOwner,
      duplicate.id,
      BankReviewStatus.duplicate,
    );
    final reviews = await database.bankReviews(_originalOwner);
    expect(
      reviews.map((item) => item.status),
      unorderedEquals([
        BankReviewStatus.linked,
        BankReviewStatus.ignored,
        BankReviewStatus.duplicate,
      ]),
    );
    expect(
        reviews.firstWhere((item) => item.capture.id == capture.id).movementId,
        match.id);
    expect(
      (await database.all()).map((item) => item.id),
      unorderedEquals(movements.map((item) => item.id)),
    );
  });
}
