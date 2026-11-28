import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../models/movement.dart';
import 'local_categorizer.dart';

typedef CsvMovementImportResult = ({int imported, int skipped});

class CsvMovementRow {
  final int number;
  final Movement? movement;
  final String? error;

  const CsvMovementRow._(this.number, {this.movement, this.error});
}

class CsvMovementPreview {
  static const maxBytes = 2 * 1024 * 1024;
  static const maxRows = 2500;
  static const sizeError = 'El archivo CSV excede 2 MB.';
  static const _requiredHeaders = {
    'fecha',
    'tipo',
    'nombre',
    'categoria',
    'valor cop',
  };
  static const _headers = {..._requiredHeaders, 'descripcion'};

  final String digest;
  final List<CsvMovementRow> rows;

  const CsvMovementPreview._(this.digest, this.rows);

  int get validCount => rows.where((row) => row.movement != null).length;
  bool get canImport => rows.isNotEmpty && validCount == rows.length;

  static Future<CsvMovementPreview> parse(List<int> bytes) async {
    if (bytes.length > maxBytes) throw const FormatException(sizeError);
    String source;
    try {
      source = utf8.decode(bytes);
    } on FormatException {
      throw const FormatException('El archivo debe estar codificado en UTF-8.');
    }
    final headerEnd = source.indexOf(RegExp(r'[\r\n]'));
    final firstLine = headerEnd < 0 ? source : source.substring(0, headerEnd);
    final records = _readRecords(source, firstLine.contains(';') ? 59 : 44);
    if (records.isEmpty) throw const FormatException('El archivo está vacío.');

    final headers =
        records.first.map(LocalCategorizer.normalize).toList(growable: false);
    final uniqueHeaders = headers.toSet();
    if (headers.length != uniqueHeaders.length ||
        !_headers.containsAll(uniqueHeaders) ||
        !uniqueHeaders.containsAll(_requiredHeaders)) {
      throw const FormatException(
        'Usa las columnas Fecha, Tipo, Nombre, Categoría y Valor COP. '
        'Descripción es opcional.',
      );
    }

    final rows = <CsvMovementRow>[];
    for (var index = 1; index < records.length; index++) {
      final rowNumber = index + 1;
      final record = records[index];
      if (record.length != headers.length) {
        rows.add(CsvMovementRow._(
          rowNumber,
          error: 'Cantidad de columnas incorrecta.',
        ));
        continue;
      }
      try {
        rows.add(CsvMovementRow._(
          rowNumber,
          movement: _movement(
              {for (var i = 0; i < headers.length; i++) headers[i]: record[i]}),
        ));
      } on FormatException catch (error) {
        rows.add(CsvMovementRow._(rowNumber, error: error.message));
      }
    }
    final hash = await Sha256().hash(bytes);
    final digest = base64UrlEncode(hash.bytes).replaceAll('=', '');
    return CsvMovementPreview._(digest, List.unmodifiable(rows));
  }

  static Movement _movement(Map<String, String> values) {
    final date = _parseDate(values['fecha']!.trim());
    final type = values['tipo']!.trim().toLowerCase();
    final title = values['nombre']!.trim();
    final category = values['categoria']!.trim();
    final amountText = values['valor cop']!.trim();
    final description = values['descripcion']?.trim() ?? '';
    if (date == null) {
      throw const FormatException(
          'Fecha inválida. Usa DD/MM/AAAA o AAAA-MM-DD.');
    }
    if (type != 'ingreso' && type != 'gasto') {
      throw const FormatException('El tipo debe ser Ingreso o Gasto.');
    }
    if (title.isEmpty || title.length > 120) {
      throw const FormatException(
          'El nombre debe tener entre 1 y 120 caracteres.');
    }
    if (category.isEmpty || category.length > 80) {
      throw const FormatException(
          'La categoría debe tener entre 1 y 80 caracteres.');
    }
    final amount = RegExp(r'^\d{1,13}$').hasMatch(amountText)
        ? int.tryParse(amountText)
        : null;
    if (amount == null || amount < 1 || amount > 1000000000000) {
      throw const FormatException(
          'Escribe un valor entero positivo en COP, sin separadores.');
    }
    if (description.length > 500) {
      throw const FormatException(
          'La descripción admite hasta 500 caracteres.');
    }
    return Movement(
      title: title,
      category: category,
      amount: amount,
      income: type == 'ingreso',
      date: date,
      description: description,
    );
  }

  static DateTime? _parseDate(String value) {
    final dayFirst = RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(value);
    if (dayFirst) {
      final parts = value.split('/');
      value = '${parts[2]}-${parts[1]}-${parts[0]}';
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
    final date = DateTime.tryParse(value);
    return date != null &&
            date.year > 0 &&
            date.toIso8601String().startsWith('${value}T')
        ? date
        : null;
  }

  static List<List<String>> _readRecords(String source, int separator) {
    final records = <List<String>>[];
    var row = <String>[];
    var cell = StringBuffer();
    var state = _CsvCell.start;

    void finishCell() {
      row.add(cell.toString());
      cell = StringBuffer();
      state = _CsvCell.start;
      if (row.length > _headers.length) {
        throw FormatException(
            'Hay demasiadas columnas en la fila ${records.length + 1}.');
      }
    }

    void finishRow() {
      finishCell();
      if (row.length > 1 || row.first.trim().isNotEmpty) records.add(row);
      row = <String>[];
      if (records.length > maxRows + 1) {
        throw const FormatException('El archivo excede 2500 movimientos.');
      }
    }

    for (var index = 0; index < source.length; index++) {
      final code = source.codeUnitAt(index);
      if (state == _CsvCell.quoted) {
        if (code != 34) {
          cell.writeCharCode(code);
        } else if (index + 1 < source.length &&
            source.codeUnitAt(index + 1) == 34) {
          cell.writeCharCode(code);
          index++;
        } else {
          state = _CsvCell.closed;
        }
      } else if (code == separator) {
        finishCell();
      } else if (code == 13 || code == 10) {
        finishRow();
        if (code == 13 &&
            index + 1 < source.length &&
            source.codeUnitAt(index + 1) == 10) {
          index++;
        }
      } else if (code == 34 && state == _CsvCell.start) {
        state = _CsvCell.quoted;
      } else if (code == 34 || state == _CsvCell.closed) {
        throw FormatException(
            'Comillas inválidas en la fila ${records.length + 1}.');
      } else {
        state = _CsvCell.plain;
        cell.writeCharCode(code);
      }
    }
    if (state == _CsvCell.quoted) {
      throw FormatException(
          'Hay comillas sin cerrar en la fila ${records.length + 1}.');
    }
    finishRow();
    return records;
  }
}

enum _CsvCell { start, plain, quoted, closed }
