import 'dart:convert';
import 'dart:io';

import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:financontrol/screens/csv_import_screen.dart';
import 'package:financontrol/utils/movement_csv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

const _headers = 'Fecha,Tipo,Nombre,Categoría,Valor COP,Descripción';
const _row = '28/11/2026,Gasto,Almuerzo,Alimentación,15000,';

void main() {
  setUpAll(() {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  });

  test('reads the exported UTF-8 dialect with quoted and multiline cells',
      () async {
    final preview = await CsvMovementPreview.parse(utf8.encode(
      '\uFEFF"Fecha","Tipo","Nombre","Categoría","Valor COP","Descripción"\r\n'
      '"28/11/2026","Gasto","Comida, ""rápida""","Alimentación","16000","Primera\r\nSegunda"',
    ));
    expect(preview.canImport, isTrue);
    final movement = preview.rows.single.movement!;
    expect(movement.title, 'Comida, "rápida"');
    expect(movement.date, DateTime(2026, 11, 28));
    expect(movement.description, 'Primera\r\nSegunda');
    expect(movement.amount, 16000);
    expect(movement.income, isFalse);
  });

  test(
      'validates all rows before allowing import, including Excel semicolon dialect',
      () async {
    final preview = await CsvMovementPreview.parse(utf8.encode(
      'Nombre;Fecha;Tipo;Valor COP;Categoría\n'
      'Pago;2024-02-29;Ingreso;40000;Trabajo\n'
      'Pago;29/02/2025;Ingreso;50000;Trabajo\n'
      'Pago;28/11/2026;Ingreso;50.000;Trabajo',
    ));
    expect(preview.validCount, 1);
    expect(preview.canImport, isFalse);
    expect(preview.rows.first.movement!.income, isTrue);
    expect(preview.rows[1].error, contains('Fecha inválida'));
    expect(preview.rows[2].error, contains('valor entero positivo'));
    await expectLater(
      CsvMovementPreview.parse(utf8.encode('$_headers\n"Comilla abierta')),
      throwsFormatException,
    );
    await expectLater(CsvMovementPreview.parse([0xff]), throwsFormatException);
  });

  test(
      'commits the offline batch atomically and skips exact file replay per account',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('financontrol-csv-');
    final databasePath = path.join(directory.path, 'csv.db');
    var accountId = 'csv-owner';
    final db = FinanceDatabase(
      AuthService(),
      onSessionExpired: () async {},
      databasePath: databasePath,
      accountIdProvider: () async => accountId,
      encryptionKeyProvider: () async => List<int>.filled(32, 11),
      onlineProvider: () async => false,
    );
    addTearDown(() async {
      await db.close();
      await directory.delete(recursive: true);
    });
    final valid =
        await CsvMovementPreview.parse(utf8.encode('$_headers\n$_row\n$_row'));
    final invalid = await CsvMovementPreview.parse(
        utf8.encode('$_headers\n$_row\nincompleto'));
    await expectLater(db.importCsvMovements(invalid), throwsArgumentError);
    expect(await db.all(), isEmpty);
    final raw = await databaseFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await raw.execute('''
        CREATE TRIGGER reject_second_csv_row BEFORE INSERT ON movements
        WHEN NEW.local_id GLOB 'csv_*_3'
        BEGIN SELECT RAISE(ABORT, 'forced test error'); END
      ''');
      await expectLater(
          db.importCsvMovements(valid), throwsA(isA<DatabaseException>()));
      expect(await db.all(), isEmpty);
      await raw.execute('DROP TRIGGER reject_second_csv_row');
    } finally {
      await raw.close();
    }
    expect(await db.importCsvMovements(valid), (imported: 2, skipped: 0));
    final firstBatch = await db.all();
    expect(firstBatch.map((movement) => movement.id).toSet(), hasLength(2));
    expect(await db.importCsvMovements(valid), (imported: 0, skipped: 2));
    expect(await db.all(), hasLength(2));

    accountId = 'other-csv-owner';
    await expectLater(
      db.importCsvMovements(valid, expectedAccountId: 'csv-owner'),
      throwsStateError,
    );
    expect(await db.all(), isEmpty);
    expect(await db.importCsvMovements(valid), (imported: 2, skipped: 0));
    final otherIds = (await db.all()).map((movement) => movement.id).toSet();
    expect(
        otherIds
            .intersection(firstBatch.map((movement) => movement.id).toSet()),
        isEmpty);
  });

  testWidgets('previews a file before explicit import confirmation',
      (tester) async {
    const files = MethodChannel('financontrol/files');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(files, (call) async {
      expect(call.method, 'openCsv');
      return Uint8List.fromList(utf8.encode('$_headers\n$_row'));
    });
    addTearDown(() => messenger.setMockMethodCallHandler(files, null));
    var imports = 0;
    CsvMovementImportResult? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => FilledButton(
          onPressed: () async {
            result = await Navigator.of(context).push<CsvMovementImportResult>(
              MaterialPageRoute(
                builder: (_) => CsvImportScreen(
                  onImport: (preview) async {
                    imports++;
                    return (imported: preview.validCount, skipped: 0);
                  },
                ),
              ),
            );
          },
          child: const Text('Abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir archivo CSV'));
    await tester.pumpAndSettle();
    expect(find.text('Almuerzo'), findsOneWidget);
    expect(imports, 0);
    await tester.tap(find.text('Confirmar importación'));
    await tester.pumpAndSettle();
    expect(imports, 1);
    expect(result, (imported: 1, skipped: 0));
  });
}
