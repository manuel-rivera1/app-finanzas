import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/movement.dart';
import '../models/financial_contact.dart';
import '../providers/finance_provider.dart';
import '../utils/local_categorizer.dart';

class MovementScreen extends StatefulWidget {
  final Movement? movement;
  final bool initialIncome;
  const MovementScreen({
    super.key,
    this.movement,
    this.initialIncome = false,
  });
  @override
  State<MovementScreen> createState() => _MovementScreenState();
}

class _MovementScreenState extends State<MovementScreen> {
  final form = GlobalKey<FormState>();
  late final title = TextEditingController(text: widget.movement?.title ?? '');
  late final description =
      TextEditingController(text: widget.movement?.description ?? '');
  late final amount =
      TextEditingController(text: widget.movement?.amount.toString() ?? '');
  late bool income = widget.movement?.income ?? widget.initialIncome;
  late String category = widget.movement?.category ?? 'Otros';
  late DateTime date = widget.movement?.date ?? DateTime.now();
  String? accountId;
  String? cardId;
  List<Map<String, Object?>> accounts = [];
  List<Map<String, Object?>> cards = [];
  String? optionsError;
  bool saving = false;
  ClassificationRuleMode? classificationRuleMode;
  bool categoryChangedManually = false;
  late final categoryInput = TextEditingController(text: category);
  List<ClassificationRule> classificationRules = [];
  List<FinancialContact> financialContacts = [];
  ClassificationSuggestion? classificationSuggestion;
  final categories = [
    'Nómina',
    'Pensión',
    'Transporte',
    'Alimentación',
    'Gastos personales',
    'Salud',
    'Educación',
    'Entretenimiento',
    'Hogar',
    'Servicios',
    'Compras',
    'Tecnología',
    'Otros'
  ];

  @override
  void initState() {
    super.initState();
    accountId = widget.movement?.accountId;
    cardId = widget.movement?.cardId;
    title.addListener(_refreshClassification);
    description.addListener(_refreshClassification);
    unawaited(_loadOptions());
  }

  Future<void> _loadOptions() async {
    try {
      final database = context.read<FinanceProvider>().db;
      final results = await Future.wait([
        database.records('account'),
        database.records('card'),
        database.records('category'),
      ]);
      final rules = await database.classificationRules();
      final contacts = await database.financialContacts();
      if (!mounted) return;
      setState(() {
        classificationRules = rules;
        financialContacts = contacts;
        accounts = results[0]
            .where((record) => _isAvailableFinancialRecord(record, accountId))
            .toList();
        cards = results[1]
            .where((record) => _isAvailableFinancialRecord(record, cardId))
            .toList();
        categories.addAll(
          results[2]
              .map((item) => (item['data'] as Map)['name'] as String)
              .where((name) => !categories.contains(name)),
        );
      });
      _refreshClassification();
    } catch (error) {
      if (mounted) {
        setState(() => optionsError = 'Opciones no sincronizadas: $error');
      }
    }
  }

  bool _isAvailableFinancialRecord(
    Map<String, Object?> record,
    String? selectedId,
  ) {
    final data = Map<String, Object?>.from(record['data'] as Map);
    return data['archived'] != true || record['_id'] == selectedId;
  }

  String _financialRecordLabel(Map<String, Object?> record) {
    final data = Map<String, Object?>.from(record['data'] as Map);
    final alias = data['alias'] as String?;
    final name = alias?.isNotEmpty == true
        ? alias!
        : data['name'] as String? ?? 'Cuenta';
    final institution = switch (data['institution']) {
      'nequi' => 'Nequi',
      'bancolombia' => 'Bancolombia',
      'nu' => 'Nu Colombia',
      _ => '',
    };
    return institution.isEmpty ? name : '$institution · $name';
  }

  @override
  void dispose() {
    title.removeListener(_refreshClassification);
    description.removeListener(_refreshClassification);
    title.dispose();
    description.dispose();
    amount.dispose();
    categoryInput.dispose();
    super.dispose();
  }

  void _refreshClassification() {
    final suggestion = LocalCategorizer.suggest(
      merchant: title.text,
      description: description.text,
      rules: classificationRules,
      contacts: financialContacts,
    );
    if (!mounted) return;
    setState(() {
      classificationSuggestion = suggestion;
      if (!categoryChangedManually &&
          suggestion?.source == ClassificationSource.rememberedRule) {
        categoryInput.text = suggestion!.category;
      }
    });
  }

