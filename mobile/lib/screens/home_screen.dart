import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../data/database.dart';
import '../models/movement.dart';
import '../models/bank_review.dart';
import '../models/transfer.dart';
import '../providers/auth_provider.dart';
import '../providers/bank_inbox_controller.dart';
import '../providers/finance_provider.dart';
import '../services/report_service.dart';
import '../utils/budget_period.dart';
import '../theme/app_theme.dart';
import '../utils/dashboard_period.dart';
import '../utils/local_categorizer.dart';
import '../utils/money.dart';
import '../utils/transfer_balance.dart';
import '../utils/movement_csv.dart';
import 'app_privacy_screen.dart';
import 'bank_inbox_screen.dart';
import 'csv_import_screen.dart';
import 'finance_modules_screen.dart';
import 'goal_detail_screen.dart';
import 'goal_overview_card.dart';
import 'movement_screen.dart';
import 'transfer_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _dashboardLabels = {
    'comparison': 'Comparación con el período anterior',
    'pending': 'Movimientos pendientes',
    'timeline': 'Evolución del flujo',
    'accounts': 'Cuentas y saldos',
    'planning': 'Presupuestos y pagos',
    'goals': 'Metas destacadas',
    'quick': 'Accesos rápidos',
    'categories': 'Gastos por categoría',
    'recent': 'Movimientos recientes',
  };
  DateTime anchor = DateTime.now();
  String periodType = 'month';
  DateTimeRange? customRange;
  bool hideBalances = false;
  bool _openedGoals = false;
  bool _haptics = true;
  String _movementQuery = '';
  bool? _movementIncome;
  List<String> _dashboardOrder = _dashboardLabels.keys.toList();
  Set<String> _dashboardHidden = {};
  int selectedTab = 0;
  Future<Map<String, List<Map<String, Object?>>>>? _dashboardData;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dashboardData ??= _loadDashboardData(context.read<FinanceProvider>());
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restoreHaptics());
    unawaited(_restoreDashboardLayout());
  }

  Future<void> _restoreDashboardLayout() async {
    final service = context.read<AuthProvider>().service;
    try {
      final userId = await service.userId;
      if (userId == null) return;
      final stored = await service.readDashboardLayout(userId);
      if (!mounted || stored == null) return;
      final layout = jsonDecode(stored) as Map;
      final order = (layout['order'] as List)
          .whereType<String>()
          .where(_dashboardLabels.containsKey)
          .toSet();
      final hidden = (layout['hidden'] as List).whereType<String>().toSet();
      setState(() {
        _dashboardOrder = {...order, ..._dashboardLabels.keys}.toList();
        _dashboardHidden = hidden;
      });
    } catch (_) {
      // Keep the default layout if a saved preference cannot be decoded.
    }
  }

  Future<void> _customizeDashboard(AuthProvider auth) async {
    final userId = await auth.service.userId;
    if (!mounted || userId == null) return;
    final order = [..._dashboardOrder];
    final hidden = {..._dashboardHidden};
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Personalizar Inicio'),
          content: SizedBox(
            width: 440,
            height: 390,
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              onReorderItem: (oldIndex, newIndex) => update(() {
                final key = order.removeAt(oldIndex);
                order.insert(newIndex, key);
              }),
              children: [
                for (final (index, key) in order.indexed)
                  ListTile(
                    key: ValueKey(key),
                    title: Text(_dashboardLabels[key]!),
                    leading: Semantics(
                      label: _dashboardLabels[key],
                      child: Switch(
                        value: !hidden.contains(key),
                        onChanged: (enabled) => update(() {
                          if (enabled) {
                            hidden.remove(key);
                          } else {
                            hidden.add(key);
                          }
                        }),
                      ),
                    ),
                    trailing: ReorderableDragStartListener(
                      index: index,
                      child: const Icon(Icons.drag_handle),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (!mounted || saved != true) return;
    try {
      await auth.service.saveDashboardLayout(
        userId,
        jsonEncode({'order': order, 'hidden': hidden.toList()}),
      );
      if (mounted) {
        setState(() {
          _dashboardOrder = order;
          _dashboardHidden = hidden;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No se pudo guardar la personalización de Inicio.'),
        ));
      }
    }
  }

  Future<void> _restoreHaptics() async {
    try {
      final value = await context.read<AuthProvider>().service.readHaptics();
      if (mounted) setState(() => _haptics = value);
    } catch (_) {
      if (mounted) setState(() => _haptics = false);
    }
  }

  Future<Map<String, List<Map<String, Object?>>>> _loadDashboardData(
    FinanceProvider provider,
  ) async {
    const types = ['account', 'card', 'goal', 'debt', 'budget', 'recurring'];
    final results = await Future.wait<List<Map<String, Object?>>>(
      types.map(provider.db.records),
    );
    return Map<String, List<Map<String, Object?>>>.fromIterables(
      types,
      results,
    );
  }

  DateTimeRange _activeRange() => DashboardPeriod.current(
        periodType,
        anchor,
        customRange: customRange,
      );

  DateTimeRange _previousRange(DateTimeRange current) =>
      DashboardPeriod.previous(periodType, current);

  List<Movement> _itemsInRange(
    List<Movement> movements,
    DateTimeRange range,
  ) =>
      movements
          .where(
            (movement) =>
                !movement.date.isBefore(range.start) &&
                !movement.date.isAfter(range.end),
          )
          .toList()
        ..sort((left, right) => right.date.compareTo(left.date));

  void shift(int delta) => setState(() {
        if (periodType == 'custom' && customRange != null) {
          final days = customRange!.duration.inDays + 1;
          final offset = Duration(days: delta * days);
          customRange = DateTimeRange(
            start: customRange!.start.add(offset),
            end: customRange!.end.add(offset),
          );
          anchor = customRange!.start;
          return;
        }
        anchor = DashboardPeriod.shiftAnchor(periodType, anchor, delta);
      });

  String _dateLabel(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _rangeLabel(DateTimeRange range) =>
      range.start.year == range.end.year &&
              range.start.month == range.end.month &&
              range.start.day == range.end.day
          ? _dateLabel(range.start)
          : '${_dateLabel(range.start)} – ${_dateLabel(range.end)}';

  String _moneyLabel(int amount) => hideBalances ? '••••••' : money(amount);

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FinanceProvider>();
    final authProvider = context.watch<AuthProvider>();
    final range = _activeRange();
    final items = _itemsInRange(provider.movements, range);
    final income = provider.total(items, true);
    final expense =
        provider.total(items, false) + _transferFees(provider, range);
    final previousItems = _itemsInRange(
      provider.movements,
      _previousRange(range),
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Icon(
              Icons.trending_up_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            const Text('FinanControl'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: hideBalances ? 'Mostrar saldos' : 'Ocultar saldos',
            onPressed: () => setState(() => hideBalances = !hideBalances),
            icon: Icon(
              hideBalances
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedTab,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        onDestinationSelected: (index) {
          if (index == 2) {
            unawaited(_quickCreate(provider));
            return;
          }
          setState(() {
            selectedTab = index;
            if (index == 3) _openedGoals = true;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Movimientos',
          ),
          NavigationDestination(
            icon: CircleAvatar(radius: 24, backgroundColor: Color(0xFFFFD60A), child: Icon(Icons.add_rounded, size: 30, color: Color(0xFF101010))),
            label: 'Crear',
            tooltip: 'Crear movimiento, transferencia o aporte',
          ),
          NavigationDestination(
            icon: Icon(Icons.flag_outlined),
            selectedIcon: Icon(Icons.flag),
            label: 'Metas',
          ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz),
            label: 'Más',
          ),
        ],
      ),
      body: provider.loading
          ? const Center(child: CircularProgressIndicator())
          : provider.error != null
              ? Center(
                  child: TextButton(
                    onPressed: provider.load,
                    child: Text('${provider.error}\nReintentar'),
                  ),
                )
              : IndexedStack(
                  index: selectedTab,
                  children: [
                    _dashboard(
                      provider,
                      items,
                      income,
                      expense,
                      previousItems,
                      authProvider.displayName,
                    ),
                    _history(provider, items),
                    const SizedBox.shrink(),
                    if (_openedGoals)
                      const FinanceModulesScreen(onlyGoals: true)
                    else
                      const SizedBox.shrink(),
                    _more(provider, authProvider, items),
                  ],
                ),
    );
  }

  Widget _more(
          FinanceProvider provider, AuthProvider auth, List<Movement> items) =>
      ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _moreAction(Icons.account_balance_wallet_outlined, 'Finanzas',
              () => _openScreen(const FinanceModulesScreen())),
          _moreAction(Icons.inbox_outlined, 'Bandeja bancaria',
              () => _openScreen(const BankInboxScreen())),
          _moreAction(Icons.dashboard_customize_outlined, 'Personalizar Inicio',
              () => _customizeDashboard(auth)),
          if (AppPrivacyScreen.supported)
            _moreAction(Icons.lock_outline, 'Privacidad',
                () => _openScreen(const AppPrivacyScreen())),
          SwitchListTile(
            secondary: const Icon(Icons.vibration),
            title: const Text('Vibración al abrir el menú de creación'),
            value: _haptics,
            onChanged: (enabled) async {
              await auth.service.saveHaptics(enabled);
              if (mounted) setState(() => _haptics = enabled);
            },
          ),
          _moreAction(Icons.sync, 'Actualizar y sincronizar', () {
            setState(() => _dashboardData = _loadDashboardData(provider));
            unawaited(provider.synchronize());
          }),
          const Divider(),
          _moreAction(Icons.file_open_outlined, 'Importar movimientos CSV',
              () => _importCsv(provider, auth)),
          _moreAction(Icons.picture_as_pdf_outlined, 'Exportar a PDF',
              () => _export('pdf', items)),
          _moreAction(Icons.table_view_outlined, 'Exportar a Excel',
              () => _export('excel', items)),
          _moreAction(Icons.data_array_outlined, 'Exportar a CSV',
              () => _export('csv', items)),
          const Divider(),
          _moreAction(Icons.logout, 'Cerrar sesión', auth.logout),
        ],
      );

  ListTile _moreAction(IconData icon, String label, VoidCallback onTap) =>
      ListTile(leading: Icon(icon), title: Text(label), onTap: onTap);

  Future<void> _openScreen(Widget screen) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() => _dashboardData = _loadDashboardData(context.read<FinanceProvider>()));
  }

  Future<void> _importCsv(FinanceProvider provider, AuthProvider auth) async {
    final accountId = await auth.service.userId;
    if (!mounted || accountId == null) return;
    final result = await Navigator.of(context).push<CsvMovementImportResult>(
      MaterialPageRoute(
        builder: (_) => CsvImportScreen(
          onImport: (preview) => provider.db
              .importCsvMovements(preview, expectedAccountId: accountId),
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result.imported > 0) {
      try {
        await provider.refreshMovementsAfterLocalWrite();
      } catch (_) {
        if (mounted) unawaited(provider.load());
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '${result.imported} importados · ${result.skipped} ya registrados'),
      ));
    }
  }

  Future<void> _quickCreate(FinanceProvider provider) async {
    if (_haptics) unawaited(HapticFeedback.selectionClick());
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _moreAction(Icons.north_east, 'Gasto',
                () => Navigator.pop(sheetContext, 'expense')),
            _moreAction(Icons.south_west, 'Ingreso',
                () => Navigator.pop(sheetContext, 'income')),
            _moreAction(Icons.swap_horiz, 'Transferencia propia',
                () => Navigator.pop(sheetContext, 'transfer')),
            _moreAction(Icons.savings_outlined, 'Aporte a meta',
                () => Navigator.pop(sheetContext, 'goal')),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'expense':
      case 'income':
        await _openMovement(income: action == 'income');
      case 'transfer':
        await _openScreen(const TransferScreen());
      case 'goal':
        await _quickContribution(provider);
    }
  }

  Future<void> _quickContribution(FinanceProvider provider) async {
    final availableGoals = provider.db.records('goal').then((records) => records.where((record) {
      final status = goalDisplayStatus(record['data'] as Map, DateTime.now());
      return status == 'active' || status == 'overdue';
    }).toList());
    final goal = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: FutureBuilder<List<Map<String, Object?>>>(
          future: availableGoals,
          builder: (_, snapshot) {
            final goals = snapshot.data;
            if (goals == null) {
              return ListTile(
                title: snapshot.hasError
                    ? const Text('No se pudieron consultar tus metas.')
                    : const Center(child: CircularProgressIndicator()),
              );
            }
            return ListView(
              shrinkWrap: true,
              children: [
                if (goals.isEmpty)
                  const ListTile(
                      title: Text('Crea una meta para registrar un aporte.')),
                for (final item in goals)
                  ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: Text((item['data'] as Map)['name'] as String),
                    onTap: () => Navigator.pop(sheetContext, item),
                  ),
              ],
            );
          },
        ),
      ),
    );
    if (!mounted || goal == null) return;
    await _openScreen(GoalDetailScreen(
      goal: goal,
      startContribution: true,
      onGoalChanged: (_) =>
          setState(() => _dashboardData = _loadDashboardData(provider)),
    ));
  }

  Future<void> _export(String format, List<Movement> items) async {
    try {
      if (format == 'pdf') {
        await ReportService.sharePdf(items);
      } else if (format == 'excel') {
        await ReportService.shareExcel(items);
      } else if (format == 'csv') {
        await ReportService.shareCsv(items);
      } else {
        throw ArgumentError.value(format, 'format', 'Formato no compatible');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo exportar el informe: $error')),
        );
      }
    }
  }

  Widget _periodControls() {
    final range = _activeRange();
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Período anterior',
                  onPressed: () => shift(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        'Período seleccionado',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      Text(
                        _rangeLabel(range),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Período siguiente',
                  onPressed: () => shift(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    value: periodType,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    onChanged: (value) {
                      if (value != null) unawaited(_selectPeriod(value));
                    },
                    items: const [
                      DropdownMenuItem(value: 'day', child: Text('Día')),
                      DropdownMenuItem(value: 'week', child: Text('Semana')),
                      DropdownMenuItem(
                        value: 'fortnight',
                        child: Text('Quincena'),
                      ),
                      DropdownMenuItem(value: 'month', child: Text('Mes')),
                      DropdownMenuItem(value: 'year', child: Text('Año')),
                      DropdownMenuItem(
                        value: 'custom',
                        child: Text('Rango personalizado'),
                      ),
                    ],
                  ),
                ),
                if (periodType == 'custom')
                  IconButton(
                    tooltip: 'Elegir fechas',
                    onPressed: _selectCustomRange,
                    icon: const Icon(Icons.date_range_outlined),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectPeriod(String value) async {
    final previous = periodType;
    setState(() => periodType = value);
    if (value == 'custom') {
      await _selectCustomRange();
      if (mounted && customRange == null) {
        setState(() => periodType = previous);
      }
    }
  }

  Future<void> _selectCustomRange() async {
    final initial = customRange ?? _activeRange();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: initial,
    );
    if (selected == null || !mounted) return;
    setState(() {
      periodType = 'custom';
      customRange = selected;
      anchor = selected.start;
    });
  }

  Widget _dashboard(
    FinanceProvider provider,
    List<Movement> items,
    int income,
    int expense,
    List<Movement> previousItems,
    String? displayName,
  ) {
    final previousIncome = provider.total(previousItems, true);
    final previousExpense = provider.total(previousItems, false) +
        _transferFees(provider, _previousRange(_activeRange()));
    final pending = context.select<BankInboxController, int>(
      (inbox) => inbox.reviews
          .where((item) => item.status == BankReviewStatus.pending)
          .length,
    );
    final categories = <String, int>{};
    for (final movement in items.where((movement) => !movement.income)) {
      categories.update(
        movement.category,
        (value) => value + movement.amount,
        ifAbsent: () => movement.amount,
      );
    }
    final fees = _transferFees(provider, _activeRange());
    if (fees > 0) {
      categories.update(
        'Comisiones',
        (value) => value + fees,
        ifAbsent: () => fees,
      );
    }

    return ListView(
      key: const ValueKey('dashboard'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        if (displayName != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Hola, ${displayName.trim()}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        if (provider.syncing) _syncProgress(),
        if (provider.syncError != null) _syncWarning(provider),
        _periodControls(),
        _periodSummary(income, expense),
        for (final section in _dashboardOrder)
          if (!_dashboardHidden.contains(section))
            KeyedSubtree(
                key: ValueKey(section),
                child: switch (section) {
                  'comparison' => _periodComparison(
                      income, expense, previousIncome, previousExpense),
                  'pending' when pending > 0 => Card(
                      child: ListTile(
                        leading: const Icon(Icons.inbox_outlined),
                        title: Text(pending == 1
                            ? '1 movimiento por revisar'
                            : '$pending movimientos por revisar'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openScreen(const BankInboxScreen()),
                      ),
                    ),
                  'timeline'
                      when !hideBalances && (income > 0 || expense > 0) =>
                    _cashTimeline(provider, items),
                  'accounts' => _accountsOverview(provider),
                  'planning' => _financialHighlights(provider),
                  'goals' => _goalsPreview(),
                  'quick' => _dashboardSection('Accesos rápidos', [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _openMovement(income: true),
                            icon: const Icon(Icons.add_circle_outline),
                            label: const Text('Registrar ingreso'),
                          ),
                          FilledButton.icon(
                            onPressed: () => _openMovement(),
                            icon: const Icon(Icons.remove_circle_outline),
                            label: const Text('Registrar gasto'),
                          ),
                        ],
                      ),
                    ]),
                  'categories' => _dashboardSection('Gastos por categoría', [
                      if (categories.isEmpty)
                        const Text('Aún no hay gastos en este período.'),
                      for (final category in categories.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '${category.key}: ${_moneyLabel(category.value)}'),
                              LinearProgressIndicator(
                                value:
                                    expense == 0 ? 0 : category.value / expense,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ],
                          ),
                        ),
                    ]),
                  'recent' => _dashboardSection('Movimientos recientes', [
                      if (items.isEmpty)
                        const Text('No hay movimientos en este período.'),
                      for (final movement in items.take(5))
                        _movementTile(provider, movement),
                      if (items.length > 5)
                        TextButton(
                          onPressed: () => setState(() => selectedTab = 1),
                          child: const Text('Ver todos los movimientos'),
                        ),
                    ]),
                  _ => const SizedBox.shrink(),
                }),
      ],
    );
  }

  Widget _dashboardSection(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );

  Widget _cashTimeline(FinanceProvider provider, List<Movement> items) {
    final range = _activeRange();
    final totalDays =
        DateTime.utc(range.end.year, range.end.month, range.end.day)
                .difference(DateTime.utc(
                    range.start.year, range.start.month, range.start.day))
                .inDays +
            1;
    final bucketDays = (totalDays / 6).ceil();
    final start = range.start;
    final buckets = <({String label, int income, int expense})>[];
    var peak = 1;
    for (var offset = 0; offset < totalDays; offset += bucketDays) {
      final from = DateTime(start.year, start.month, start.day + offset);
      final to = DateTime(start.year, start.month,
          start.day + (offset + bucketDays - 1).clamp(0, totalDays - 1));
      final within = items.where(
        (item) => !item.date.isBefore(from) && !item.date.isAfter(to),
      );
      final incoming = within
          .where((item) => item.income)
          .fold(0, (sum, item) => sum + item.amount);
      final outgoing = within
              .where((item) => !item.income)
              .fold(0, (sum, item) => sum + item.amount) +
          _transferFees(provider, DateTimeRange(start: from, end: to));
      for (final value in [incoming, outgoing]) {
        if (value > peak) peak = value;
      }
      final label = '${from.day}/${from.month}'
          '${from == to ? '' : ' – ${to.day}/${to.month}'}';
      buckets.add((label: label, income: incoming, expense: outgoing));
    }
    final theme = Theme.of(context);
    final colors = theme.extension<AppSemanticColors>()!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Evolución del flujo', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final bucket in buckets)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bucket.label, style: theme.textTheme.labelLarge),
                    Text(
                        'Ingresos ${money(bucket.income)} · Gastos ${money(bucket.expense)}',
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 4),
                    ExcludeSemantics(
                      child: Column(
                        children: [
                          LinearProgressIndicator(
                              value: bucket.income / peak,
                              color: colors.income),
                          const SizedBox(height: 3),
                          LinearProgressIndicator(
                              value: bucket.expense / peak,
                              color: colors.expense),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _periodSummary(int income, int expense) {
    final net = income - expense;
    final total = income + expense;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF2A281D), Color(0xFF101010)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('TU DINERO EN MOVIMIENTO', style: TextStyle(
            color: Color(0xFFFFD60A), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.6))),
          Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(
            color: const Color(0xFFFFD60A), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF101010), size: 23)),
        ]),
        const SizedBox(height: 15),
        const Text('Flujo neto del período', style: TextStyle(color: Color(0xFFD3D3D3))),
        const SizedBox(height: 5),
        Semantics(label: 'Flujo neto ${hideBalances ? 'oculto' : 'del período'}', child: Text(
          _moneyLabel(net), style: theme.textTheme.headlineMedium?.copyWith(
            color: const Color(0xFFFFD60A), fontWeight: FontWeight.w800),
        )),
        const SizedBox(height: 24),
        const Divider(color: Color(0xFF4A483F), height: 1),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: _periodMetric('Ingresos', income, const Color(0xFF86E6B9), Icons.south_west)),
          const SizedBox(width: 12),
          Expanded(child: _periodMetric('Gastos', expense, const Color(0xFFFFB4B4), Icons.north_east)),
        ]),
        if (!hideBalances) ...[
          const SizedBox(height: 16),
          ClipRRect(borderRadius: BorderRadius.circular(12), child: LinearProgressIndicator(
            minHeight: 7, value: total <= 0 ? 0.0 : (income / total).clamp(0.0, 1.0).toDouble(),
            backgroundColor: const Color(0xFFFFB4B4), color: const Color(0xFF86E6B9),
          )),
        ],
      ]),
    );
  }

  Widget _periodMetric(
    String label,
    int amount,
    Color color,
    IconData icon,
  ) =>
      Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFFD3D3D3))),
                Text(
                  _moneyLabel(amount),
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      );

  Widget _periodComparison(
    int income,
    int expense,
    int previousIncome,
    int previousExpense,
  ) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Comparación con el período anterior',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _comparisonMetric(
                      'Ingresos',
                      income,
                      previousIncome,
                      const Color(0xFF25845B),
                    ),
                  ),
                  Expanded(
                    child: _comparisonMetric(
                      'Gastos',
                      expense,
                      previousExpense,
                      Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _comparisonMetric(
    String title,
    int current,
    int previous,
    Color color,
  ) {
    final comparison = previous == 0
        ? (current == 0 ? 'Sin variación' : 'Sin base anterior')
        : '${((current - previous) / previous * 100).round() > 0 ? '+' : ''}'
            '${((current - previous) / previous * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(color: color)),
        Text(_moneyLabel(current),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('$comparison vs. ${_moneyLabel(previous)}',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _accountsOverview(FinanceProvider provider) =>
      FutureBuilder<Map<String, List<Map<String, Object?>>>>(
        future: _dashboardData,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Card(
              child: ListTile(
                leading: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('Cargando cuentas…'),
              ),
            );
          }
          if (snapshot.hasError) {
            return const Card(
              child: ListTile(
                leading: Icon(Icons.account_balance_outlined),
                title: Text('No se pudieron cargar las cuentas'),
                subtitle: Text('Usa Actualizar para intentarlo de nuevo.'),
              ),
            );
          }
          final records = snapshot.data ?? {};
          final accounts = (records['account'] ?? []).where((record) {
            final data = Map<String, Object?>.from(record['data'] as Map);
            return data['archived'] != true;
          }).toList();
          final cards = (records['card'] ?? []).where((record) {
            final data = Map<String, Object?>.from(record['data'] as Map);
            return data['archived'] != true;
          }).toList();
          var total = 0;
          for (final account in accounts) {
            final data = Map<String, Object?>.from(account['data'] as Map);
            total += _calculatedBalance(
              (data['initialBalance'] as num?)?.toInt() ?? 0,
              account['_id'] as String,
              provider.movements
                  .where((movement) => movement.accountId == account['_id']),
              provider.transfers,
            );
          }
          var availableCredit = 0;
          for (final card in cards) {
            final data = Map<String, Object?>.from(card['data'] as Map);
            final limit = (data['creditLimit'] as num?)?.toInt() ?? 0;
            final usage = provider.movements
                .where(
                  (movement) =>
                      movement.cardId == card['_id'] && !movement.income,
                )
                .fold<int>(0, (sum, movement) => sum + movement.amount);
            availableCredit += limit - usage;
          }
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.account_balance_wallet_outlined,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Cuentas y saldos',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            _openScreen(const FinanceModulesScreen()),
                        child: const Text('Ver'),
                      ),
                    ],
                  ),
                  if (accounts.isEmpty)
                    const Text('Agrega una cuenta para calcular tus saldos.')
                  else ...[
                    Text(
                      'Saldo calculado total',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      _moneyLabel(total),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    for (final account in accounts.take(3))
                      _accountBalanceTile(account, provider),
                    if (accounts.length > 3)
                      Text(
                        '+${accounts.length - 3} cuentas más',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                  if (cards.isNotEmpty) ...[
                    const Divider(height: 24),
                    Text(
                      'Cupo disponible estimado: ${_moneyLabel(availableCredit)}',
                    ),
                    Text(
                      'Basado en los consumos registrados en esta app.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );

  int _calculatedBalance(
    int initial,
    String accountId,
    Iterable<Movement> movements,
    Iterable<Transfer> transfers,
  ) {
    var balance = movements.fold<int>(
      initial,
      (sum, movement) =>
          sum + (movement.income ? movement.amount : -movement.amount),
    );
    for (final transfer in transfers.where((item) => item.isActive)) {
      balance += TransferBalance.accountDelta(transfer, accountId);
    }
    return balance;
  }

  int _transferFees(FinanceProvider provider, DateTimeRange range) =>
      provider.transfers
          .where(
            (transfer) =>
                transfer.isActive &&
                transfer.fee > 0 &&
                !transfer.date.isBefore(range.start) &&
                !transfer.date.isAfter(range.end),
          )
          .fold(0, (sum, transfer) => sum + transfer.fee);

  Widget _accountBalanceTile(
    Map<String, Object?> record,
    FinanceProvider provider,
  ) {
    final data = Map<String, Object?>.from(record['data'] as Map);
    final alias = data['alias'] as String?;
    final name = alias?.isNotEmpty == true
        ? alias!
        : data['name'] as String? ?? 'Cuenta';
    final balance = _calculatedBalance(
      (data['initialBalance'] as num?)?.toInt() ?? 0,
      record['_id'] as String,
      provider.movements
          .where((movement) => movement.accountId == record['_id']),
      provider.transfers,
    );
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.account_balance_outlined),
      title: Text(name),
      subtitle: data['verifiedBalance'] is num
          ? Text(
              'Verificado: ${_moneyLabel((data['verifiedBalance'] as num).toInt())}'
              '${data['verifiedOn'] == null ? '' : ' · ${data['verifiedOn']}'}',
            )
          : const Text('Saldo calculado'),
      trailing: Text(
        _moneyLabel(balance),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _financialHighlights(FinanceProvider provider) =>
      FutureBuilder<Map<String, List<Map<String, Object?>>>>(
        future: _dashboardData,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const SizedBox.shrink();
          final records = snapshot.data!;
          final debts = records['debt'] ?? [];
          final debtTotal = debts.fold<int>(0, (sum, record) {
            final data = Map<String, Object?>.from(record['data'] as Map);
            return sum + ((data['remainingAmount'] as num?)?.toInt() ?? 0);
          });
          final budgetDate =
              periodType == 'custom' ? customRange?.start ?? anchor : anchor;
          final budgets = records['budget'] ?? [];
          final budgetRows = <Widget>[];
          for (final budget in budgets) {
            final data = Map<String, Object?>.from(budget['data'] as Map);
            final range = BudgetPeriod.range(data, budgetDate);
            if (range == null || !BudgetPeriod.contains(range, budgetDate)) {
              continue;
            }
            final used = BudgetPeriod.spent(
              range,
              category: data['category'] as String? ?? '',
              movements: provider.movements,
              transfers: provider.transfers,
            );
            final amount = (data['amount'] as num?)?.toInt() ?? 0;
            budgetRows.add(
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(data['name'] as String? ?? 'Presupuesto'),
                subtitle: Text(
                    'Usado: ${_moneyLabel(used)} / ${_moneyLabel(amount)}'),
                trailing: Text(
                  _moneyLabel(amount - used),
                  style: TextStyle(
                    color: amount - used < 0
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            );
            if (budgetRows.length == 3) break;
          }
          final payments = _upcomingPayments(records);
          if (debtTotal == 0 && budgetRows.isEmpty && payments.isEmpty) {
            return const SizedBox.shrink();
          }
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Alertas y próximos pagos',
                      style: Theme.of(context).textTheme.titleMedium),
                  if (debtTotal > 0)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.request_quote_outlined),
                      title: const Text('Deudas pendientes'),
                      trailing: Text(_moneyLabel(debtTotal)),
                    ),
                  ...budgetRows,
                  for (final payment in payments.take(3))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_outlined),
                      title: Text(payment.title),
                      subtitle: Text(
                        '${_dateLabel(payment.date)} · ${payment.subtitle}',
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );

  List<({DateTime date, String title, String subtitle})> _upcomingPayments(
    Map<String, List<Map<String, Object?>>> records,
  ) {
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    final cutoff = todayStart.add(const Duration(days: 31));
    final payments = <({DateTime date, String title, String subtitle})>[];
    for (final record in records['recurring'] ?? []) {
      final data = Map<String, Object?>.from(record['data'] as Map);
      final date = DateTime.tryParse(data['nextDate'] as String? ?? '');
      if (data['enabled'] == true &&
          date != null &&
          !date.isBefore(todayStart) &&
          !date.isAfter(cutoff)) {
        payments.add((
          date: date,
          title: data['name'] as String? ?? 'Pago recurrente',
          subtitle:
              'Programado: ${_moneyLabel((data['amount'] as num?)?.toInt() ?? 0)}',
        ));
      }
    }
    for (final record in records['debt'] ?? []) {
      final data = Map<String, Object?>.from(record['data'] as Map);
      final date = DateTime.tryParse(data['dueDate'] as String? ?? '');
      if (date != null && !date.isBefore(todayStart) && !date.isAfter(cutoff)) {
        payments.add((
          date: date,
          title: 'Pago de deuda: ${data['name'] as String? ?? ''}',
          subtitle:
              'Pendiente: ${_moneyLabel((data['remainingAmount'] as num?)?.toInt() ?? 0)}',
        ));
      }
    }
    for (final record in records['card'] ?? []) {
      final data = Map<String, Object?>.from(record['data'] as Map);
      if (data['archived'] == true) continue;
      final dueDay = (data['dueDay'] as num?)?.toInt();
      if (dueDay == null) continue;
      var date = DateTime(
        today.year,
        today.month,
        dueDay.clamp(1, DateTime(today.year, today.month + 1, 0).day).toInt(),
      );
      if (date.isBefore(todayStart)) {
        final nextMonth = DateTime(today.year, today.month + 1);
        date = DateTime(
          nextMonth.year,
          nextMonth.month,
          dueDay
              .clamp(1, DateTime(nextMonth.year, nextMonth.month + 1, 0).day)
              .toInt(),
        );
      }
      if (!date.isAfter(cutoff)) {
        payments.add((
          date: date,
          title: 'Pago de tarjeta: ${data['name'] as String? ?? ''}',
          subtitle: 'Fecha límite configurada',
        ));
      }
    }
    payments.sort((left, right) => left.date.compareTo(right.date));
    return payments;
  }

  Widget _goalsPreview() =>
      FutureBuilder<Map<String, List<Map<String, Object?>>>>(
        future: _dashboardData,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const SizedBox.shrink();
          final goals = (snapshot.data!['goal'] ?? []).where((record) {
            final data = Map<String, Object?>.from(record['data'] as Map);
            final target = (data['targetAmount'] as num?)?.toInt() ?? 0;
            final saved = (data['savedAmount'] as num?)?.toInt() ?? 0;
            return target > 0 && saved < target && goalDisplayStatus(data, DateTime.now()) != 'archived' && goalDisplayStatus(data, DateTime.now()) != 'paused';
          }).toList();
          if (goals.isEmpty) return const SizedBox.shrink();
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.flag_outlined,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Metas destacadas',
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _openedGoals = true;
                          selectedTab = 3;
                        }),
                        child: const Text('Ver'),
                      ),
                    ],
                  ),
                  for (final goal in goals.take(2))
                    Builder(
                      builder: (context) {
                        final data =
                            Map<String, Object?>.from(goal['data'] as Map);
                        final target = (data['targetAmount'] as num).toInt();
                        final saved = (data['savedAmount'] as num).toInt();
                        return Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      data['name'] as String? ?? 'Meta',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                      '${(saved / target * 100).clamp(0, 100).round()}%'),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: (saved / target).clamp(0, 1).toDouble(),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_moneyLabel(saved)} de ${_moneyLabel(target)} · '
                                'Faltan ${_moneyLabel(target - saved)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          );
        },
      );

  Future<void> _openMovement({bool income = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MovementScreen(initialIncome: income),
      ),
    );
  }

  Widget _history(FinanceProvider provider, List<Movement> items) {
    final query = LocalCategorizer.normalize(_movementQuery);
    final filtered = items.where((item) {
      if (_movementIncome != null && _movementIncome != item.income)
        return false;
      return query.isEmpty ||
          LocalCategorizer.normalize(
            '${item.title} ${item.category} ${item.description} ${item.reason}',
          ).contains(query);
    }).toList();
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.syncing) _syncProgress(),
        if (provider.syncError != null) _syncWarning(provider),
        _periodControls(),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Buscar movimientos',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => _movementQuery = value),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, income) in <(String, bool?)>[
              ('Todos', null),
              ('Ingresos', true),
              ('Gastos', false),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _movementIncome == income,
                onSelected: (_) => setState(() => _movementIncome = income),
              ),
          ],
        ),
        if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No hay movimientos para esta búsqueda y período.'),
          ),
      ],
    );
    return ListView.builder(
      key: const ValueKey('history'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      itemCount: filtered.length + 1,
      itemBuilder: (_, index) =>
          index == 0 ? header : _movementTile(provider, filtered[index - 1]),
    );
  }

  Widget _syncWarning(FinanceProvider provider) => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.cloud_off),
          title: const Text('Cambios pendientes de sincronización'),
          subtitle: Text(provider.syncError!),
          trailing: IconButton(
            tooltip: 'Reintentar sincronización',
            onPressed: provider.synchronize,
            icon: const Icon(Icons.sync),
          ),
        ),
      );

  Widget _syncProgress() => const Card(
        child: ListTile(
          leading: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          title: Text('Sincronizando cambios'),
          subtitle: Text(
            'Render gratuito puede tardar hasta 90 segundos al despertar.',
          ),
        ),
      );

  Widget _movementTile(FinanceProvider provider, Movement movement) => ListTile(
        leading: Icon(
          movement.income ? Icons.south_west : Icons.north_east,
          color: movement.income
              ? const Color(0xFF25845B)
              : Theme.of(context).colorScheme.error,
        ),
        title: Text(movement.title),
        subtitle: Text(
          '${movement.category} · ${movement.date.day}/${movement.date.month}'
          '${movement.description.isEmpty ? '' : ' · ${movement.description}'}',
        ),
        trailing: Text(
          '${movement.income ? '+' : '-'}${_moneyLabel(movement.amount)}',
          style: TextStyle(
            color: movement.income
                ? const Color(0xFF25845B)
                : Theme.of(context).colorScheme.error,
          ),
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MovementScreen(movement: movement),
          ),
        ),
        onLongPress: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('¿Eliminar movimiento?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancelar'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Eliminar'),
                ),
              ],
            ),
          );
          if (confirmed != true || !context.mounted) return;
          try {
            await provider.remove(movement.id!);
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('No se pudo eliminar: $error')),
              );
            }
          }
        },
      );
}
