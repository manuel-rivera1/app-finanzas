import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/money.dart';
import '../utils/movement_csv.dart';

class CsvImportScreen extends StatefulWidget {
  const CsvImportScreen({super.key, required this.onImport});

  final Future<CsvMovementImportResult> Function(CsvMovementPreview) onImport;

  @override
  State<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends State<CsvImportScreen> {
  static const _files = MethodChannel('financontrol/files');

  CsvMovementPreview? _preview;
  String? _error;
  bool _reading = false;
  bool _saving = false;

  Future<void> _choose() async {
    if (_reading || _saving) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final bytes = await _files.invokeMethod<Uint8List>('openCsv');
      if (bytes == null || !mounted) return;
      setState(() => _preview = null);
      final preview = await CsvMovementPreview.parse(bytes);
      if (mounted) setState(() => _preview = preview);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _error = error.code == 'csv_too_large'
              ? CsvMovementPreview.sizeError
              : 'No se pudo leer el archivo seleccionado.';
        });
      }
    } catch (_) {
      if (mounted)
        setState(() => _error = 'No se pudo leer el archivo seleccionado.');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _confirm() async {
    final preview = _preview;
    if (_saving || _reading || preview == null || !preview.canImport) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.onImport(preview);
      if (mounted) Navigator.of(context).pop(result);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'No se pudo guardar la importación. Inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final error = _error;
    final busy = _reading || _saving;
    final theme = Theme.of(context);
    final rows = preview?.rows ?? const <CsvMovementRow>[];
    final invalidCount = rows.length - (preview?.validCount ?? 0);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Importar movimientos')),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.file_open_outlined),
                  label: const Text('Elegir archivo CSV'),
                  onPressed: busy ? null : _choose,
                ),
              ),
              if (busy) const LinearProgressIndicator(),
              Expanded(
                child: ListView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: rows.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (error != null)
                            Text(error,
                                style:
                                    TextStyle(color: theme.colorScheme.error)),
                          if (preview == null && error == null && !_reading)
                            const Text(
                              'Usa un CSV de FinanControl o un archivo con Fecha, Tipo, '
                              'Nombre, Categoría y Valor COP. Descripción es opcional.',
                            ),
                          if (preview != null && rows.isEmpty)
                            const Text('El archivo no contiene movimientos.'),
                          if (rows.isNotEmpty)
                            Text(invalidCount == 0
                                ? '${rows.length} movimientos listos para revisar.'
                                : '$invalidCount filas con errores. Corrige el archivo y vuelve a abrirlo.'),
                        ],
                      );
                    }
                    final row = rows[index - 1];
                    final movement = row.movement;
                    if (movement == null) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Fila ${row.number}'),
                        subtitle: Text(row.error ?? ''),
                        leading: Icon(Icons.error_outline,
                            color: theme.colorScheme.error),
                      );
                    }
                    final date = movement.toMap()['date'];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(movement.title),
                      subtitle: Text([
                        'Fila ${row.number} · $date · ${movement.income ? "Ingreso" : "Gasto"}',
                        '${movement.category} · ${money(movement.amount)} COP',
                        if (movement.description.isNotEmpty)
                          movement.description,
                      ].join('\n')),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: FilledButton.icon(
                  icon: const Icon(Icons.check),
                  label: const Text('Confirmar importación'),
                  onPressed:
                      !busy && (preview?.canImport ?? false) ? _confirm : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
