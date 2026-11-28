import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';

import '../data/api_config.dart';
import '../data/database.dart';
import '../models/transfer.dart';
import '../models/transfer_conflict.dart';
import '../models/financial_contact.dart';
import '../providers/auth_provider.dart';
import '../providers/finance_provider.dart';
import '../services/payment_notification_service.dart';
import '../theme/app_theme.dart';
import '../utils/budget_period.dart';
import '../utils/money.dart';
import '../utils/local_categorizer.dart';
import '../utils/transfer_balance.dart';
import 'goal_simulator_dialog.dart';
import 'goal_overview_card.dart';
import 'wallet_product_card.dart';
import 'goal_detail_screen.dart';
import 'movement_screen.dart';
import 'transfer_screen.dart';

class _FieldDefinition {
  final String key;
  final String label;
  final bool numeric;
  final bool optional;
  final int? maxLength;
  final List<String> options;
  final String? defaultValue;

  const _FieldDefinition(
    this.key,
    this.label, {
    this.numeric = false,
    this.optional = false,
    this.maxLength,
    this.options = const [],
    this.defaultValue,
  });
}

class _ClassificationRuleDialog extends StatefulWidget {
  const _ClassificationRuleDialog({required this.rule});

  final ClassificationRule rule;

  @override
  State<_ClassificationRuleDialog> createState() =>
      _ClassificationRuleDialogState();
}

class _ClassificationRuleDialogState extends State<_ClassificationRuleDialog> {
  final _form = GlobalKey<FormState>();
  late final _category = TextEditingController(text: widget.rule.category);
  late var _mode = widget.rule.mode;

  @override
  void dispose() {
    _category.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Editar regla'),
        content: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _category,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Categoría'),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'Ingresa una categoría',
                ),
                DropdownButtonFormField<ClassificationRuleMode>(
                  initialValue: _mode,
                  items: const [
                    DropdownMenuItem(
                      value: ClassificationRuleMode.remember,
                      child: Text('Recordar'),
                    ),
                    DropdownMenuItem(
                      value: ClassificationRuleMode.alwaysAsk,
                      child: Text('Preguntar siempre'),
                    ),
                  ],
                  onChanged: (mode) {
                    if (mode != null) setState(() => _mode = mode);
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                  context,
                  ClassificationRule(
                    merchant: widget.rule.merchant,
                    recipientId: widget.rule.recipientId,
                    reason: widget.rule.reason,
                    category: _category.text.trim(),
                    mode: _mode,
                  ));
            },
            child: const Text('Guardar'),
          ),
        ],
      );
}

int _calculatedAccountBalance(
  Map<String, Object?> record,
  FinanceProvider finance,
) {
  final id = record['_id'] as String;
  final data = Map<String, Object?>.from(record['data'] as Map);
  var balance = (data['initialBalance'] as num?)?.toInt() ?? 0;
  for (final movement
      in finance.movements.where((item) => item.accountId == id)) {
    balance += movement.income ? movement.amount : -movement.amount;
  }
  for (final transfer in finance.transfers.where((item) => item.isActive)) {
    balance += TransferBalance.accountDelta(transfer, id);
  }
  return balance;
}

class FinanceModulesScreen extends StatefulWidget {
  const FinanceModulesScreen({super.key, this.onlyGoals = false});

  final bool onlyGoals;

  @override
  State<FinanceModulesScreen> createState() => _FinanceModulesScreenState();
}

class _FinanceModulesScreenState extends State<FinanceModulesScreen> {
  static const _modules = <String, String>{
    'category': 'Categorías',
    'account': 'Mis cuentas',
    'card': 'Tarjetas',
    'budget': 'Presupuestos',
    'goal': 'Metas',
    'debt': 'Deudas',
    'recurring': 'Recurrentes',
    'settings': 'Ajustes',
  };

