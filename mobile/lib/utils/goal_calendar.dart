import '../models/goal_entry.dart';

/// Calendar totals reflect active ledger entries, not scheduled transactions.
Map<int, int> goalCalendarTotals(List<GoalEntry> entries, DateTime month) {
  final totals = <int, int>{};
  for (final entry in entries) {
    if (!entry.affectsBalance || entry.reversalOf != null ||
        entry.date.year != month.year || entry.date.month != month.month) {
      continue;
    }
    final amount = entry.operation == 'withdrawal' ? -entry.amount : entry.amount;
    totals.update(entry.date.day, (value) => value + amount,
        ifAbsent: () => amount);
  }
  return totals;
}
