import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';

import '../data/api_config.dart';
import '../providers/auth_provider.dart';
import '../providers/finance_provider.dart';
import '../services/payment_notification_service.dart';
import '../utils/money.dart';

class _FieldDefinition {
  final String key;
  final String label;
  final bool numeric;
  final List<String> options;
  final String? defaultValue;

  const _FieldDefinition(
    this.key,
    this.label, {
    this.numeric = false,
    this.options = const [],
    this.defaultValue,
  });
}

class FinanceModulesScreen extends StatefulWidget {
  const FinanceModulesScreen({super.key});

  @override
  State<FinanceModulesScreen> createState() => _FinanceModulesScreenState();
}

class _FinanceModulesScreenState extends State<FinanceModulesScreen> {
  static const _modules = <String, String>{
    'category': 'Categorías',
    'account': 'Cuentas',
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
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition(
        'kind',
        'Tipo',
        options: ['cash', 'checking', 'savings', 'other'],
        defaultValue: 'cash',
      ),
      const _FieldDefinition(
        'initialBalance',
        'Saldo inicial (COP)',
        numeric: true,
        defaultValue: '0',
      ),
    ],
    'card': [
      const _FieldDefinition('name', 'Nombre'),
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
    ],
    'budget': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition('amount', 'Límite (COP)', numeric: true),
      const _FieldDefinition(
        'period',
        'Período',
        options: ['monthly', 'fortnightly'],
        defaultValue: 'monthly',
      ),
      const _FieldDefinition('category', 'Categoría (opcional)'),
      _FieldDefinition('startsOn', 'Inicio (AAAA-MM-DD)', defaultValue: _today),
    ],
    'goal': [
      const _FieldDefinition('name', 'Nombre'),
      const _FieldDefinition('targetAmount', 'Meta (COP)', numeric: true),
      const _FieldDefinition(
        'savedAmount',
        'Ahorrado (COP)',
        numeric: true,
        defaultValue: '0',
      ),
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
  bool? _notificationsAllowed;
  DateTime _calendarDate = DateTime.now();
  final _fare = TextEditingController();
  final _tripsPerDay = TextEditingController();
  final _daysPerMonth = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _fare.dispose();
    _tripsPerDay.dispose();
    _daysPerMonth.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final finance = context.read<FinanceProvider>();
      for (final type in _modules.keys) {
        _records[type] = await finance.db.records(type);
      }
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
              title: data['name'] as String? ?? 'Gasto recurrente',
              body:
                  'Pago programado: ${money((data['amount'] as num).toInt())}',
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
              title: 'Pago: ${data['name']}',
              body:
                  'Saldo pendiente: ${money((data['remainingAmount'] as num).toInt())}',
              date: date,
            ),
          );
        }
      }
      final now = DateTime.now();
      for (final record in _records['card'] ?? []) {
        final data = Map<String, Object?>.from(record['data'] as Map);
        final dueDay = (data['dueDay'] as num).toInt();
        final used = finance.movements
            .where((movement) =>
                movement.cardId == record['_id'] && !movement.income)
            .fold(0, (sum, movement) => sum + movement.amount);
        for (var monthOffset = 0; monthOffset < 3; monthOffset++) {
          final month = now.month + monthOffset;
          final lastDay = DateTime(now.year, month + 1, 0).day;
          final dueDate =
              DateTime(now.year, month, dueDay.clamp(1, lastDay).toInt());
          if (dueDate.isBefore(DateTime(now.year, now.month, now.day)))
            continue;
          reminders.add(PaymentReminder(
            id: 'card:${record['_id']}:${dueDate.year}-${dueDate.month}',
            title: 'Pago de tarjeta: ${data['name']}',
            body: 'Consumos registrados: ${money(used)}',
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
        appBar: AppBar(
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
                : DefaultTabController(
                    length: _modules.length + 2,
                    child: Column(
                      children: [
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
                              ]),
                          ),
                        ),
                      ],
                    ),
                  ),
      );

  Widget _moduleTab(String type) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: () => _edit(type),
                icon: const Icon(Icons.add),
                label: Text('Agregar ${_modules[type]!.toLowerCase()}'),
              ),
            ),
            if ((_records[type] ?? []).isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Text(
                  'Aún no tienes ${_modules[type]!.toLowerCase()} registrados.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final record in _records[type] ?? [])
              _recordTile(type, record),
          ],
        ),
      );

  Widget _recordTile(String type, Map<String, Object?> record) {
    final data = Map<String, Object?>.from(record['data'] as Map);
    final finance = context.watch<FinanceProvider>();
    var spending = 0;
    for (final movement in finance.movements) {
      if (!movement.income &&
          (type != 'account' || movement.accountId == record['_id']) &&
          (type != 'card' || movement.cardId == record['_id'])) {
        spending += movement.amount;
      }
    }
    final title = data['name'] as String? ??
        data['displayName'] as String? ??
        _modules[type]!;
    final details = <String>[];
    if (type == 'account') {
      final balance = (data['initialBalance'] as num).toInt() +
          finance.movements
              .where((movement) => movement.accountId == record['_id'])
              .fold<int>(
                0,
                (sum, movement) =>
                    sum +
                    (movement.income ? movement.amount : -movement.amount),
              );
      details.add('Saldo: ${money(balance)}');
    }
    if (type == 'card') {
      details.add('Uso registrado: ${money(spending)}');
    }
    if (type == 'budget') {
      final startDate = DateTime.parse(data['startsOn'] as String);
      final now = DateTime.now();
      final inPeriod = finance.movements.where((movement) {
        if (movement.income ||
            movement.date.isBefore(DateTime(
              startDate.year,
              startDate.month,
              startDate.day,
            ))) {
          return false;
        }
        if (movement.date.year != now.year ||
            movement.date.month != now.month) {
          return false;
        }
        if (data['period'] == 'fortnightly' &&
            (movement.date.day <= 15) != (now.day <= 15)) {
          return false;
        }
        final category = data['category'] as String? ?? '';
        return category.isEmpty || movement.category == category;
      }).fold(0, (sum, movement) => sum + movement.amount);
      details.add(
          'Usado: ${money(inPeriod)} / ${money((data['amount'] as num).toInt())}');
    }
    if (type == 'goal') {
      final saved = (data['savedAmount'] as num).toInt();
      final target = (data['targetAmount'] as num).toInt();
      final progress = (saved / target * 100).clamp(0, 100).round();
      details.add('Avance: $progress% · Restan ${money(target - saved)}');
      final contribution = (data['monthlyContribution'] as num?)?.toInt() ?? 0;
      if (contribution > 0 && target > saved) {
        final months = ((target - saved) / contribution).ceil();
        details.add('Proyección: $months meses con tu aporte estimado');
      }
    }
    for (final entry in data.entries) {
      if (entry.key == 'name' ||
          entry.value == null ||
          entry.value.toString().isEmpty) {
        continue;
      }
      final value = switch (entry.key) {
        'amount' ||
        'initialBalance' ||
        'creditLimit' ||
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
      child: ListTile(
        leading: Icon(_moduleIcon(type)),
        title: Text(title),
        subtitle: Text(details.join(' · ')),
        trailing: PopupMenuButton<String>(
          onSelected: (action) {
            if (action == 'edit') _edit(type, record);
            if (action == 'delete') _delete(type, record);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Editar')),
            PopupMenuItem(value: 'delete', child: Text('Eliminar')),
          ],
        ),
      ),
    );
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
          'Pagos del ${_calendarDate.day}/${_calendarDate.month}/${_calendarDate.year}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (selectedEvents.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('No tienes pagos registrados para esta fecha.'),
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
                      for (final field in _fields[type]!)
                        if (field.options.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: selections[field.key],
                            decoration: InputDecoration(labelText: field.label),
                            items: field.options
                                .map(
                                  (option) => DropdownMenuItem(
                                    value: option,
                                    child: Text(_kindLabel(option)),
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
                            keyboardType: field.numeric
                                ? TextInputType.number
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: field.label,
                              border: const OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (field.numeric) {
                                final parsed = int.tryParse(text);
                                if (parsed == null || parsed < 0) {
                                  return 'Ingresa un valor entero válido';
                                }
                              }
                              if (field.key == 'name' &&
                                  (text.isEmpty || text.length > 120)) {
                                return 'Ingresa un nombre válido';
                              }
                              if (field.key == 'category' && text.isEmpty) {
                                return 'Ingresa una categoría';
                              }
                              if (field.key == 'startsOn' ||
                                  field.key == 'nextDate') {
                                if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
                                    .hasMatch(text)) {
                                  return 'Usa el formato AAAA-MM-DD';
                                }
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
                          for (final field in _fields[type]!) {
                            if (field.options.isNotEmpty) {
                              final value = selections[field.key]!;
                              data[field.key] = field.key == 'enabled'
                                  ? value == 'true'
                                  : value;
                            } else if (field.numeric) {
                              data[field.key] = int.parse(
                                controllers[field.key]!.text.trim(),
                              );
                            } else {
                              data[field.key] =
                                  controllers[field.key]!.text.trim();
                            }
                          }
                          await context.read<FinanceProvider>().db.saveRecord(
                                type,
                                id: record?['_id'] as String?,
                                data: data,
                              );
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
      await context
          .read<FinanceProvider>()
          .db
          .removeRecord(type, record['_id'] as String);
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
        'other' => 'Otra',
        'true' => 'Activo',
        'false' => 'Inactivo',
        _ => value,
      };

  String _periodLabel(String value) => switch (value) {
        'monthly' => 'Mensual',
        'fortnightly' => 'Quincenal',
        'weekly' => 'Semanal',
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
