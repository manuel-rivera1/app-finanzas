import 'package:financontrol/models/goal_entry.dart';
import 'package:financontrol/utils/goal_pace.dart';
import 'package:flutter_test/flutter_test.dart';

final _start = DateTime(2026, 1, 1);
final _deadline = DateTime(2026, 1, 31);

GoalEntry _entry(
  String id,
  int amount, {
  DateTime? date,
  DateTime? supersededAt,
  DateTime? reversedAt,
  String? reversalOf,
  bool conflicted = false,
  bool withdrawal = false,
}) =>
    GoalEntry(
      id: id,
      clientId: id,
      goalId: 'goal',
      operation: withdrawal ? 'withdrawal' : 'contribution',
      kind: 'manual',
      amount: amount,
      date: date ?? DateTime(2026, 1, 12),
      supersededAt: supersededAt,
      reversedAt: reversedAt,
      reversalOf: reversalOf,
      conflicted: conflicted,
    );

GoalPace _pace(int saved, List<GoalEntry> entries, {DateTime? today}) =>
    GoalPace.calculate(
      target: 100000,
      saved: saved,
      now: today ?? DateTime(2026, 1, 16),
      start: _start,
      deadline: _deadline,
      entries: entries,
    );

void main() {
  test('compara el ahorro real con el objetivo a partir del saldo inicial', () {
    final pace = _pace(70000, [_entry('active', 50000)]);
    expect(pace.expected, 60000);
    expect(pace.actual, 70000);
    expect(pace.status, GoalPaceStatus.ahead);

    final overdue =
        _pace(70000, [_entry('active', 50000)], today: DateTime(2026, 2, 1));
    expect(overdue.expected, 100000);
    expect(overdue.status, GoalPaceStatus.overdue);
  });

  test('respeta aportes efectivos, reversión, reemplazo y fechas futuras', () {
    final pace = _pace(75000, [
      _entry('original', 19000, supersededAt: _start),
      _entry('replacement', 5000),
      _entry('withdrawal', 5000, reversedAt: _start, withdrawal: true),
      _entry('reverse', 5000, reversalOf: 'withdrawal'),
      _entry('future', 50000, date: DateTime(2026, 1, 27)),
    ]);
    expect(pace.actual, 25000);
    expect(pace.expected, 60000);
    expect(pace.status, GoalPaceStatus.behind);
  });

  test('aplaza el cálculo si hay conflicto y conserva metas sin fecha', () {
    final review = _pace(25000, [_entry('conflict', 5000, conflicted: true)]);
    expect(review.status, GoalPaceStatus.reviewRequired);
    expect(review.expected, isNull);

    final completed = GoalPace.calculate(
      target: 100000,
      saved: 100000,
      now: _start,
      start: _start,
      deadline: null,
      entries: [],
    );
    expect(completed.status, GoalPaceStatus.completed);
    expect(completed.expected, isNull);
  });
}