  static final _fields = <String, List<_FieldDefinition>>{
    'category': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition(
        'kind',
        'Tipo',
        options: ['expense', 'income', 'both'],
        defaultValue: 'expense',
      ),
    ],
    'account': [
      const _FieldDefinition('name', 'Nombre del producto', maxLength: 80),
      const _FieldDefinition(
        'alias',
        'Alias (opcional)',
        optional: true,
        maxLength: 80,
      ),
      const _FieldDefinition(
        'institution',
        'Entidad',
        options: ['other', 'nequi', 'bancolombia', 'nu'],
        defaultValue: 'other',
      ),
      const _FieldDefinition(
        'kind',
        'Tipo',
        options: ['cash', 'checking', 'savings', 'debit', 'wallet', 'other'],
        defaultValue: 'cash',
      ),
      const _FieldDefinition(
        'last4',
        'Últimos cuatro dígitos (opcional)',
        optional: true,
        maxLength: 4,
      ),
      const _FieldDefinition(
        'initialBalance',
        'Saldo inicial (COP)',
        numeric: true,
        defaultValue: '0',
      ),
      const _FieldDefinition(
        'verifiedBalance',
        'Saldo bancario verificado (opcional)',
        numeric: true,
        optional: true,
      ),
      const _FieldDefinition(
        'verifiedOn',
        'Fecha de verificación (AAAA-MM-DD)',
        optional: true,
      ),
      const _FieldDefinition(
        'archived',
        'Estado',
        options: ['false', 'true'],
        defaultValue: 'false',
      ),
    ],
    'card': [
      const _FieldDefinition('name', 'Nombre del producto', maxLength: 80),
      const _FieldDefinition(
        'alias',
        'Alias (opcional)',
        optional: true,
        maxLength: 80,
      ),
      const _FieldDefinition(
        'institution',
        'Entidad',
        options: ['other', 'nequi', 'bancolombia', 'nu'],
        defaultValue: 'other',
      ),
      const _FieldDefinition(
        'last4',
        'Últimos cuatro dígitos (opcional)',
        optional: true,
        maxLength: 4,
      ),
      const _FieldDefinition(
        'creditLimit',
        'Cupo (COP)',
        numeric: true,
        defaultValue: '0',
      ),
      const _FieldDefinition(
        'closingDay',
        'Día de corte',
        numeric: true,
        defaultValue: '1',
      ),
      const _FieldDefinition(
        'dueDay',
        'Día de pago',
        numeric: true,
        defaultValue: '1',
      ),
      const _FieldDefinition(
        'archived',
        'Estado',
        options: ['false', 'true'],
        defaultValue: 'false',
      ),
    ],
    'budget': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition('amount', 'Límite (COP)', numeric: true),
      const _FieldDefinition(
        'period',
        'Período',
        options: ['monthly', 'fortnightly', 'weekly', 'custom'],
        defaultValue: 'monthly',
      ),
      const _FieldDefinition(
        'category',
        'Categoría (opcional)',
        optional: true,
        maxLength: 80,
      ),
      _FieldDefinition('startsOn', 'Inicio (AAAA-MM-DD)', defaultValue: _today),
      const _FieldDefinition('endsOn', 'Fin (AAAA-MM-DD)'),
    ],
    'goal': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition('description', 'Descripción (opcional)', optional: true, maxLength: 500),
      const _FieldDefinition('icon', 'Objetivo', options: goalIconKeys, defaultValue: 'general'),
      const _FieldDefinition('priority', 'Prioridad', options: ['normal', 'high', 'low'], defaultValue: 'normal'),
      const _FieldDefinition('status', 'Estado', options: ['active', 'paused', 'archived'], defaultValue: 'active'),
      const _FieldDefinition('startsOn', 'Fecha inicial (opcional)', optional: true),
      const _FieldDefinition('targetAmount', 'Meta (COP)', numeric: true),
      const _FieldDefinition(
        'monthlyContribution',
        'Aporte mensual estimado (COP)',
        numeric: true,
        defaultValue: '0',
      ),
      const _FieldDefinition('targetDate', 'Fecha objetivo (opcional)'),
    ],
    'debt': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition('totalAmount', 'Deuda total (COP)', numeric: true),
      const _FieldDefinition(
        'remainingAmount',
        'Saldo pendiente (COP)',
        numeric: true,
        defaultValue: '0',
      ),
      const _FieldDefinition('dueDate', 'Próximo pago (opcional)'),
    ],
    'recurring': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition('amount', 'Valor (COP)', numeric: true),
      const _FieldDefinition('category', 'Categoría'),
      const _FieldDefinition(
        'frequency',
        'Frecuencia',
        options: ['weekly', 'fortnightly', 'monthly'],
        defaultValue: 'monthly',
      ),
      _FieldDefinition('nextDate', 'Próxima fecha (AAAA-MM-DD)',
          defaultValue: _today),
      const _FieldDefinition(
        'enabled',
        'Activo',
        options: ['true', 'false'],
        defaultValue: 'true',
      ),
    ],
    'settings': [
      const _FieldDefinition(
        'theme',
        'Tema',
        options: ['system', 'dark', 'light'],
        defaultValue: 'system',
      ),
      const _FieldDefinition('displayName', 'Nombre para mostrar'),
    ],
  };

  static String get _today => DateTime.now().toIso8601String().substring(0, 10);

  final Map<String, List<Map<String, Object?>>> _records = {};
  bool _loading = true;
  String? _error;
  String? _warning;
  bool? _notificationsAllowed;
  bool _showArchivedAccounts = false;
  bool _showArchivedContacts = false;
  List<FinancialContact> _contacts = [];
  List<ClassificationRule> _rules = [];
  List<ClassificationConflict> _directoryConflicts = [];
  List<FinanceModulePending> _modulePending = [];
  late final FinanceProvider _financeProvider;
  bool _wasSyncing = false;
  String _goalQuery = '';
  String _goalFilter = 'current';
  DateTime _calendarDate = DateTime.now();
  final _fare = TextEditingController();
  final _tripsPerDay = TextEditingController();
  final _daysPerMonth = TextEditingController();

  @override
  void initState() {
    super.initState();
    _financeProvider = context.read<FinanceProvider>();
    _wasSyncing = _financeProvider.syncing;
    _financeProvider.addListener(_onFinanceSyncChanged);
    _load();
  }

  @override
  void dispose() {
    _financeProvider.removeListener(_onFinanceSyncChanged);
    _fare.dispose();
    _tripsPerDay.dispose();
    _daysPerMonth.dispose();
    super.dispose();
  }

  void _onFinanceSyncChanged() {
    final nowSyncing = _financeProvider.syncing;
    if (_wasSyncing && !nowSyncing && !_loading) {
      unawaited(_refreshLocalFinanceModules());
    }
    _wasSyncing = nowSyncing;
  }

  Future<void> _refreshLocalFinanceModules() async {
    if (!mounted || _loading) return;
    try {
      final db = _financeProvider.db;
      final updated = <String, List<Map<String, Object?>>>{};
      for (final type in (widget.onlyGoals ? const ['goal'] : _modules.keys).where(db.supportsOfflineRecord)) {
        updated[type] = await db.financeModuleLocalRecords(type);
      }
      final pending = await db.financeModulePending();
      if (!mounted || _loading) return;
      setState(() {
        _records.addAll(updated);
        _modulePending = pending;
      });
    } catch (_) {
      // A later refresh will report read/authentication errors explicitly.
    }
  }

  Future<void> _retryModuleWrites() async {
    try {
      await _financeProvider.db.retryFinanceModuleWrites();
      await _financeProvider.synchronize();
      await _refreshLocalFinanceModules();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(apiErrorMessage(error))),
      );
    }
  }

  String _modulePendingSummary(Map<String, Object?> data) => data.entries
      .map((entry) => '${entry.key}: ${entry.value ?? '—'}').join('\n');

  Future<void> _reviewModuleWrite(FinanceModulePending item) async {
    final remoteData = item.remote?['data'];
    final remote = remoteData is Map
        ? _modulePendingSummary(Map<String, Object?>.from(remoteData))
        : 'No hay una versión confirmada disponible.';
    final choice = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.requiresReview ? 'Revisar cambio financiero' : 'Descartar cambio local'),
        content: SingleChildScrollView(child: Text(
          '${item.message ?? 'El cambio aún no fue enviado.'}\n\n'
          'Cambio local (${item.action == 'delete' ? 'eliminar' : 'guardar'}):\n'
          '${_modulePendingSummary(item.local)}\n\n'
          'Servidor${item.remote?['deletedAt'] != null ? ' (eliminado)' : ''}:\n$remote',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(item.remote != null ? 'Conservar servidor' : 'Descartar cambio')),
          if (item.canKeepLocal)
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Aplicar mi cambio')),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    try {
      await _financeProvider.db.resolveFinanceModulePending(item.type, item.id, keepLocal: choice);
      if (item.type == 'settings' || item.type == 'recurring' || item.type == 'debt') {
        if (mounted) await _load();
      } else {
        await _refreshLocalFinanceModules();
      }
      if (choice) unawaited(_financeProvider.synchronize());
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(apiErrorMessage(error))),
      );
    }
  }

  Widget _modulePendingTile(FinanceModulePending item) {
    final label = item.local['name'] ?? item.local['displayName'] ?? _modules[item.type];
    final action = switch (item.action) {
      'create' => 'Alta',
      'delete' => 'Eliminación',
      _ => 'Edición',
    };
    return Card(child: ListTile(
      leading: Icon(item.requiresReview ? Icons.sync_problem : Icons.cloud_upload_outlined),
      title: Text('$action de $label'),
      subtitle: Text(item.message ?? 'Guardado cifrado en el dispositivo; pendiente de sincronizar.'),
      trailing: item.requiresReview || !item.attempted
          ? TextButton(onPressed: () => _reviewModuleWrite(item),
              child: Text(item.requiresReview ? 'Revisar' : 'Descartar'))
          : const Icon(Icons.schedule),
    ));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _warning = null;
    });
    try {
      final finance = context.read<FinanceProvider>();
      if (widget.onlyGoals) {
        _records['goal'] = await finance.db.financeModuleManagementRecords('goal');
        _modulePending = await finance.db.financeModulePending();
        _warning = finance.db.recordsCacheNotice;
        return;
      }
      await _readDirectory(finance);
      final unavailable = <String>[];
      final notices = <String>{};
      for (final type in _modules.keys) {
        try {
          _records[type] = await finance.db.financeModuleManagementRecords(type);
          final notice = finance.db.recordsCacheNotice;
          if (notice != null && !notice.startsWith('Cambios locales pendientes')) {
            notices.add(notice);
          }
        } catch (error) {
          _records[type] = [];
          unavailable.add('${_modules[type]}: ${apiErrorMessage(error)}');
        }
      }
      if (unavailable.isNotEmpty) {
        _warning =
            'Algunos módulos no tienen una copia local disponible:\n${unavailable.join('\n')}';
      } else if (notices.isNotEmpty) {
        _warning = notices.join('\n');
      }
      _modulePending = await finance.db.financeModulePending();
      final settings = _records['settings']!;
      if (settings.isNotEmpty && mounted) {
        final data = settings.first['data'] as Map;
        final theme = data['theme'] as String?;
        final mode = ThemeMode.values.where((value) => value.name == theme);
        if (mode.isNotEmpty) {
          await context.read<AuthProvider>().setThemeMode(mode.first);
        }
        await context
            .read<AuthProvider>()
            .setDisplayName(data['displayName'] as String?);
      }
      final reminders = <PaymentReminder>[];
      for (final record in _records['recurring'] ?? []) {
        final data = Map<String, Object?>.from(record['data'] as Map);
        final date = DateTime.tryParse(data['nextDate'] as String? ?? '');
        if (data['enabled'] == true && date != null) {
          for (var occurrence = 0; occurrence < 12; occurrence++) {
            final nextDate =
                _recurrenceDate(date, data['frequency'] as String, occurrence);
            reminders.add(PaymentReminder(
              id: 'recurring:${record['_id']}:$occurrence',
              date: nextDate,
            ));
          }
        }
      }
      for (final record in _records['debt'] ?? []) {
        final data = Map<String, Object?>.from(record['data'] as Map);
        final date = DateTime.tryParse(data['dueDate'] as String? ?? '');
        if (date != null) {
          reminders.add(
            PaymentReminder(
              id: 'debt:${record['_id']}',
              date: date,
            ),
          );
        }
      }
      final now = DateTime.now();
      for (final item in _records['card'] ?? []) {
        final record = _confirmedForTotals(item);
        if (record == null) continue;
        final data = Map<String, Object?>.from(record['data'] as Map);
        if (data['archived'] == true) continue;
        final dueDay = (data['dueDay'] as num).toInt();
        for (var monthOffset = 0; monthOffset < 3; monthOffset++) {
          final month = now.month + monthOffset;
          final lastDay = DateTime(now.year, month + 1, 0).day;
          final dueDate =
              DateTime(now.year, month, dueDay.clamp(1, lastDay).toInt());
          if (dueDate.isBefore(DateTime(now.year, now.month, now.day)))
            continue;
          reminders.add(PaymentReminder(
            id: 'card:${record['_id']}:${dueDate.year}-${dueDate.month}',
            date: dueDate,
          ));
        }
      }
      _notificationsAllowed =
          await PaymentNotificationService.schedule(reminders);
    } catch (error) {
      _error = 'No se pudieron cargar los módulos: ${apiErrorMessage(error)}';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: widget.onlyGoals
            ? null
            : AppBar(
                title: const Text('Finanzas'),
                actions: [
                  IconButton(
                    tooltip: 'Actualizar',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
        body: _loading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text(
                      'Conectando con Render. El servidor gratuito puede '
                      'tardar hasta 90 segundos al despertar.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Reintentar'),
                          ),
                        ],
                      ),
                    ),
                  )
                : widget.onlyGoals
                    ? Column(
                        children: [
                          if (_warning != null)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(_warning!),
                            ),
                          Expanded(child: _moduleTab('goal')),
                        ],
                      )
                    : DefaultTabController(
                        length: _modules.length + 4,
                        child: Column(
                          children: [
                            if (_warning != null)
                              MaterialBanner(
                                content: Text(_warning!),
                                actions: const [SizedBox.shrink()],
                              ),
                            if (_notificationsAllowed == false)
                              const MaterialBanner(
                                content: Text(
                                  'Activa las notificaciones para recibir recordatorios de pagos.',
                                ),
                                actions: [SizedBox.shrink()],
                              ),
                            TabBar(
                              isScrollable: true,
                              tabs: _modules.values
                                  .map((label) => Tab(text: label))
                                  .toList()
                                ..addAll(const [
                                  Tab(text: 'Calendario'),
                                  Tab(text: 'Transporte'),
                                  Tab(text: 'Transferencias'),
                                  Tab(text: 'Contactos'),
                                ]),
                            ),
                            Expanded(
                              child: TabBarView(
                                children: _modules.entries
                                    .map((entry) => _moduleTab(entry.key))
                                    .toList()
                                  ..addAll([
                                    _calendarTab(),
                                    _transportTab(),
                                    _transferTab(),
                                    _contactsTab(),
                                  ]),
                              ),
                            ),
                          ],
                        ),
                      ),
      );

  Widget _contactsTab() {
    final visible = _contacts
        .where((contact) => contact.archived == _showArchivedContacts)
        .toList();
    return RefreshIndicator(
      onRefresh: () async {
        final finance = context.read<FinanceProvider>();
        await finance.synchronize();
        await _readDirectory(finance);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          for (final conflict in _directoryConflicts)
            ListTile(
              leading: const Icon(Icons.sync_problem),
              title: Text(conflict.collection == 'contacts'
                  ? 'Contacto en conflicto'
                  : 'Regla en conflicto'),
              subtitle: Text(_directorySummary(
                  conflict.collection, conflict.local ?? conflict.remote)),
              trailing: TextButton(
                onPressed: () => _reviewDirectoryConflict(conflict),
                child: const Text('Resolver'),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mostrar contactos archivados'),
            value: _showArchivedContacts,
            onChanged: (value) => setState(() => _showArchivedContacts = value),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => _editContact(),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Agregar contacto'),
            ),
          ),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Text(
                'Aún no tienes contactos financieros en esta vista.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final contact in visible)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  child: Icon(
                    contact.institution == 'nequi'
                        ? Icons.account_balance_wallet_outlined
                        : contact.institution == 'bancolombia'
                            ? Icons.account_balance_outlined
                            : contact.institution == 'nu'
                                ? Icons.credit_card_outlined
                                : Icons.person_outline,
                  ),
                ),
                title:
                    Text(contact.alias.isEmpty ? contact.name : contact.alias),
                subtitle: Text([
                  if (contact.alias.isNotEmpty) contact.name,
                  _contactInstitutionLabel(contact.institution),
                  if (contact.category.isNotEmpty) contact.category,
                  if (contact.note.isNotEmpty) contact.note,
                ].join(' · ')),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) async {
                    if (action == 'edit') {
                      await _editContact(contact);
                    } else if (action == 'history') {
                      await _showContactHistory(contact);
                    } else if (action == 'archive') {
                      await _setContactArchived(contact, !contact.archived);
                    } else if (action == 'delete') {
                      await _deleteContact(contact);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Editar'),
                    ),
                    const PopupMenuItem(
                      value: 'history',
                      child: Text('Ver movimientos'),
                    ),
                    PopupMenuItem(
                      value: 'archive',
                      child: Text(contact.archived ? 'Restaurar' : 'Archivar'),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Eliminar'),
                    ),
                  ],
                ),
              ),
            ),
          ExpansionTile(
            title: const Text('Reglas de categorización'),
            subtitle: Text('${_rules.length} guardadas'),
            children: [
              for (final rule in _rules)
                ListTile(
                  title: Text(_ruleScopeLabel(rule)),
                  subtitle:
                      Text('${rule.category} · ${_ruleModeLabel(rule.mode)}'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) => _manageRule(rule, action),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'delete', child: Text('Olvidar')),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _readDirectory(FinanceProvider finance) async {
    final contacts = await finance.db.financialContacts();
    final rules = await finance.db.classificationRules();
    final conflicts = await finance.db.classificationConflicts();
    if (!mounted) return;
    setState(() {
      _contacts = contacts;
      _rules = rules;
      _directoryConflicts = conflicts;
    });
  }

  Future<void> _directoryChanged(FinanceProvider finance) async {
    await _readDirectory(finance);
    unawaited(finance.synchronize().then((_) async {
      if (!mounted) return;
      try {
        await _readDirectory(finance);
      } catch (error) {
        _showDirectoryError(error);
      }
    }));
  }

  String _ruleScopeLabel(ClassificationRule rule) {
    final recipient =
        _contacts.where((item) => item.id == rule.recipientId).firstOrNull;
    return [
      if (rule.merchant.isNotEmpty) rule.merchant,
      if (rule.recipientId.isNotEmpty)
        recipient == null ? 'Contacto no disponible' : recipient.name,
      if (rule.reason.isNotEmpty) rule.reason,
    ].join(' · ');
  }

  String _ruleModeLabel(ClassificationRuleMode mode) =>
      mode == ClassificationRuleMode.remember
          ? 'Recordar'
          : 'Preguntar siempre';

  String _directorySummary(String collection, Map<String, Object?>? data) {
    if (data == null) return 'Eliminado';
    if (collection == 'contacts') {
      final contact = FinancialContact.fromMap(data);
      return [
        contact.name,
        if (contact.alias.isNotEmpty) contact.alias,
        _contactInstitutionLabel(contact.institution),
        if (contact.category.isNotEmpty) contact.category,
        if (contact.note.isNotEmpty) contact.note,
        if (contact.archived) 'Archivado',
      ].join(' · ');
    }
    final rule = ClassificationRule.fromMap(data);
    return '${_ruleScopeLabel(rule)} · ${rule.category} · ${_ruleModeLabel(rule.mode)}';
  }

  Future<void> _reviewDirectoryConflict(ClassificationConflict conflict) async {
    final finance = context.read<FinanceProvider>();
    final keepLocal = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Elegir versión'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('En este dispositivo'),
              Text(_directorySummary(conflict.collection, conflict.local)),
              const SizedBox(height: 12),
              const Text('En el servidor'),
              Text(_directorySummary(conflict.collection, conflict.remote)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Conservar local')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Conservar servidor')),
        ],
      ),
    );
    if (!mounted || keepLocal == null) return;
    try {
      await finance.db
          .resolveClassificationConflict(conflict, keepLocal: keepLocal);
      await _directoryChanged(finance);
    } catch (error) {
      _showDirectoryError(error);
    }
  }

  Future<void> _manageRule(ClassificationRule rule, String action) async {
    final finance = context.read<FinanceProvider>();
    try {
      if (action == 'delete') {
        await finance.db.forgetClassificationRule(rule);
      } else {
        final updated = await showDialog<ClassificationRule>(
          context: context,
          builder: (_) => _ClassificationRuleDialog(rule: rule),
        );
        if (!mounted || updated == null) return;
        await finance.db.saveClassificationRule(updated);
      }
      await _directoryChanged(finance);
    } catch (error) {
      _showDirectoryError(error);
    }
  }

  void _showDirectoryError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('No se pudo actualizar el directorio: $error')),
    );
  }

  String _contactInstitutionLabel(String institution) => switch (institution) {
        'nequi' => 'Nequi',
        'bancolombia' => 'Bancolombia',
        'nu' => 'Nu Colombia',
        _ => 'Otra entidad',
      };

  Future<void> _showContactHistory(FinancialContact contact) =>
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (context) {
          final movements = context
              .watch<FinanceProvider>()
              .movements
              .where((item) => item.contactId == contact.id)
              .toList()
            ..sort((left, right) => right.date.compareTo(left.date));
          return Scaffold(
            appBar: AppBar(
              title: Text(contact.alias.isEmpty ? contact.name : contact.alias),
            ),
            body: movements.isEmpty
                ? const Center(
                    child: Text('Aún no hay movimientos de este destinatario.'),
                  )
                : ListView.builder(
                    itemCount: movements.length,
                    itemBuilder: (context, index) {
                      final item = movements[index];
                      final date = item.date;
                      return ListTile(
                        title: Text(item.title),
                        subtitle: Text([
                          '${date.day}/${date.month}/${date.year}',
                          item.category,
                          if (item.reason.isNotEmpty) item.reason,
                        ].join(' · ')),
                        trailing: Text(
                            '${item.income ? '+' : '−'}${money(item.amount)}'),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                              builder: (_) => MovementScreen(movement: item)),
                        ),
                      );
                    },
                  ),
          );
        },
      ));

  Future<void> _editContact([FinancialContact? contact]) async {
    final name = TextEditingController(text: contact?.name ?? '');
    final alias = TextEditingController(text: contact?.alias ?? '');
    final category = TextEditingController(text: contact?.category ?? '');
    final note = TextEditingController(text: contact?.note ?? '');
    final formKey = GlobalKey<FormState>();
    var institution = contact?.institution ?? 'other';
    try {
      final result = await showDialog<FinancialContact>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => AlertDialog(
            title: Text(contact == null ? 'Nuevo contacto' : 'Editar contacto'),
            content: SizedBox(
              width: 420,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: name,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Nombre del destinatario',
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                                ? 'Escribe un nombre'
                                : null,
                      ),
                      TextFormField(
                        controller: alias,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Alias (opcional)',
                        ),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: institution,
                        decoration: const InputDecoration(labelText: 'Entidad'),
                        items: const [
                          DropdownMenuItem(
                            value: 'other',
                            child: Text('Otra entidad'),
                          ),
                          DropdownMenuItem(
                            value: 'nequi',
                            child: Text('Nequi'),
                          ),
                          DropdownMenuItem(
                            value: 'bancolombia',
                            child: Text('Bancolombia'),
                          ),
                          DropdownMenuItem(
                            value: 'nu',
                            child: Text('Nu Colombia'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            updateDialog(() => institution = value);
                          }
                        },
                      ),
                      TextFormField(
                        controller: category,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Categoría preferida (opcional)',
                        ),
                      ),
                      TextFormField(
                        controller: note,
                        maxLength: 300,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Nota privada (opcional)',
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'El motivo de una transferencia siempre lo eliges tú.',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(
                    dialogContext,
                    FinancialContact(
                      id: contact?.id,
                      name: name.text.trim(),
                      alias: alias.text.trim(),
                      institution: institution,
                      category: category.text.trim(),
                      note: note.text.trim(),
                      archived: contact?.archived ?? false,
                    ),
                  );
                },
                child: const Text('Guardar'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || result == null) return;
      final finance = context.read<FinanceProvider>();
      await finance.db.saveFinancialContact(result);
      await _directoryChanged(finance);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar el contacto: $error')),
        );
      }
    } finally {
      name.dispose();
      alias.dispose();
      category.dispose();
      note.dispose();
    }
  }

  Future<void> _setContactArchived(
    FinancialContact contact,
    bool archived,
  ) async {
    try {
      final finance = context.read<FinanceProvider>();
      await finance.db.saveFinancialContact(FinancialContact(
        id: contact.id,
        name: contact.name,
        alias: contact.alias,
        institution: contact.institution,
        category: contact.category,
        note: contact.note,
        archived: archived,
      ));
      await _directoryChanged(finance);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo actualizar el contacto: $error')),
        );
      }
    }
  }

  Future<void> _deleteContact(FinancialContact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar contacto'),
        content:
            Text('¿Eliminar ${contact.name} de tus contactos financieros?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final finance = context.read<FinanceProvider>();
      await finance.db.deleteFinancialContact(contact.id!);
      await _directoryChanged(finance);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo eliminar el contacto: $error')),
        );
      }
    }
  }

  Widget _moduleTab(String type) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            if (_modulePending.any((item) => item.type == type)) ...[
              Row(children: [
                const Expanded(child: Text('Cambios locales y revisión')),
                TextButton(onPressed: _financeProvider.syncing ? null : _retryModuleWrites,
                    child: const Text('Sincronizar')),
              ]),
              for (final item in _modulePending.where((item) => item.type == type))
                _modulePendingTile(item),
            ],
            if (type == 'goal') ...[
              _goalsHeader(),
              const SizedBox(height: 14),
            ],
            if (type == 'account') _accountsSummary(),
            if (type == 'account')
              const Card(
                child: ListTile(
                  leading: Icon(Icons.privacy_tip_outlined),
                  title: Text('Integración bancaria pendiente de validar'),
                  subtitle: Text(
                    'La captura experimental se configura en la bandeja bancaria. '
                    'Cada movimiento requiere revisión manual.',
                  ),
                ),
              ),
            if (type == 'account' || type == 'card')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  type == 'account'
                      ? 'Mostrar cuentas archivadas'
                      : 'Mostrar tarjetas archivadas',
                ),
                value: _showArchivedAccounts,
                onChanged: (value) =>
                    setState(() => _showArchivedAccounts = value),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: () => _edit(type),
                icon: const Icon(Icons.add),
                label: Text('Agregar ${_modules[type]!.toLowerCase()}'),
              ),
            ),
            if (_visibleRecords(type).isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Text(
                  _showArchivedAccounts && (type == 'account' || type == 'card')
                      ? 'No hay registros en esta vista.'
                      : 'Aún no tienes ${_modules[type]!.toLowerCase()} registrados.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final record in _visibleRecords(type)) ...[
              _recordTile(type, record),
              const SizedBox(height: 10),
            ],
          ],
        ),
      );

  List<Map<String, Object?>> _visibleRecords(String type) =>
      (_records[type] ?? []).where((record) {
        if (type == 'goal') {
          final data = record['data'] as Map;
          final status = goalDisplayStatus(data, DateTime.now());
          final matchesFilter = switch (_goalFilter) {
            'current' => status != 'archived',
            'all' => true,
            _ => status == _goalFilter,
          };
          final query = _goalQuery.trim().toLowerCase();
          return matchesFilter && '${data['name']} ${data['description'] ?? ''}'.toLowerCase().contains(query);
        }
        if (type != 'account' && type != 'card') return true;
        final data = Map<String, Object?>.from(record['data'] as Map);
        return (data['archived'] == true) == _showArchivedAccounts;
      }).toList();

  Widget _goalsHeader() {
    final records = _records['goal'] ?? [];
    final active = records.where((record) =>
        goalDisplayStatus(record['data'] as Map, DateTime.now()) == 'active').length;
    final completed = records.where((record) =>
        goalDisplayStatus(record['data'] as Map, DateTime.now()) == 'completed').length;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFFFFD60A),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('TU FUTURO, PASO A PASO', style: TextStyle(
                color: Color(0xFF302900), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.6)),
            const SizedBox(height: 10),
            Text('Hazlo realidad.', style: theme.textTheme.headlineMedium?.copyWith(color: const Color(0xFF101010))),
            const SizedBox(height: 10),
            Text('$active activas · $completed alcanzadas', style: const TextStyle(color: Color(0xFF302900), fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(height: 16),
        TextField(
          onChanged: (value) => setState(() => _goalQuery = value),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar una meta'),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (final (value, label) in const [('current', 'Vigentes'), ('all', 'Todas'),
              ('active', 'Activas'), ('paused', 'Pausadas'), ('completed', 'Alcanzadas'),
              ('overdue', 'Vencidas'), ('archived', 'Archivadas')])
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
              label: Text(label), selected: _goalFilter == value,
              onSelected: (_) => setState(() => _goalFilter = value),
            )),
        ])),
      ],
    );
  }

  Map<String, Object?>? _confirmedForTotals(Map<String, Object?> record) {
    if (record['localPending'] != true) return record;
    final confirmed = record['confirmedRecord'];
    return confirmed is Map ? Map<String, Object?>.from(confirmed) : null;
  }

  Widget _accountsSummary() {
    final finance = context.watch<FinanceProvider>();
    var totalBalance = 0;
    for (final item in _records['account'] ?? []) {
      final account = _confirmedForTotals(item);
      if (account == null) continue;
      final data = Map<String, Object?>.from(account['data'] as Map);
      if (data['archived'] == true) continue;
      totalBalance += _calculatedAccountBalance(account, finance);
    }
    var availableCredit = 0;
    for (final item in _records['card'] ?? []) {
      final card = _confirmedForTotals(item);
      if (card == null) continue;
      final data = Map<String, Object?>.from(card['data'] as Map);
      if (data['archived'] == true) continue;
      final used = finance.movements
          .where(
              (movement) => movement.cardId == card['_id'] && !movement.income)
          .fold<int>(0, (sum, movement) => sum + movement.amount);
      availableCredit += (data['creditLimit'] as num?)?.toInt() ?? 0;
      availableCredit -= used;
    }
    final linkedMovementCount = finance.movements
        .where(
            (movement) => movement.accountId != null || movement.cardId != null)
        .length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mis cuentas', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text('Saldo calculado: ${money(totalBalance)}'),
            Text('Cupo disponible estimado: ${money(availableCredit)}'),
            Text('Movimientos vinculados: $linkedMovementCount'),
            if (_modulePending.any((item) => item.type == 'account' || item.type == 'card'))
              const Text('Los cambios pendientes de cuentas y tarjetas no modifican aún estos totales.'),
          ],
        ),
      ),
    );
  }

  Widget _recordTile(String type, Map<String, Object?> record) {
    final data = Map<String, Object?>.from(record['data'] as Map);
    if (type == 'goal') {
      return GoalOverviewCard(
        record: record,
        onOpen: record['localPending'] == true ? null : () => _openGoalDetail(record),
        onEdit: () => _edit(type, record),
        onSimulate: () => _showGoalSimulator(data),
        onDeleteDraft: (record['_id'] as String).startsWith('draft-') ? () => _delete(type, record) : null,
      );
    }
    final finance = context.watch<FinanceProvider>();
    var spending = 0;
    for (final movement in finance.movements) {
      if (!movement.income &&
          (type != 'account' || movement.accountId == record['_id']) &&
          (type != 'card' || movement.cardId == record['_id'])) {
        spending += movement.amount;
      }
    }
    final alias = data['alias'] as String?;
    final title = alias?.isNotEmpty == true
        ? alias!
        : data['name'] as String? ??
            data['displayName'] as String? ??
            _modules[type]!;
    if (type == 'account' || type == 'card') {
      final card = type == 'card';
      final draft = (record['_id'] as String).startsWith('draft-');
      return WalletProductCard(
        record: record, isCard: card, title: title,
        institutionLabel: _institutionLabel(data['institution'] as String? ?? 'other'),
        balance: card ? ((data['creditLimit'] as num?)?.toInt() ?? 0) - spending
            : _calculatedAccountBalance(record, finance),
        spending: spending,
        onOpen: draft ? null : () => _showMovements(type, record, title),
        onEdit: () => _edit(type, record),
        onArchive: () => _setArchived(type, record, data['archived'] != true),
        onDeleteDraft: draft ? () => _delete(type, record) : null,
      );
    }
    final details = <String>[
      if (record['localReview'] == true) 'Requiere revisión'
      else if (record['localPending'] == true) 'Pendiente de sincronizar',
    ];
    final institution = data['institution'] as String?;
    if (institution != null && institution != 'other') {
      details.add(_institutionLabel(institution));
    }
    final last4 = data['last4'] as String?;
    if (last4 != null && last4.isNotEmpty) details.add('•••• $last4');
    if (type == 'budget') {
      final range = BudgetPeriod.range(data, DateTime.now());
      final used = range == null
          ? 0
          : BudgetPeriod.spent(
              range,
              category: data['category'] as String? ?? '',
              movements: finance.movements,
              transfers: finance.transfers,
            );
      details.add(
          'Usado: ${money(used)} / ${money((data['amount'] as num).toInt())}');
    }
    for (final entry in data.entries) {
      if (const {
            'name',
            'alias',
            'institution',
            'last4',
            'archived',
            'verifiedOn',
            'verifiedBalance',
            'initialBalance',
            'creditLimit',
            'closingDay',
            'dueDay',
          }.contains(entry.key) ||
          entry.value == null ||
          entry.value.toString().isEmpty) {
        continue;
      }
      final value = switch (entry.key) {
        'amount' ||
        'initialBalance' ||
        'targetAmount' ||
        'savedAmount' ||
        'totalAmount' ||
        'remainingAmount' =>
          money((entry.value as num).toInt()),
        'kind' => _kindLabel(entry.value.toString()),
        'period' || 'frequency' => _periodLabel(entry.value.toString()),
        'enabled' => entry.value == true ? 'Activo' : 'Inactivo',
        _ => entry.value.toString(),
      };
      details.add(value);
    }
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor:
                  _institutionColor(institution).withValues(alpha: 0.18),
              child: Icon(
                _institutionIcon(institution, type),
                color: _institutionColor(institution),
              ),
            ),
            title: Text(title),
            subtitle: Text(
              details.join(' · '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: PopupMenuButton<String>(
              onSelected: (action) {
                if (action == 'edit') _edit(type, record);
                if (action == 'delete') _delete(type, record);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Editar')),
                const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showGoalSimulator(Map<String, Object?> data) async {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, 1);
    final start = DateTime(now.year, now.month - 3, 1);
    final recentMovements =
        context.read<FinanceProvider>().movements.where((movement) {
      final date = DateTime(movement.date.year, movement.date.month, 1);
      return !date.isBefore(start) && date.isBefore(end);
    });
    final net = recentMovements.fold<int>(
      0,
      (total, movement) =>
          total + (movement.income ? movement.amount : -movement.amount),
    );
    final targetDate = DateTime.tryParse(data['targetDate'] as String? ?? '');

    await showDialog<void>(
      context: context,
      builder: (context) => GoalSimulatorDialog(
        targetAmount: (data['targetAmount'] as num).toInt(),
        savedAmount: (data['savedAmount'] as num).toInt(),
        targetDate: targetDate,
        estimatedMonthlyNet: net ~/ 3,
      ),
    );
  }

  Future<void> _openGoalDetail(Map<String, Object?> goal) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => GoalDetailScreen(
          goal: goal,
          onGoalChanged: (updated) {
            final index = (_records['goal'] ?? [])
                .indexWhere((record) => record['_id'] == updated['_id']);
            if (index >= 0 && mounted) {
              setState(() => _records['goal']![index] = updated);
            }
          },
        ),
      ),
    );
  }

  Future<void> _showMovements(
    String type,
    Map<String, Object?> record,
    String title,
  ) async {
    final finance = context.read<FinanceProvider>();
    final id = record['_id'];
    final movements = finance.movements
        .where((movement) => type == 'account'
            ? movement.accountId == id
            : movement.cardId == id)
        .toList()
      ..sort((left, right) => right.date.compareTo(left.date));
    final transfers = type == 'account'
        ? finance.transfers
            .where((transfer) =>
                transfer.sourceAccountId == id ||
                transfer.destinationAccountId == id)
            .toList()
        : <Transfer>[];
    final history = <({DateTime date, Widget tile})>[
      for (final movement in movements)
        (
          date: movement.date,
          tile: ListTile(
            title: Text(movement.title),
            subtitle: Text(
              '${movement.category} · '
              '${movement.date.day.toString().padLeft(2, '0')}/'
              '${movement.date.month.toString().padLeft(2, '0')}/'
              '${movement.date.year}',
            ),
            trailing: Text(
              '${movement.income ? '+' : '-'}${money(movement.amount)}',
              style: TextStyle(
                color: movement.income
                    ? Theme.of(context).extension<AppSemanticColors>()!.income
                    : Theme.of(context).extension<AppSemanticColors>()!.expense,
              ),
            ),
          ),
        ),
      for (final transfer in transfers)
        (
          date: transfer.date,
          tile: ListTile(
            leading: const Icon(Icons.swap_horiz_rounded),
            title: Text(
              transfer.reversedAt != null
                  ? 'Transferencia revertida'
                  : transfer.sourceAccountId == id
                      ? 'Transferencia enviada'
                      : 'Transferencia recibida',
            ),
            subtitle: Text(
              '${transfer.date.day.toString().padLeft(2, '0')}/'
              '${transfer.date.month.toString().padLeft(2, '0')}/'
              '${transfer.date.year}'
              '${transfer.description.isEmpty ? '' : ' · ${transfer.description}'}'
              '${transfer.sourceAccountId == id && transfer.fee > 0 ? ' · Comisión ${money(transfer.fee)}' : ''}',
            ),
            trailing: Text(
              transfer.reversedAt != null
                  ? 'Revertida'
                  : '${transfer.sourceAccountId == id ? '-' : '+'}'
                      '${money(transfer.amount + (transfer.sourceAccountId == id ? transfer.fee : 0))}',
              style: TextStyle(
                color: transfer.reversedAt != null
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : Theme.of(context)
                        .extension<AppSemanticColors>()!
                        .transfer,
              ),
            ),
          ),
        ),
    ]..sort((left, right) => right.date.compareTo(left.date));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Movimientos · $title',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Expanded(
                child: history.isEmpty
                    ? const Center(
                        child: Text('No hay movimientos vinculados todavía.'),
                      )
                    : ListView.builder(
                        itemCount: history.length,
                        itemBuilder: (context, index) {
                          return history[index].tile;
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setArchived(
    String type,
    Map<String, Object?> record,
    bool archived,
  ) async {
    try {
      final data = Map<String, Object?>.from(record['data'] as Map)
        ..['archived'] = archived;
      final finance = context.read<FinanceProvider>();
      await finance.db.saveRecord(type, id: record['_id'] as String?,
          baseVersion: record['version'] as int?, data: data);
      unawaited(finance.synchronize());
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo actualizar: ${apiErrorMessage(error)}'),
          ),
        );
      }
    }
  }

  Widget _calendarTab() {
    final events = <({DateTime date, String title, String subtitle})>[];
    for (final record in _records['recurring'] ?? []) {
      final data = Map<String, Object?>.from(record['data'] as Map);
      if (data['enabled'] != true) continue;
      final date = DateTime.tryParse(data['nextDate'] as String? ?? '');
      if (date != null) {
        events.add((
          date: date,
          title: data['name'] as String? ?? 'Gasto recurrente',
          subtitle: money((data['amount'] as num?)?.toInt() ?? 0),
        ));
      }
    }
    for (final record in _records['debt'] ?? []) {
      final data = Map<String, Object?>.from(record['data'] as Map);
      final date = DateTime.tryParse(data['dueDate'] as String? ?? '');
      if (date != null) {
        events.add((
          date: date,
          title: data['name'] as String? ?? 'Pago de deuda',
          subtitle:
              'Pendiente: ${money((data['remainingAmount'] as num?)?.toInt() ?? 0)}',
        ));
      }
    }
    for (final record in _records['card'] ?? []) {
      final data = Map<String, Object?>.from(record['data'] as Map);
      if (data['archived'] == true) continue;
      final dueDay = (data['dueDay'] as num?)?.toInt();
      if (dueDay != null) {
        final lastDay = DateTime(
          _calendarDate.year,
          _calendarDate.month + 1,
          0,
        ).day;
        final dueDate = DateTime(
          _calendarDate.year,
          _calendarDate.month,
          dueDay.clamp(1, lastDay).toInt(),
        );
        events.add((
          date: dueDate,
          title: 'Pago de tarjeta: ${data['name']}',
          subtitle: 'Fecha de pago configurada',
        ));
      }
    }
    for (final record in _records['goal'] ?? []) {
      final data = record['data'] as Map;
      if (goalDisplayStatus(data, DateTime.now()) != 'active') continue;
      final date = DateTime.tryParse(data['targetDate'] as String? ?? '');
      if (date != null) events.add((date: date,
          title: 'Meta: ${data['name']}',
          subtitle: 'Fecha objetivo · ${record['localPending'] == true ? 'Pendiente de sincronizar' : 'Planificada'}'));
    }
    events.sort((left, right) => left.date.compareTo(right.date));
    final selectedEvents = events
        .where(
          (event) =>
              event.date.year == _calendarDate.year &&
              event.date.month == _calendarDate.month &&
              event.date.day == _calendarDate.day,
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CalendarDatePicker(
          initialDate: _calendarDate,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          onDateChanged: (value) => setState(() => _calendarDate = value),
        ),
        Text(
          'Agenda del ${_calendarDate.day}/${_calendarDate.month}/${_calendarDate.year}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (selectedEvents.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('No tienes pagos ni metas programados para esta fecha.'),
          ),
        for (final event in selectedEvents)
          ListTile(
            leading: const Icon(Icons.event_available),
            title: Text(event.title),
            subtitle: Text(event.subtitle),
          ),
      ],
    );
  }

  Widget _transportTab() {
    final fare = int.tryParse(_fare.text) ?? 0;
    final trips = int.tryParse(_tripsPerDay.text) ?? 0;
    final days = int.tryParse(_daysPerMonth.text) ?? 0;
    final monthlyTotal = fare * trips * days;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Calculadora de transporte',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text('Ingresa tus propios costos y días de desplazamiento.'),
        const SizedBox(height: 20),
        _calculatorField(_fare, 'Costo por trayecto (COP)'),
        _calculatorField(_tripsPerDay, 'Trayectos por día'),
        _calculatorField(_daysPerMonth, 'Días de desplazamiento al mes'),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            title: const Text('Proyección mensual'),
            subtitle: Text(
              '${money(monthlyTotal)} · Quincenal: ${money(monthlyTotal ~/ 2)}',
            ),
          ),
        ),
      ],
    );
  }

  Widget _transferTab() {
    final provider = context.watch<FinanceProvider>();
    final transfers = provider.transfers;
    final conflicts = provider.transferConflicts;
    return RefreshIndicator(
      onRefresh: _refreshTransfers,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.18),
                    child: const Icon(Icons.swap_horiz_rounded),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Transferencias entre tus cuentas',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'No suman ingresos ni gastos. Las comisiones se '
                          'muestran separadas.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _editTransfer(),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Nueva transferencia'),
          ),
          const SizedBox(height: 12),
          if (conflicts.isNotEmpty) ...[
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: const ListTile(
                leading: Icon(Icons.sync_problem_rounded),
                title: Text('Elige qué versión conservar'),
                subtitle: Text(
                  'Se guardaron cifradas las versiones local y del servidor. '
                  'No se aplicará ninguna hasta que elijas.',
                ),
              ),
            ),
            for (final conflict in conflicts) _transferConflictTile(conflict),
            const SizedBox(height: 8),
          ],
          if (transfers.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text(
                'Todavía no tienes transferencias propias registradas.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final transfer in transfers) _transferTile(transfer),
        ],
      ),
    );
  }

  Future<void> _refreshTransfers() async {
    await context.read<FinanceProvider>().synchronize();
    await _load();
  }

  Widget _transferConflictTile(TransferConflict conflict) {
    final local = conflict.local;
    final remote = conflict.remote;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_accountLabel(local.sourceAccountId)} → '
              '${_accountLabel(local.destinationAccountId)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Este dispositivo: ${_accountLabel(local.sourceAccountId)} → '
              '${_accountLabel(local.destinationAccountId)} · '
              '${money(local.amount)} + ${money(local.fee)} de comisión · '
              '${_formatTransferDate(local.date)}',
            ),
            Text(
              'Servidor: ${_accountLabel(remote.sourceAccountId)} → '
              '${_accountLabel(remote.destinationAccountId)} · '
              '${money(remote.amount)} + ${money(remote.fee)} de comisión · '
              '${_formatTransferDate(remote.date)}',
            ),
            if (local.description != remote.description) ...[
              const SizedBox(height: 4),
              Text(
                  'Nota local: ${local.description.isEmpty ? '—' : local.description}'),
              Text(
                  'Nota servidor: ${remote.description.isEmpty ? '—' : remote.description}'),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _resolveTransferConflict(
                    conflict,
                    keepLocal: false,
                  ),
                  child: const Text('Usar servidor'),
                ),
                FilledButton(
                  onPressed: remote.isActive
                      ? () => _resolveTransferConflict(
                            conflict,
                            keepLocal: true,
                          )
                      : null,
                  child: const Text('Conservar este dispositivo'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatTransferDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _resolveTransferConflict(
    TransferConflict conflict, {
    required bool keepLocal,
  }) async {
    final selected = keepLocal ? conflict.local : conflict.remote;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar versión'),
        content: Text(
          'Se conservará ${money(selected.amount)} con una comisión de '
          '${money(selected.fee)}. '
          '${keepLocal ? 'La versión se sincronizará con el servidor.' : 'La versión local se reemplazará.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await context.read<FinanceProvider>().resolveTransferConflict(
            conflict.localId,
            keepLocal: keepLocal,
          );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo resolver el conflicto: $error')),
        );
      }
    }
  }

  Widget _transferTile(Transfer transfer) {
    final source = _accountLabel(transfer.sourceAccountId);
    final destination = _accountLabel(transfer.destinationAccountId);
    final semantic = Theme.of(context).extension<AppSemanticColors>()!;
    final hasConflict = context
        .watch<FinanceProvider>()
        .transferConflicts
        .any((conflict) => conflict.localId == transfer.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: semantic.transfer.withValues(alpha: 0.14),
          child: Icon(Icons.swap_horiz_rounded, color: semantic.transfer),
        ),
        title: Text(
            '${money(transfer.amount)}${transfer.fee == 0 ? '' : ' + comisión ${money(transfer.fee)}'}'),
        subtitle: Text(
          '$source → $destination · '
          '${transfer.date.day}/${transfer.date.month}/${transfer.date.year}'
          '${transfer.description.isEmpty ? '' : '\n${transfer.description}'}'
          '${transfer.reversedAt != null ? '\nRevertida' : ''}'
          '${transfer.deletedAt != null ? '\nEliminada' : ''}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: transfer.description.isNotEmpty ||
            transfer.reversedAt != null ||
            transfer.deletedAt != null,
        trailing: PopupMenuButton<String>(
          enabled: transfer.deletedAt == null && !hasConflict,
          onSelected: (action) {
            if (action == 'edit') _editTransfer(transfer);
            if (action == 'reverse') _reverseTransfer(transfer);
            if (action == 'delete') _deleteTransfer(transfer);
          },
          itemBuilder: (_) => [
            if (transfer.isActive)
              const PopupMenuItem(value: 'edit', child: Text('Editar')),
            if (transfer.isActive)
              const PopupMenuItem(value: 'reverse', child: Text('Revertir')),
            if (transfer.isActive)
              const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
          ],
        ),
      ),
    );
  }

  String _accountLabel(String id) {
    final record = (_records['account'] ?? []).where(
      (item) => item['_id'] == id,
    );
    if (record.isEmpty) return 'Cuenta archivada';
    final data = Map<String, Object?>.from(record.first['data'] as Map);
    final alias = data['alias'] as String?;
    return alias?.isNotEmpty == true
        ? alias!
        : data['name'] as String? ?? 'Cuenta';
  }

  Future<void> _editTransfer([Transfer? transfer]) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TransferScreen(transfer: transfer),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _reverseTransfer(Transfer transfer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revertir transferencia'),
        content: const Text(
          'La operación dejará de afectar los saldos calculados. '
          'La comisión también se revertirá en este registro.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revertir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<FinanceProvider>().reverseTransfer(transfer.id!);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo revertir: $error')),
        );
      }
    }
  }

  Future<void> _deleteTransfer(Transfer transfer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar transferencia'),
        content: const Text(
          'La transferencia se conservará en el historial de sincronización, '
          'pero dejará de afectar los saldos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<FinanceProvider>().removeTransfer(transfer.id!);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo eliminar: $error')),
        );
      }
    }
  }

  DateTime _recurrenceDate(DateTime start, String frequency, int occurrence) {
    if (frequency == 'weekly') {
      return start.add(Duration(days: 7 * occurrence));
    }
    if (frequency == 'fortnightly') {
      return start.add(Duration(days: 14 * occurrence));
    }
    final month = start.month + occurrence;
    final lastDay = DateTime(start.year, month + 1, 0).day;
    return DateTime(start.year, month, start.day.clamp(1, lastDay).toInt());
  }

  Widget _calculatorField(TextEditingController controller, String label) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
      );

  Future<void> _edit(
    String type, [
    Map<String, Object?>? record,
  ]) async {
    final previous = record == null
        ? <String, Object?>{}
        : Map<String, Object?>.from(record['data'] as Map);
    final controllers = <String, TextEditingController>{};
    final selections = <String, String>{};
    bool includesField(_FieldDefinition field) =>
        field.key != 'endsOn' || selections['period'] == 'custom';
    for (final field in _fields[type]!) {
      final value = previous[field.key]?.toString() ?? field.defaultValue ?? '';
      if (field.options.isNotEmpty) {
        selections[field.key] =
            field.options.contains(value) ? value : field.options.first;
      } else {
        controllers[field.key] = TextEditingController(text: value);
      }
    }
    final formKey = GlobalKey<FormState>();
    var saving = false;
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => AlertDialog(
            title: Text(
              record == null
                  ? 'Agregar ${_modules[type]!.toLowerCase()}'
                  : 'Editar ${_modules[type]!.toLowerCase()}',
            ),
            content: SizedBox(
              width: 420,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final field in _fields[type]!.where(includesField))
                        if (field.options.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: selections[field.key],
                            decoration: InputDecoration(labelText: field.label),
                            items: field.options
                                .map(
                                  (option) => DropdownMenuItem(
                                    value: option,
                                    child: Text(
                                      type == 'goal' && field.key == 'icon'
                                          ? goalIconLabel(option)
                                          : type == 'goal' && field.key == 'priority'
                                              ? goalPriorityLabel(option)
                                              : type == 'goal' && field.key == 'status'
                                                  ? goalStatusLabel(option)
                                                  : field.key == 'institution'
                                          ? _institutionLabel(option)
                                          : field.key == 'period' ||
                                                  field.key == 'frequency'
                                              ? _periodLabel(option)
                                              : _kindLabel(option),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              if (value != null) {
                                updateDialog(
                                  () => selections[field.key] = value,
                                );
                              }
                            },
                          )
                        else
                          TextFormField(
                            controller: controllers[field.key],
                            maxLength: field.maxLength,
                            keyboardType: field.numeric
                                ? TextInputType.number
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: field.label,
                              border: const OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (field.optional && text.isEmpty) return null;
                              if (field.numeric) {
                                final parsed = int.tryParse(text);
                                final minimum =
                                    type == 'budget' && field.key == 'amount'
                                        ? 1
                                        : 0;
                                if (parsed == null || parsed < minimum) {
                                  return 'Ingresa un valor entero válido';
                                }
                              }
                              if (field.key == 'name' &&
                                  (text.isEmpty ||
                                      text.length > (field.maxLength ?? 120))) {
                                return 'Ingresa un nombre válido';
                              }
                              if (field.maxLength != null &&
                                  text.length > field.maxLength!) {
                                return 'Máximo ${field.maxLength} caracteres';
                              }
                              if (field.key == 'last4' &&
                                  !RegExp(r'^\d{4}$').hasMatch(text)) {
                                return 'Ingresa exactamente cuatro dígitos';
                              }
                              if (field.key == 'category' && text.isEmpty) {
                                return 'Ingresa una categoría';
                              }
                              if (type == 'goal' && (field.key == 'startsOn' || field.key == 'targetDate') && text.isNotEmpty) {
                                if (BudgetPeriod.parseDate(text) == null) return 'Ingresa una fecha válida (AAAA-MM-DD)';
                                final start = BudgetPeriod.parseDate(controllers['startsOn']?.text.trim());
                                final end = BudgetPeriod.parseDate(controllers['targetDate']?.text.trim());
                                if (start != null && end != null && end.isBefore(start)) return 'La fecha objetivo debe ser posterior o igual al inicio';
                              }
                              if (type == 'budget' &&
                                  (field.key == 'startsOn' ||
                                      field.key == 'endsOn')) {
                                final date = BudgetPeriod.parseDate(text);
                                if (date == null) {
                                  return 'Ingresa una fecha válida (AAAA-MM-DD)';
                                }
                                final start = BudgetPeriod.parseDate(
                                  controllers['startsOn']?.text.trim(),
                                );
                                if (field.key == 'endsOn' &&
                                    start != null &&
                                    date.isBefore(start)) {
                                  return 'El fin debe ser igual o posterior al inicio';
                                }
                              } else if (field.key == 'startsOn' ||
                                  field.key == 'nextDate' ||
                                  (field.key == 'verifiedOn' &&
                                      text.isNotEmpty)) {
                                if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
                                    .hasMatch(text)) {
                                  return 'Usa el formato AAAA-MM-DD';
                                }
                              }
                              if (field.key == 'verifiedBalance' &&
                                  text.isNotEmpty &&
                                  (controllers['verifiedOn']
                                          ?.text
                                          .trim()
                                          .isEmpty ??
                                      true)) {
                                return 'Indica la fecha de verificación';
                              }
                              if (field.key == 'verifiedOn' &&
                                  text.isNotEmpty &&
                                  (controllers['verifiedBalance']
                                          ?.text
                                          .trim()
                                          .isEmpty ??
                                      true)) {
                                return 'Indica el saldo verificado';
                              }
                              return null;
                            },
                          ),
                      const SizedBox(height: 8),
                      const Text(
                        'Los valores y fechas corresponden a tus propios datos.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed:
                    saving ? null : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        updateDialog(() => saving = true);
                        try {
                          final data = <String, Object?>{};
                          for (final field
                              in _fields[type]!.where(includesField)) {
                            if (field.options.isNotEmpty) {
                              final value = selections[field.key]!;
                              data[field.key] = field.key == 'enabled' ||
                                      field.key == 'archived'
                                  ? value == 'true'
                                  : value;
                            } else if (field.numeric) {
                              final text = controllers[field.key]!.text.trim();
                              if (field.optional && text.isEmpty) continue;
                              data[field.key] = int.parse(
                                text,
                              );
                            } else {
                              final text = controllers[field.key]!.text.trim();
                              if (field.optional && text.isEmpty &&
                                  !(type == 'goal' && const {'description', 'startsOn'}.contains(field.key))) continue;
                              data[field.key] = text;
                            }
                          }
                          if (type == 'goal') {
                            data['savedAmount'] =
                                (previous['savedAmount'] as num?)?.toInt() ?? 0;
                          }
                          final finance = context.read<FinanceProvider>();
                          await finance.db.saveRecord(
                                type,
                                id: record?['_id'] as String?,
                                baseVersion: record?['version'] as int?,
                                data: data,
                              );
                          if (finance.db.supportsOfflineRecord(type)) {
                            unawaited(finance.synchronize());
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } catch (error) {
                          if (dialogContext.mounted) {
                            updateDialog(() => saving = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'No se pudo guardar: ${apiErrorMessage(error)}',
                                ),
                              ),
                            );
                          }
                        }
                      },
                child: saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Guardar'),
              ),
            ],
          ),
        ),
      );
      if (saved == true && mounted) await _load();
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Future<void> _delete(String type, Map<String, Object?> record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar este registro?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final finance = context.read<FinanceProvider>();
      await finance.db.removeRecord(type, record['_id'] as String,
          baseVersion: record['version'] as int?);
      if (finance.db.supportsOfflineRecord(type)) {
        unawaited(finance.synchronize());
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo eliminar: ${apiErrorMessage(error)}'),
          ),
        );
      }
    }
  }

  String _kindLabel(String value) => switch (value) {
        'income' => 'Ingreso',
        'expense' => 'Gasto',
        'both' => 'Ambos',
        'cash' => 'Efectivo',
        'checking' => 'Cuenta corriente',
        'savings' => 'Ahorros',
        'debit' => 'Tarjeta débito',
        'wallet' => 'Billetera digital',
        'other' => 'Otro',
        'system' => 'Automático',
        'dark' => 'Oscuro',
        'light' => 'Claro',
        'true' => 'Activo',
        'false' => 'Inactivo',
        _ => value,
      };

  String _institutionLabel(String value) => switch (value) {
        'nequi' => 'Nequi',
        'bancolombia' => 'Bancolombia',
        'nu' => 'Nu Colombia',
        'other' => 'Otra / sin entidad',
        _ => value,
      };

  Color _institutionColor(String? institution) => switch (institution) {
        'nequi' => Colors.purple,
        'bancolombia' => Colors.amber.shade700,
        'nu' => Colors.deepPurple,
        _ => Theme.of(context).colorScheme.primary,
      };

  IconData _institutionIcon(String? institution, String type) =>
      switch (institution) {
        'nequi' => Icons.account_balance_wallet_outlined,
        'bancolombia' => Icons.account_balance_outlined,
        'nu' => Icons.credit_card_outlined,
        _ => _moduleIcon(type),
      };

  String _periodLabel(String value) => switch (value) {
        'monthly' => 'Mensual',
        'fortnightly' => 'Quincenal',
        'weekly' => 'Semanal',
        'custom' => 'Personalizado',
        _ => value,
      };

  IconData _moduleIcon(String type) => switch (type) {
        'category' => Icons.category_outlined,
        'account' => Icons.account_balance_outlined,
        'card' => Icons.credit_card_outlined,
        'budget' => Icons.pie_chart_outline,
        'goal' => Icons.flag_outlined,
        'debt' => Icons.request_quote_outlined,
        'recurring' => Icons.event_repeat,
        _ => Icons.settings_outlined,
      };
}
