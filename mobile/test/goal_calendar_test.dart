import 'package:financontrol/models/goal_entry.dart';
import 'package:financontrol/utils/goal_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

GoalEntry entry(String id, int amount, String operation, DateTime date,
    {bool conflicted = false, DateTime? reversedAt, String? reversalOf}) => GoalEntry(
  id: id, goalId: 'g', clientId: id, operation: operation, kind: 'manual',
  amount: amount, date: date, conflicted: conflicted,
  reversedAt: reversedAt, reversalOf: reversalOf,
);

void main() {
  test('calendar totals active entries by civil day and month', () {
    final date = DateTime(2026, 11, 3);
    expect(goalCalendarTotals([
      entry('a', 100, 'contribution', date),
      entry('b', 30, 'withdrawal', date),
      entry('c', 500, 'contribution', date, conflicted: true),
      entry('d', 50, 'contribution', date, reversedAt: date),
      entry('e', 50, 'withdrawal', date, reversalOf: 'd'),
      entry('f', 500, 'contribution', DateTime(2026, 10, 3)),
    ], date), {3: 70});
  });
}
