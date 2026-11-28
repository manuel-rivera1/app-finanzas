import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models/goal_entry.dart';
import '../utils/goal_calendar.dart';
import '../utils/money.dart';

class GoalCalendarPanel extends StatefulWidget {
  const GoalCalendarPanel({super.key, required this.entries});
  final List<GoalEntry> entries;

  @override
  State<GoalCalendarPanel> createState() => _GoalCalendarPanelState();
}

class _GoalCalendarPanelState extends State<GoalCalendarPanel> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int? _selected;

  void _move(int step) => setState(() {
    _month = DateTime(_month.year, _month.month + step);
    _selected = null;
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final totals = goalCalendarTotals(widget.entries, _month);
    final first = _month.weekday - 1;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = ((first + days + 6) ~/ 7) * 7;
    final net = totals.values.fold<int>(0, (sum, amount) => sum + amount);
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Calendario de ahorro', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text('Neto del mes: ${money(net)}', style: theme.textTheme.bodyMedium),
        Row(children: [
          IconButton(tooltip: 'Mes anterior', onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(DateFormat('MM/yyyy').format(_month), textAlign: TextAlign.center, style: theme.textTheme.titleMedium)),
          IconButton(tooltip: 'Mes siguiente', onPressed: () => _move(1), icon: const Icon(Icons.chevron_right)),
        ]),
        Row(children: [for (final day in ['L','M','X','J','V','S','D']) Expanded(child: Center(child: Text(day, style: theme.textTheme.labelSmall)))]),
        for (var row = 0; row < cells ~/ 7; row++)
          Row(children: [for (var col = 0; col < 7; col++)
            Expanded(child: _day(context, row * 7 + col - first + 1, days, totals))]),
        const SizedBox(height: 12),
        Text(_selected == null ? 'Selecciona un día para consultar su saldo neto.' : 'Día $_selected: ${money(totals[_selected] ?? 0)}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 4),
        Text('Incluye movimientos activos y pendientes locales; excluye anulados y en conflicto.', style: theme.textTheme.bodySmall),
      ],
    )));
  }

  Widget _day(BuildContext context, int day, int days, Map<int, int> totals) {
    if (day < 1 || day > days) return const SizedBox(height: 44);
    final scheme = Theme.of(context).colorScheme;
    final selected = day == _selected;
    final hasEntry = totals.containsKey(day);
    return Semantics(button: true, selected: selected,
      label: 'Día $day, ${hasEntry ? money(totals[day]!) : 'sin movimientos'}',
      child: InkWell(onTap: () => setState(() => _selected = day), borderRadius: BorderRadius.circular(12),
        child: Container(height: 44, margin: const EdgeInsets.all(2), decoration: BoxDecoration(
          color: selected ? scheme.primary : hasEntry ? scheme.surfaceContainerHighest : null,
          borderRadius: BorderRadius.circular(12)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('$day', style: TextStyle(color: selected ? scheme.onPrimary : scheme.onSurface)),
            if (hasEntry) Icon(totals[day]! < 0 ? Icons.arrow_downward : Icons.arrow_upward, size: 12, color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}