  Future<void> _forgetClassification() async {
    try {
      final merchant = title.text.trim();
      await context
          .read<FinanceProvider>()
          .db
          .removeClassificationRule(merchant);
      if (!mounted) return;
      setState(() {
        classificationRules.removeWhere(
          (rule) =>
              LocalCategorizer.normalize(rule.merchant) ==
              LocalCategorizer.normalize(merchant),
        );
        classificationRuleMode = null;
      });
      _refreshClassification();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No se pudo olvidar la regla: $error'),
        ));
      }
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final provider = context.read<FinanceProvider>();
      await provider.save(Movement(
          id: widget.movement?.id,
          title: title.text.trim(),
          category: categoryInput.text.trim(),
          description: description.text.trim(),
          amount: int.parse(amount.text),
          income: income,
          date: date,
          accountId: accountId,
          cardId: cardId));
      if (classificationRuleMode != null) {
        try {
          await provider.db.saveClassificationRule(ClassificationRule(
            merchant: title.text.trim(),
            category: categoryInput.text.trim(),
            mode: classificationRuleMode!,
          ));
        } catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                'Movimiento guardado, pero no se pudo guardar la regla: $error',
              ),
            ));
          }
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(widget.movement == null
              ? 'Nuevo movimiento'
              : 'Editar movimiento')),
      body: Form(
          key: form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            SegmentedButton<bool>(segments: const [
              ButtonSegment(value: false, label: Text('Gasto')),
              ButtonSegment(value: true, label: Text('Ingreso'))
            ], selected: {
              income
            }, onSelectionChanged: (v) => setState(() => income = v.first)),
            if (accounts.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: accounts.any((item) => item['_id'] == accountId)
                    ? accountId
                    : '',
                decoration: const InputDecoration(labelText: 'Cuenta'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Sin asignar')),
                  for (final account in accounts)
                    DropdownMenuItem(
                      value: account['_id'] as String,
                      child: Text(_financialRecordLabel(account)),
                    ),
                ],
                onChanged: (value) => setState(
                    () => accountId = value?.isEmpty == true ? null : value),
              ),
            if (cards.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue:
                    cards.any((item) => item['_id'] == cardId) ? cardId : '',
                decoration: const InputDecoration(labelText: 'Tarjeta'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Sin tarjeta')),
                  for (final card in cards)
                    DropdownMenuItem(
                      value: card['_id'] as String,
                      child: Text(_financialRecordLabel(card)),
                    ),
                ],
                onChanged: (value) => setState(
                    () => cardId = value?.isEmpty == true ? null : value),
              ),
            if (optionsError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '$optionsError. Puedes guardar el movimiento sin asignar una cuenta.',
                ),
              ),
            TextFormField(
                controller: title,
                maxLength: 120,
                decoration:
                    const InputDecoration(labelText: 'Nombre del movimiento'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Escribe una descripción'
                    : null),
            TextFormField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Valor en COP'),
                validator: (v) {
                  final value = int.tryParse(v ?? '');
                  if (value == null || value <= 0) {
                    return 'Ingresa un valor positivo';
                  }
                  if (value > 1000000000000) {
                    return 'El valor supera el máximo permitido';
                  }
                  return null;
                }),
            TextFormField(
                controller: categoryInput,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Categoría'),
                onChanged: (_) => categoryChangedManually = true,
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Ingresa una categoría'
                    : null),
            if (classificationSuggestion != null)
              Card(
                child: ListTile(
                  title: Text(
                    classificationSuggestion!.source ==
                            ClassificationSource.rememberedRule
                        ? 'Regla recordada: ${classificationSuggestion!.category}'
                        : classificationSuggestion!.source ==
                                ClassificationSource.financialContact
                            ? 'Categoría del contacto: ${classificationSuggestion!.category}'
                            : 'Sugerencia local: ${classificationSuggestion!.category}',
                  ),
                  subtitle: Text(
                    classificationSuggestion!.requiresConfirmation
                        ? 'Confirma o cambia la categoría antes de guardar.'
                        : 'Aplicada por una regla que guardaste.',
                  ),
                  trailing: classificationSuggestion!.source ==
                          ClassificationSource.rememberedRule
                      ? TextButton(
                          onPressed: _forgetClassification,
                          child: const Text('Olvidar'),
                        )
                      : TextButton(
                          onPressed: () {
                            setState(() {
                              categoryChangedManually = true;
                              categoryInput.text =
                                  classificationSuggestion!.category;
                            });
                          },
                          child: const Text('Usar'),
                        ),
                ),
              ),
            DropdownButtonFormField<ClassificationRuleMode?>(
              initialValue: classificationRuleMode,
              decoration: const InputDecoration(
                labelText: 'Cómo clasificar este nombre',
              ),
              items: const [
                DropdownMenuItem<ClassificationRuleMode?>(
                  value: null,
                  child: Text('Solo esta vez'),
                ),
                DropdownMenuItem<ClassificationRuleMode?>(
                  value: ClassificationRuleMode.remember,
                  child: Text('Recordar esta clasificación'),
                ),
                DropdownMenuItem<ClassificationRuleMode?>(
                  value: ClassificationRuleMode.alwaysAsk,
                  child: Text('Preguntarme siempre'),
                ),
              ],
              onChanged: (value) =>
                  setState(() => classificationRuleMode = value),
            ),
            TextFormField(
                controller: description,
                maxLength: 500,
                maxLines: 3,
                decoration:
                    const InputDecoration(labelText: 'Descripción (opcional)')),
            Wrap(
                spacing: 6,
                children: categories
                    .map((c) => ActionChip(
                        label: Text(c),
                        onPressed: () => setState(() {
                              categoryChangedManually = true;
                              categoryInput.text = c;
                            })))
                    .toList()),
            ListTile(
                title: Text('${date.day}/${date.month}/${date.year}'),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final selected = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100));
                  if (selected != null && mounted)
                    setState(() => date = selected);
                }),
            const SizedBox(height: 20),
            FilledButton(
                onPressed: saving ? null : save, child: const Text('Guardar')),
          ])));
}
