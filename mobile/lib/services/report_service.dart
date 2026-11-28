import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/movement.dart';

class ReportService {
  static Future<void> sharePdf(List<Movement> movements) async {
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        build: (_) => [
          pw.Text(
            'FinanControl - Informe de movimientos',
            style: pw.TextStyle(fontSize: 20),
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Fecha',
              'Tipo',
              'Nombre',
              'Categoría',
              'Valor COP'
            ],
            data: movements
                .map(
                  (movement) => [
                    _date(movement.date),
                    movement.income ? 'Ingreso' : 'Gasto',
                    movement.title,
                    movement.category,
                    movement.amount.toString(),
                  ],
                )
                .toList(),
          ),
        ],
      ),
    );
    final bytes = await document.save();
    await SharePlus.instance.share(
      ShareParams(
        subject: 'Informe financiero FinanControl',
        files: [
          XFile.fromData(
            Uint8List.fromList(bytes),
            mimeType: 'application/pdf',
            name: 'financontrol-informe.pdf',
          ),
        ],
        fileNameOverrides: const ['financontrol-informe.pdf'],
      ),
    );
  }

  static Future<void> shareExcel(List<Movement> movements) async {
    final workbook = Excel.createExcel();
    final sheet = workbook['Movimientos'];
    sheet.appendRow([
      TextCellValue('Fecha'),
      TextCellValue('Tipo'),
      TextCellValue('Nombre'),
      TextCellValue('Categoría'),
      TextCellValue('Valor COP'),
      TextCellValue('Descripción'),
    ]);
    for (final movement in movements) {
      sheet.appendRow([
        TextCellValue(_date(movement.date)),
        TextCellValue(movement.income ? 'Ingreso' : 'Gasto'),
        TextCellValue(movement.title),
        TextCellValue(movement.category),
        IntCellValue(movement.amount),
        TextCellValue(movement.description),
      ]);
    }

    final bytes = workbook.encode();
    if (bytes == null) {
      throw StateError('No se pudo generar el archivo Excel.');
    }
    await SharePlus.instance.share(
      ShareParams(
        subject: 'Informe financiero FinanControl',
        files: [
          XFile.fromData(
            Uint8List.fromList(bytes),
            mimeType:
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            name: 'financontrol-informe.xlsx',
          ),
        ],
        fileNameOverrides: const ['financontrol-informe.xlsx'],
      ),
    );
  }

  static Future<void> shareCsv(List<Movement> movements) async {
    final rows = [
      const [
        'Fecha',
        'Tipo',
        'Nombre',
        'Categoría',
        'Valor COP',
        'Descripción'
      ],
      ...movements.map(
        (movement) => [
          _date(movement.date),
          movement.income ? 'Ingreso' : 'Gasto',
          movement.title,
          movement.category,
          movement.amount.toString(),
          movement.description,
        ],
      ),
    ];
    final csv = rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
    final bytes = Uint8List.fromList(utf8.encode('\uFEFF$csv'));
    await SharePlus.instance.share(
      ShareParams(
        subject: 'Informe financiero FinanControl',
        files: [
          XFile.fromData(
            bytes,
            mimeType: 'text/csv',
            name: 'financontrol-informe.csv',
          ),
        ],
        fileNameOverrides: const ['financontrol-informe.csv'],
      ),
    );
  }

  static String _csvCell(String value) => '"${value.replaceAll('"', '""')}"';

  static String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}
