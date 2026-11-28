import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/api_config.dart';
import '../models/transfer.dart';
import '../providers/finance_provider.dart';
import '../utils/money.dart';

class TransferScreen extends StatefulWidget {
  const TransferScreen({this.transfer, super.key});

  final Transfer? transfer;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.transfer?.amount.toString() ?? '',
  );
  late final _fee = TextEditingController(
    text: widget.transfer?.fee.toString() ?? '0',
  );
  late final _description = TextEditingController(
    text: widget.transfer?.description ?? '',
  );
  late DateTime _date = widget.transfer?.date ?? DateTime.now();
  String? _sourceId;
  String? _destinationId;
  List<Map<String, Object?>> _accounts = [];
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _sourceId = widget.transfer?.sourceAccountId;
    _destinationId = widget.transfer?.destinationAccountId;
    unawaited(_loadAccounts());
  }

  @override
  void dispose() {
    _amount.dispose();
    _fee.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final records =
          await context.read<FinanceProvider>().db.records('account');
      if (!mounted) return;
      setState(() {
        _accounts = records.where((record) {
          final data = Map<String, Object?>.from(record['data'] as Map);
          return data['archived'] != true ||
              record['_id'] == _sourceId ||
              record['_id'] == _destinationId;
        }).toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  String _accountName(Map<String, Object?> record) {
    final data = Map<String, Object?>.from(record['data'] as Map);
    final institution = switch (data['institution']) {
      'nequi' => 'Nequi',
      'bancolombia' => 'Bancolombia',
      'nu' => 'Nu Colombia',
      _ => null,
    };
    final alias = data['alias'] as String?;
    final name = alias?.isNotEmpty == true
        ? alias!
        : data['name'] as String? ?? 'Cuenta';
    return institution == null ? name : '$institution · $name';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final source = _sourceId;
    final destination = _destinationId;
    final amount = int.tryParse(_amount.text);
    final fee = int.tryParse(_fee.text);
    if (source == null ||
        destination == null ||
        amount == null ||
        fee == null) {
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<FinanceProvider>().saveTransfer(
            Transfer(
              id: widget.transfer?.id,
              version: widget.transfer?.version ?? 1,
              sourceAccountId: source,
              destinationAccountId: destination,
              amount: amount,
              fee: fee,
              description: _description.text.trim(),
              date: _date,
            ),
          );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se guardó la transferencia: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourceData = _accountFor(_sourceId);
    final destinationData = _accountFor(_destinationId);
    final fee = int.tryParse(_fee.text) ?? 0;
    final amount = int.tryParse(_amount.text) ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.transfer == null ? 'Transferencia propia' : 'Editar traslado',
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_loadError!),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _loadError = null;
                            });
                            unawaited(_loadAccounts());
                          },
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                )
              : _accounts.length < 2
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Registra al menos dos cuentas activas para '
                          'transferir dinero entre ellas.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : Form(
                      key: _formKey,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
                        children: [
                          _transferPreview(
                            sourceData,
                            destinationData,
                            amount,
                            fee,
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Mover entre cuentas',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue:
                                _validAccount(_sourceId) ? _sourceId : null,
                            decoration: const InputDecoration(
                              labelText: 'Cuenta de origen',
                              prefixIcon: Icon(Icons.south_west_rounded),
                            ),
                            items: _accounts
                                .map(
                                  (record) => DropdownMenuItem(
                                    value: record['_id'] as String,
                                    child: Text(_accountName(record)),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) => setState(() {
                              _sourceId = value;
                              if (_destinationId == value) {
                                _destinationId = null;
                              }
                            }),
                            validator: (value) => value == null
                                ? 'Selecciona la cuenta de origen'
                                : null,
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _validAccount(_destinationId) &&
                                    _destinationId != _sourceId
                                ? _destinationId
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Cuenta de destino',
                              prefixIcon: Icon(Icons.north_east_rounded),
                            ),
                            items: _accounts
                                .where((record) => record['_id'] != _sourceId)
                                .map(
                                  (record) => DropdownMenuItem(
                                    value: record['_id'] as String,
                                    child: Text(_accountName(record)),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) =>
                                setState(() => _destinationId = value),
                            validator: (value) {
                              if (value == null) {
                                return 'Selecciona la cuenta de destino';
                              }
                              if (value == _sourceId) {
                                return 'Origen y destino deben ser distintos';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _amount,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Valor transferido (COP)',
                              prefixIcon: Icon(Icons.payments_outlined),
                            ),
                            validator: (value) {
                              final parsed = int.tryParse(value ?? '');
                              if (parsed == null ||
                                  parsed <= 0 ||
                                  parsed > 1000000000000) {
                                return 'Ingresa un valor entero positivo válido';
                              }
                              return null;
                            },
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _fee,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Comisión (COP)',
                              helperText:
                                  'La comisión sí reduce el patrimonio.',
                              prefixIcon: Icon(Icons.receipt_long_outlined),
                            ),
                            validator: (value) {
                              final parsed = int.tryParse(value ?? '');
                              if (parsed == null ||
                                  parsed < 0 ||
                                  parsed > 1000000000000) {
                                return 'Ingresa una comisión válida';
                              }
                              return null;
                            },
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _description,
                            maxLength: 500,
                            decoration: const InputDecoration(
                              labelText: 'Nota (opcional)',
                              prefixIcon: Icon(Icons.notes_rounded),
                            ),
                          ),
                          Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              leading: const Icon(Icons.calendar_today),
                              title: const Text('Fecha'),
                              subtitle: Text(_formatDate(_date)),
                              onTap: _selectDate,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.swap_horiz_rounded),
                            label: Text(
                              _saving ? 'Guardando…' : 'Guardar transferencia',
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }

  Map<String, Object?>? _accountFor(String? id) {
    for (final record in _accounts) {
      if (record['_id'] == id)
        return Map<String, Object?>.from(record['data'] as Map);
    }
    return null;
  }

  bool _validAccount(String? id) =>
      id != null && _accounts.any((record) => record['_id'] == id);

  Widget _transferPreview(
    Map<String, Object?>? source,
    Map<String, Object?>? destination,
    int amount,
    int fee,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TRASLADO INTERNO',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              money(amount),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 10),
            Text('${source?['alias'] ?? source?['name'] ?? 'Origen'}  →  '
                '${destination?['alias'] ?? destination?['name'] ?? 'Destino'}'),
            if (fee > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Sale de origen: ${money(amount + fee)} '
                '(incluye comisión de ${money(fee)})',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'El traslado no cuenta como ingreso o gasto. '
              'Solo la comisión se considera un costo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null && mounted) setState(() => _date = selected);
  }

  String _formatDate(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
