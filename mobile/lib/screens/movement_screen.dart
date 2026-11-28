import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/section_banner.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../data/database.dart';
import '../models/movement.dart';
import '../models/financial_contact.dart';
import '../providers/finance_provider.dart';
import '../utils/local_categorizer.dart';

class MovementScreen extends StatefulWidget {
  final Movement? movement;
  final Movement? draft;
  final Future<void> Function(Movement)? onSave;
  final String? saveLabel;
  final bool enableRulePreferences;
  final bool initialIncome;
  const MovementScreen({
    super.key,
    this.movement,
    this.draft,
    this.onSave,
    this.saveLabel,
    this.enableRulePreferences = true,
    this.initialIncome = false,
  });
  @override
  State<MovementScreen> createState() => _MovementScreenState();
}

enum _RuleScope { merchant, recipient, reason, recipientAndReason }

class _MovementScreenState extends State<MovementScreen> {
  final form = GlobalKey<FormState>();
  Movement? get _initial => widget.movement ?? widget.draft;
  late final title = TextEditingController(text: _initial?.title ?? '');
  late final description =
      TextEditingController(text: _initial?.description ?? '');
  late final amount =
      TextEditingController(text: _initial?.amount.toString() ?? '');
  late final reason = TextEditingController(text: _initial?.reason ?? '');
  late bool income = _initial?.income ?? widget.initialIncome;
  String get _initialCategory => _initial?.category ?? 'Otros';
  late DateTime date = _initial?.date ?? DateTime.now();
  String? accountId;
  String? cardId;
  String? contactId;
  List<Map<String, Object?>> accounts = [];
  List<Map<String, Object?>> cards = [];
  String? optionsError;
  bool saving = false;
  ClassificationRuleMode? classificationRuleMode;
  _RuleScope? _selectedScope;
  late bool categoryChangedManually = widget.movement != null;
  late final categoryInput = TextEditingController(text: _initialCategory);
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
    accountId = _initial?.accountId;
    cardId = _initial?.cardId;
    contactId = _initial?.contactId;
    title.addListener(_refreshClassification);
    description.addListener(_refreshClassification);
    reason.addListener(_refreshClassification);
    unawaited(_loadClassification());
    unawaited(_loadOptions());
  }

  Future<void> _loadClassification() async {
    try {
      final database = context.read<FinanceProvider>().db;
      final rules = await database.classificationRules();
      final contacts = await database.financialContacts();
      if (!mounted) return;
      classificationRules = rules;
      financialContacts = contacts;
      _refreshClassification();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No se pudieron leer los contactos y reglas locales.'),
        ));
      }
    }
  }

  Future<void> _loadOptions() async {
    try {
      final database = context.read<FinanceProvider>().db;
      final results = await Future.wait([
        database.records('account'),
        database.records('card'),
        database.records('category'),
      ]);
      if (!mounted) return;
      setState(() {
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
    reason.removeListener(_refreshClassification);
    title.dispose();
    description.dispose();
    amount.dispose();
    categoryInput.dispose();
    reason.dispose();
    super.dispose();
  }

  void _refreshClassification() {
    final suggestion = LocalCategorizer.suggest(
      merchant: title.text,
      description: description.text,
      recipientId: contactId,
      reason: reason.text,
      rules: classificationRules,
      contacts: financialContacts,
    );
    if (!mounted) return;
    setState(() {
      classificationSuggestion = suggestion;
      if (!categoryChangedManually) {
        categoryInput.text =
            suggestion?.source == ClassificationSource.rememberedRule
                ? suggestion!.category
                : _initialCategory;
      }
    });
  }

  Future<void> _forgetClassification() async {
    final rule = classificationSuggestion?.rule;
    if (rule == null) return;
    try {
      final provider = context.read<FinanceProvider>();
      await provider.db.forgetClassificationRule(rule);
      unawaited(provider.synchronize());
      if (!mounted) return;
      setState(() {
        classificationRules.removeWhere((saved) => saved.sameScope(rule));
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

  List<_RuleScope> get _scopes {
    final explicitReason = LocalCategorizer.normalize(reason.text).isNotEmpty;
    return [
      if (contactId != null && explicitReason) _RuleScope.recipientAndReason,
      if (contactId != null) _RuleScope.recipient,
      if (explicitReason) _RuleScope.reason,
      if (LocalCategorizer.normalize(title.text).isNotEmpty)
        _RuleScope.merchant,
    ];
  }

  String _scopeLabel(_RuleScope scope) => switch (scope) {
        _RuleScope.merchant => 'Nombre del movimiento',
        _RuleScope.recipient => 'Destinatario',
        _RuleScope.reason => 'Motivo',
        _RuleScope.recipientAndReason => 'Destinatario y motivo',
      };

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final provider = context.read<FinanceProvider>();
      final scopes = _scopes;
      final scope =
          scopes.contains(_selectedScope) ? _selectedScope : scopes.firstOrNull;
      final ruleMode = classificationRuleMode;
      final motion = Movement(
        id: widget.movement?.id,
        title: title.text.trim(),
        category: categoryInput.text.trim(),
        description: description.text.trim(),
        amount: int.parse(amount.text),
        income: income,
        date: date,
        accountId: accountId,
        cardId: cardId,
        contactId: contactId,
        reason: reason.text.trim(),
      );
      await (widget.onSave ?? provider.save)(motion);
      if (widget.enableRulePreferences && ruleMode != null && scope != null) {
        try {
          await provider.db.saveClassificationRule(ClassificationRule(
            merchant: scope == _RuleScope.merchant ? motion.title : '',
            recipientId: scope == _RuleScope.recipient ||
                    scope == _RuleScope.recipientAndReason
                ? motion.contactId!
                : '',
            reason: scope == _RuleScope.reason ||
                    scope == _RuleScope.recipientAndReason
                ? motion.reason
                : '',
            category: motion.category,
            mode: ruleMode,
          ));
          unawaited(provider.synchronize());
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
  Widget build(BuildContext context) {
    final contacts = financialContacts
        .where((contact) => !contact.archived || contact.id == contactId)
        .toList();
    final scopes = _scopes;
    final scope =
        scopes.contains(_selectedScope) ? _selectedScope : scopes.firstOrNull;
    return Scaffold(
        appBar: AppBar(
            title: Text(widget.movement == null
                ? widget.draft == null
                    ? 'Nuevo movimiento'
                    : 'Revisar movimiento'
                : 'Editar movimiento')),
        body: Form(
            key: form,
            child: ListView(padding: const EdgeInsets.all(20), children: [
              const SectionBanner(title: 'Cada peso cuenta', subtitle: 'Registra y clasifica tus ingresos y gastos.', icon: Icons.receipt_long_outlined),
              const SizedBox(height: 18),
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
                    const DropdownMenuItem(
                        value: '', child: Text('Sin asignar')),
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
                    const DropdownMenuItem(
                        value: '', child: Text('Sin tarjeta')),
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
              if (contacts.isNotEmpty || contactId != null)
                DropdownButtonFormField<String>(
                  key: ValueKey((contacts.length, contactId)),
                  initialValue: contactId ?? '',
                  decoration: const InputDecoration(
                      labelText: 'Destinatario (opcional)'),
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Sin destinatario')),
                    if (contactId != null &&
                        !contacts.any((item) => item.id == contactId))
                      DropdownMenuItem(
                          value: contactId,
                          child: const Text('Contacto no disponible')),
                    for (final contact in contacts)
                      DropdownMenuItem(
                        value: contact.id,
                        child: Text(contact.alias.isEmpty
                            ? contact.name
                            : contact.alias),
                      ),
                  ],
                  onChanged: (value) {
                    contactId = value?.isEmpty == true ? null : value;
                    _refreshClassification();
                  },
                ),
              TextFormField(
                controller: reason,
                maxLength: 120,
                decoration:
                    const InputDecoration(labelText: 'Motivo (opcional)'),
              ),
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
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        if (widget.enableRulePreferences &&
                            classificationSuggestion!.rule != null)
                          TextButton(
                              onPressed: _forgetClassification,
                              child: const Text('Olvidar')),
                        if (classificationSuggestion!.requiresConfirmation ||
                            categoryInput.text !=
                                classificationSuggestion!.category)
                          TextButton(
                            onPressed: () {
                              setState(() {
                                categoryChangedManually = true;
                                categoryInput.text =
                                    classificationSuggestion!.category;
                              });
                            },
                            child: const Text('Usar'),
                          ),
                      ],
                    ),
                  ),
                ),
              if (widget.enableRulePreferences)
                DropdownButtonFormField<ClassificationRuleMode?>(
                  initialValue: classificationRuleMode,
                  decoration: const InputDecoration(
                    labelText: 'Cómo clasificar este movimiento',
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
              if (classificationRuleMode != null && scope != null)
                DropdownButtonFormField<_RuleScope>(
                  key: ValueKey(scope),
                  initialValue: scope,
                  decoration: const InputDecoration(
                      labelText: 'Coincidencia de la regla'),
                  items: [
                    for (final option in scopes)
                      DropdownMenuItem(
                          value: option, child: Text(_scopeLabel(option))),
                  ],
                  onChanged: (value) => setState(() => _selectedScope = value),
                ),
              TextFormField(
                  controller: description,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)')),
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
                  onPressed: saving ? null : save,
                  child: Text(widget.saveLabel ?? 'Guardar')),
            ])));
  }
}
