import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../models/goal_entry.dart';
import '../models/goal_milestone.dart';
import '../models/goal_reservation.dart';
import '../providers/finance_provider.dart';
import '../utils/goal_pace.dart';
import '../utils/goal_projection.dart';
import '../utils/money.dart';
import 'goal_milestones_panel.dart';
import 'goal_calendar_panel.dart';
import 'goal_simulator_dialog.dart';
import 'goal_overview_card.dart';

class GoalDetailScreen extends StatefulWidget {
  const GoalDetailScreen({
    required this.goal,
    required this.onGoalChanged,
    this.startContribution = false,
    super.key,
  });

  final Map<String, Object?> goal;
  final ValueChanged<Map<String, Object?>> onGoalChanged;
  final bool startContribution;

  @override
  State<GoalDetailScreen> createState() => _GoalDetailScreenState();
}

class _GoalDetailScreenState extends State<GoalDetailScreen> {
  late Map<String, Object?> _goal = widget.goal;
  late Future<List<GoalEntry>> _entries;
  late Future<List<GoalReservation>> _reservations;
  late Future<List<Map<String, Object?>>> _accounts;
  bool _contributionOpened = false;

  String get _goalId => _goal['_id'] as String;
  Map<String, Object?> get _data =>
      Map<String, Object?>.from(_goal['data'] as Map);
  int get _saved => (_data['savedAmount'] as num?)?.toInt() ?? 0;
  int get _target => (_data['targetAmount'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    final finance = context.read<FinanceProvider>();
    _entries = finance.goalEntries(_goalId);
    _reservations = finance.goalReservations(_goalId);
    _accounts = finance.db.records('account');
    if (widget.startContribution) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_openInitialContribution()),
      );
    }
  }

  Future<void> _openInitialContribution() async {
    try {
      await _entries;
    } catch (_) {
      return;
    }
    if (mounted &&
        !_contributionOpened &&
        ModalRoute.of(context)?.isCurrent == true) {
      await _recordEntry('contribution');
    }
  }

  Future<void> _refresh() async {
    try {
      await _reloadGoal();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo actualizar la meta: $error')),
        );
      }
    }
  }

  Future<void> _recordEntry(String operation) async {
    if (operation == 'contribution') _contributionOpened = true;
    final amount = TextEditingController();
    final note = TextEditingController();
    var kind = 'manual';
    var entryDate = DateTime.now();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(operation == 'contribution'
              ? 'Registrar aporte'
              : 'Retirar de la meta'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amount,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Valor en COP',
                    prefixText: '\$ ',
                  ),
                  validator: (value) {
                    final parsed = int.tryParse(value ?? '');
                    if (parsed == null || parsed <= 0) {
                      return 'Ingresa un valor entero positivo';
                    }
                    if (operation == 'withdrawal' && parsed > _saved) {
                      return 'Supera el saldo disponible de la meta';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: const [
                    DropdownMenuItem(value: 'manual', child: Text('Manual')),
                    DropdownMenuItem(
                      value: 'recurring',
                      child: Text('Recurrente'),
                    ),
                    DropdownMenuItem(
                      value: 'extraordinary',
                      child: Text('Extraordinario'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => kind = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: note,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Nota opcional',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: const Text('Fecha'),
                  subtitle: Text(_formatDate(entryDate)),
                  onTap: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: entryDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (selected != null) {
                      setDialogState(() => entryDate = selected);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) {
      amount.dispose();
      note.dispose();
      return;
    }

    try {
      await context.read<FinanceProvider>().saveGoalEntry(
            goalId: _goalId,
            operation: operation,
            kind: kind,
            amount: int.parse(amount.text),
            date: entryDate,
            note: note.text,
          );
      await _reloadGoal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Cambio guardado y en cola de sincronización.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar el cambio: $error')),
        );
      }
    } finally {
      amount.dispose();
      note.dispose();
    }
  }

  Future<void> _showSimulator() async {
    final data = _data;
    final now = DateTime.now();
    final cutoff = DateTime(now.year, now.month, 1);
    final start = DateTime(now.year, now.month - 3, 1);
    final recent = context.read<FinanceProvider>().movements.where((movement) {
      final date = DateTime(movement.date.year, movement.date.month, 1);
      return !date.isBefore(start) && date.isBefore(cutoff);
    });
    final monthlyNet = recent.fold<int>(
          0,
          (sum, movement) =>
              sum + (movement.income ? movement.amount : -movement.amount),
        ) ~/
        3;
    await showDialog<void>(
      context: context,
      builder: (context) => GoalSimulatorDialog(
        targetAmount: _target,
        savedAmount: _saved,
        targetDate: DateTime.tryParse(data['targetDate'] as String? ?? ''),
        estimatedMonthlyNet: monthlyNet,
      ),
    );
  }

  Future<void> _editEntry(GoalEntry entry) async {
    final amount = TextEditingController(text: entry.amount.toString());
    final note = TextEditingController(text: entry.note);
    final formKey = GlobalKey<FormState>();
    var operation = entry.operation;
    var kind = entry.kind;
    var entryDate = entry.date;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Editar registro de la meta'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: operation,
                    decoration: const InputDecoration(labelText: 'Operación'),
                    items: const [
                      DropdownMenuItem(
                        value: 'contribution',
                        child: Text('Aporte'),
                      ),
                      DropdownMenuItem(
                        value: 'withdrawal',
                        child: Text('Retiro'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => operation = value);
                      }
                    },
                  ),
                  TextFormField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Valor en COP',
                      prefixText: '\$ ',
                    ),
                    validator: (value) {
                      final parsed = int.tryParse(value ?? '');
                      if (parsed == null ||
                          parsed <= 0 ||
                          parsed > 1000000000000) {
                        return 'Ingresa un valor positivo válido';
                      }
                      if (operation == 'withdrawal' && parsed > _saved) {
                        return 'Supera el saldo disponible de la meta';
                      }
                      return null;
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: kind,
                    decoration: const InputDecoration(labelText: 'Tipo'),
                    items: const [
                      DropdownMenuItem(value: 'manual', child: Text('Manual')),
                      DropdownMenuItem(
                        value: 'recurring',
                        child: Text('Recurrente'),
                      ),
                      DropdownMenuItem(
                        value: 'extraordinary',
                        child: Text('Extraordinario'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => kind = value);
                    },
                  ),
                  TextFormField(
                    controller: note,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Nota opcional',
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_today_outlined),
                    title: const Text('Fecha'),
                    subtitle: Text(_formatDate(entryDate)),
                    onTap: () async {
                      final selected = await showDatePicker(
                        context: context,
                        initialDate: entryDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (selected != null) {
                        setDialogState(() => entryDate = selected);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Guardar edición'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) {
      amount.dispose();
      note.dispose();
      return;
    }

    try {
      await context.read<FinanceProvider>().editGoalEntry(
            entry: entry,
            operation: operation,
            kind: kind,
            amount: int.parse(amount.text),
            date: entryDate,
            note: note.text,
          );
      await _reloadGoal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Edición auditada y guardada.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo editar el registro: $error')),
        );
      }
    } finally {
      amount.dispose();
      note.dispose();
    }
  }

  Future<void> _reverseEntry(GoalEntry entry) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revertir registro'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Se creará un asiento compensatorio por ${money(entry.amount)}. '
              'El registro original se conservará en el historial.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Motivo (opcional)',
              ),
            ),
          ],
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
    if (confirmed != true || !mounted) {
      note.dispose();
      return;
    }
    try {
      await context.read<FinanceProvider>().reverseGoalEntry(
            entry,
            date: DateTime.now(),
            note: note.text,
          );
      await _reloadGoal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reversión contable registrada.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo revertir el registro: $error')),
        );
      }
    } finally {
      note.dispose();
    }
  }

  Future<void> _resolveEntryConflict(GoalEntry entry) async {
    final keepLocal = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aporte o retiro sin sincronizar'),
        content: const Text(
          'El servidor rechazó esta edición o reversión. Puedes reintentar el '
          'cambio local o descartarlo para conservar el registro del servidor.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Usar servidor'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reintentar cambio'),
          ),
        ],
      ),
    );
    if (keepLocal == null || !mounted) return;
    try {
      await context.read<FinanceProvider>().resolveGoalEntryConflict(
            localId: entry.id,
            keepLocal: keepLocal,
          );
      await _reloadGoal();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo resolver el conflicto: $error')),
        );
      }
    }
  }

  Future<void> _reloadGoal() async {
    if (!mounted) return;
    final finance = context.read<FinanceProvider>();
    final goalId = _goalId;
    final records = await finance.db.records('goal');
    if (!mounted) return;
    final match = records.where((item) => item['_id'] == goalId).firstOrNull;
    if (match != null) {
      GoalMilestone.preserveLatest(match['data'] as Map, _data);
    }
    setState(() {
      if (match != null) _goal = match;
      _entries = finance.goalEntries(goalId);
      _reservations = finance.goalReservations(goalId);
      _accounts = finance.db.records('account');
    });
    if (match != null) widget.onGoalChanged(match);
    await _entries;
  }

  Future<void> _saveMilestones(List<GoalMilestone> milestones) async {
    final database = context.read<FinanceProvider>().db;
    final ordered = milestones.toList()
      ..sort((left, right) => left.amount.compareTo(right.amount));
    final version = await database.saveGoalMilestones(
      goalId: _goalId,
      version: (_data['milestoneVersion'] as int?) ?? 0,
      milestones: ordered,
    );
    if (mounted) {
      final updated = {
        ..._goal,
        'data': {
          ..._data,
          'milestones': ordered.map((item) => item.toMap()).toList(),
          'milestoneVersion': version,
        },
      };
      setState(() => _goal = updated);
      widget.onGoalChanged(updated);
    }
  }

  Future<void> _editReservation({
    List<GoalReservation> existing = const [],
  }) async {
    final finance = context.read<FinanceProvider>();
    final accounts = await finance.db.records('account');
    final activeAccounts = accounts.where((account) {
      final data = account['data'] as Map;
      return data['archived'] != true;
    }).toList();
    if (activeAccounts.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Primero registra una cuenta activa.')),
        );
      }
      return;
    }

    final amount = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final initialReservations = existing
        .where(
          (reservation) => activeAccounts.any(
            (account) => account['_id'] == reservation.accountId,
          ),
        )
        .toList();
    final initialReservation =
        initialReservations.isEmpty ? null : initialReservations.first;
    String? selectedAccountId = initialReservation?.accountId ??
        (activeAccounts.first['_id'] as String);
    amount.text = initialReservation?.amount.toString() ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Reservar dinero por cuenta'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedAccountId,
                  decoration: const InputDecoration(labelText: 'Cuenta'),
                  items: activeAccounts.map((account) {
                    final data = account['data'] as Map;
                    final alias = data['alias'] as String? ?? '';
                    return DropdownMenuItem(
                      value: account['_id'] as String,
                      child: Text(
                        alias.isEmpty
                            ? data['name'] as String? ?? 'Cuenta'
                            : alias,
                      ),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    final reserved = existing
                        .where((item) => item.accountId == value)
                        .toList();
                    setDialogState(() {
                      selectedAccountId = value;
                      amount.text = reserved.isEmpty
                          ? ''
                          : reserved.first.amount.toString();
                    });
                  },
                ),
                TextFormField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Valor a reservar (COP)',
                    prefixText: '\$ ',
                  ),
                  validator: (value) {
                    final parsed = int.tryParse(value ?? '');
                    if (parsed == null ||
                        parsed <= 0 ||
                        parsed > 1000000000000) {
                      return 'Ingresa un valor positivo válido';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'El servidor valida el saldo registrado y las demás reservas. '
                  'Reservar no registra un gasto ni aporta automáticamente.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Guardar reserva'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) {
      amount.dispose();
      return;
    }
    try {
      await finance.saveGoalReservation(
        goalId: _goalId,
        accountId: selectedAccountId!,
        amount: int.parse(amount.text),
      );
      await _reloadGoal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reserva de cuenta guardada.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo reservar el dinero: $error')),
        );
      }
    } finally {
      amount.dispose();
    }
  }

  Future<void> _releaseReservation(GoalReservation reservation) async {
    try {
      await context.read<FinanceProvider>().removeGoalReservation(
            goalId: _goalId,
            accountId: reservation.accountId,
          );
      await _reloadGoal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reserva liberada.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo liberar la reserva: $error')),
        );
      }
    }
  }

  Future<void> _resolveReservationConflict(
    GoalReservation reservation,
  ) async {
    final keepLocal = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reserva sin sincronizar'),
        content: const Text(
          'El servidor rechazó esta reserva. Puedes reintentar el cambio local '
          'después de revisar saldo y meta, o descartar solo el cambio local.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Descartar cambio local'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
    if (keepLocal == null || !mounted) return;
    try {
      await context.read<FinanceProvider>().resolveGoalReservationConflict(
            goalId: _goalId,
            accountId: reservation.accountId,
            keepLocal: keepLocal,
          );
      await _reloadGoal();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo resolver el conflicto: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final name = data['name'] as String? ?? 'Meta de ahorro';
    final remaining = (_target - _saved).clamp(0, _target);
    final progress =
        _target <= 0 ? 0.0 : (_saved / _target).clamp(0, 1).toDouble();
    final targetDate = DateTime.tryParse(data['targetDate'] as String? ?? '');
    final projection = targetDate == null
        ? null
        : GoalProjection(
            targetAmount: _target,
            savedAmount: _saved,
            today: DateTime.now(),
            targetDate: targetDate,
          );

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
          children: [
            _hero(name, data, progress, remaining),
            if ((data['description'] as String? ?? '').isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(data['description'] as String)),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _recordEntry('contribution'),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Aportar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _saved > 0 ? () => _recordEntry('withdrawal') : null,
                    icon: const Icon(Icons.south_east_rounded),
                    label: const Text('Retirar'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.schedule_rounded),
                    title: const Text('Proyección'),
                    subtitle: Text(
                      projection == null
                          ? 'Define una fecha objetivo para analizar la viabilidad.'
                          : projection.deadlinePassed
                              ? 'La fecha objetivo ya pasó. Ajusta el plazo o el aporte.'
                              : 'Faltan ${projection.daysRemaining} días · '
                                  'Aporte mensual requerido: '
                                  '${projection.monthlyContribution == null ? '—' : money(projection.monthlyContribution!)}',
                    ),
                  ),
                  _paceTile(targetDate),
                  ListTile(
                    leading: const Icon(Icons.calculate_outlined),
                    title: const Text('Simulador de ahorro'),
                    subtitle: const Text(
                      'Prueba aportes alternativos sin crear movimientos.',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _showSimulator,
                  ),
                ],
              ),
            ),
            if (projection != null && !projection.deadlinePassed) ...[
              const SizedBox(height: 12),
              _contributionPlan(projection),
            ],
            const SizedBox(height: 12),
            GoalMilestonesPanel(
              items: GoalMilestone.readList(data['milestones']),
              target: _target,
              saved: _saved,
              onChanged: _saveMilestones,
            ),
            const SizedBox(height: 12),
            _reservationPanel(),
            const SizedBox(height: 12),
            FutureBuilder<List<GoalEntry>>(
              future: _entries,
              builder: (context, snapshot) => snapshot.hasData && !snapshot.hasError
                  ? GoalCalendarPanel(entries: snapshot.data!)
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 20),
            Text('Actividad', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            FutureBuilder<List<GoalEntry>>(
              future: _entries,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Card(
                    child: ListTile(
                      title: const Text('No se pudo cargar el historial'),
                      subtitle: Text('${snapshot.error}'),
                      trailing: IconButton(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  );
                }
                final entries = snapshot.data ?? const <GoalEntry>[];
                if (entries.isEmpty) {
                  return const Card(
                    child: ListTile(
                      leading: Icon(Icons.savings_outlined),
                      title: Text('Aún no hay aportes ni retiros'),
                      subtitle: Text('Los cambios se registrarán aquí.'),
                    ),
                  );
                }
                return Column(
                  children: entries.map(_entryTile).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _contributionPlan(GoalProjection projection) {
    final theme = Theme.of(context);
    return Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tu plan de ahorro', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        Text('Aportes requeridos para alcanzar el objetivo en la fecha elegida. No crean movimientos.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 14),
        for (final (label, amount) in [
          ('Cada día', projection.dailyContribution),
          ('Cada semana', projection.weeklyContribution),
          ('Cada 14 días', projection.fortnightlyContribution),
          ('Cada mes', projection.monthlyContribution),
        ]) Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(children: [
          Expanded(child: Text(label)),
          Flexible(child: Text(amount == null ? '—' : money(amount), textAlign: TextAlign.end,
            style: theme.textTheme.titleMedium)),
        ])),
      ],
    )));
  }

  Widget _paceTile(DateTime? targetDate) => FutureBuilder<List<GoalEntry>>(
        future: _entries,
        builder: (context, snapshot) {
          final entries = snapshot.data;
          if (entries == null) return const SizedBox.shrink();
          final createdAt =
              DateTime.tryParse(_data['startsOn'] as String? ?? '') ??
              DateTime.tryParse(_goal['createdAt'] as String? ?? '')?.toLocal();
          final pace = GoalPace.calculate(
            target: _target,
            saved: _saved,
            now: DateTime.now(),
            start: createdAt,
            deadline: targetDate,
            entries: entries,
          );
          final title = switch (pace.status) {
            GoalPaceStatus.noSchedule => 'Sin calendario de ahorro',
            GoalPaceStatus.reviewRequired => 'Ritmo pendiente de revisión',
            GoalPaceStatus.completed => 'Meta alcanzada',
            GoalPaceStatus.onTrack => 'Al ritmo esperado',
            GoalPaceStatus.ahead => 'Por delante del ritmo esperado',
            GoalPaceStatus.behind => 'Por debajo del ritmo esperado',
            GoalPaceStatus.overdue => 'Plazo vencido',
          };
          final expected = pace.expected;
          return ListTile(
            leading: const Icon(Icons.timeline_outlined),
            title: Text(title),
            subtitle: Text(
              expected == null
                  ? switch (pace.status) {
                      GoalPaceStatus.reviewRequired =>
                        'Resuelve los conflictos del historial para calcular el ritmo.',
                      GoalPaceStatus.noSchedule =>
                        'Usa una fecha objetivo posterior al inicio de la meta.',
                      _ => 'Ahorrado a hoy: ${money(pace.actual)}',
                    }
                  : 'A hoy: ${money(pace.actual)} · '
                      'Esperado a ritmo constante: ${money(expected)}',
            ),
          );
        },
      );

  Widget _reservationPanel() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Dinero reservado',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Agregar o editar reserva',
                    onPressed: () async {
                      final reservations = await _reservations;
                      if (mounted)
                        await _editReservation(existing: reservations);
                    },
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              Text(
                'Apartado por cuenta; no se suma al ahorro ni se registra como gasto.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<GoalReservation>>(
                future: _reservations,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return Text(
                      'No se pudieron cargar las reservas: ${snapshot.error}',
                    );
                  }
                  final reservations = snapshot.data ?? const [];
                  if (reservations.isEmpty) {
                    return const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.account_balance_wallet_outlined),
                      title: Text('Todavía no hay dinero reservado'),
                    );
                  }
                  return FutureBuilder<List<Map<String, Object?>>>(
                    future: _accounts,
                    builder: (context, accountSnapshot) {
                      final accounts = accountSnapshot.data ?? const [];
                      return Column(
                        children: reservations.map((reservation) {
                          final matched = accounts.where(
                            (account) =>
                                account['_id'] == reservation.accountId,
                          );
                          final data = matched.isEmpty
                              ? null
                              : matched.first['data'] as Map;
                          final name = data == null
                              ? 'Cuenta archivada'
                              : data['alias'] as String? ??
                                  data['name'] as String? ??
                                  'Cuenta';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.lock_outline),
                            title: Text(name),
                            subtitle: Text(
                              '${money(reservation.amount)}'
                              '${reservation.conflicted ? ' · Requiere revisión' : ''}'
                              '${reservation.pendingRemoval ? ' · Liberación pendiente' : ''}'
                              '${reservation.pending && !reservation.conflicted && !reservation.pendingRemoval ? ' · Sincronización pendiente' : ''}',
                            ),
                            trailing: reservation.conflicted
                                ? IconButton(
                                    tooltip: 'Resolver conflicto',
                                    onPressed: () =>
                                        _resolveReservationConflict(
                                            reservation),
                                    icon: Icon(
                                      Icons.sync_problem,
                                      color:
                                          Theme.of(context).colorScheme.error,
                                    ),
                                  )
                                : reservation.pending
                                    ? const Icon(Icons.sync)
                                    : IconButton(
                                        tooltip: 'Liberar reserva',
                                        onPressed: () =>
                                            _releaseReservation(reservation),
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                        ),
                                      ),
                          );
                        }).toList(),
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      );

  Widget _hero(
    String name,
    Map<String, Object?> data,
    double progress,
    int remaining,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.surfaceContainerHighest, scheme.surface],
          ),
        ),
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PRIORIDAD ${goalPriorityLabel(data['priority'] as String?).toUpperCase()}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Icon(goalIcon(data['icon'] as String?), size: 32),
                      const SizedBox(height: 8),
                      Text(name, style: Theme.of(context).textTheme.headlineSmall),
                      Text(goalStatusLabel(goalDisplayStatus(data, DateTime.now())),
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 650),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => SizedBox(
                    width: 82,
                    height: 82,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: value,
                          strokeWidth: 8,
                          backgroundColor:
                              scheme.outlineVariant.withValues(alpha: 0.4),
                        ),
                        Center(
                          child: Text('${(value * 100).round()}%'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              money(_saved),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 4),
            Text('de ${money(_target)} · faltan ${money(remaining)}'),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _entryTile(GoalEntry entry) {
    final contribution = entry.operation == 'contribution';
    final colors = Theme.of(context).colorScheme;
    final label = entry.supersededAt != null
        ? 'Reemplazado'
        : entry.reversedAt != null
            ? 'Revertido'
            : entry.conflicted
                ? 'Requiere revisión de sincronización'
                : entry.pending
                    ? 'Pendiente de sincronización'
                    : entry.kind == 'extraordinary'
                        ? 'Aporte extraordinario'
                        : entry.kind == 'recurring'
                            ? 'Aporte recurrente'
                            : contribution
                                ? 'Aporte manual'
                                : 'Retiro';
    final amountColor = contribution ? Colors.green : colors.error;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: amountColor.withValues(alpha: 0.14),
          child: Icon(
            contribution ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: amountColor,
          ),
        ),
        title: Text(
          '${contribution ? '+' : '-'}${money(entry.amount)}',
          style: TextStyle(color: amountColor, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '$label · ${entry.date.day}/${entry.date.month}/${entry.date.year}'
          '${entry.note.isEmpty ? '' : '\n${entry.note}'}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: entry.note.isNotEmpty,
        trailing: entry.pending
            ? entry.conflicted
                ? IconButton(
                    tooltip: 'Resolver conflicto',
                    onPressed: () => _resolveEntryConflict(entry),
                    icon: Icon(Icons.sync_problem, color: colors.error),
                  )
                : Icon(Icons.sync, color: colors.outline)
            : entry.affectsBalance && entry.reversalOf == null
                ? PopupMenuButton<String>(
                    tooltip: 'Acciones del registro',
                    onSelected: (action) {
                      if (action == 'edit') {
                        _editEntry(entry);
                      } else {
                        _reverseEntry(entry);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('Editar con auditoría'),
                      ),
                      PopupMenuItem(
                        value: 'reverse',
                        child: Text('Revertir'),
                      ),
                    ],
                  )
                : null,
      ),
    );
  }

  String _formatDate(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
