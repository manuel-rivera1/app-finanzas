import '../models/goal_entry.dart';

enum GoalPaceStatus {
  noSchedule,
  reviewRequired,
  completed,
  onTrack,
  ahead,
  behind,
  overdue
}

class GoalPace {
  const GoalPace({
    required this.status,
    required this.actual,
    this.expected,
  });

  final GoalPaceStatus status;
  final int actual;
  final int? expected;

  factory GoalPace.calculate({
    required int target,
    required int saved,
    required DateTime now,
    required DateTime? start,
    required DateTime? deadline,
    required List<GoalEntry> entries,
  }) {
    if (entries.any((entry) => entry.conflicted)) {
      return GoalPace(status: GoalPaceStatus.reviewRequired, actual: saved);
    }
    final today = _civilDay(now);
    var opening = saved;
    var actual = saved;
    for (final entry in entries) {
      if (!entry.affectsBalance || entry.reversalOf != null) continue;
      final delta =
          entry.operation == 'withdrawal' ? -entry.amount : entry.amount;
      opening -= delta;
      if (_civilDay(entry.date).isAfter(today)) actual -= delta;
    }
    if (target <= 0 || start == null || deadline == null || opening < 0) {
      return GoalPace(
        status: actual >= target && target > 0
            ? GoalPaceStatus.completed
            : GoalPaceStatus.noSchedule,
        actual: actual,
      );
    }
    final first = _civilDay(start);
    final last = _civilDay(deadline);
    final duration = last.difference(first).inDays;
    if (duration <= 0) {
      return GoalPace(
        status: actual >= target
            ? GoalPaceStatus.completed
            : GoalPaceStatus.noSchedule,
        actual: actual,
      );
    }
    opening = opening.clamp(0, target);
    final elapsed = today.difference(first).inDays.clamp(0, duration);
    final expected =
        opening + ((target - opening) * (elapsed / duration)).round();
    final status = switch (actual) {
      _ when actual >= target => GoalPaceStatus.completed,
      _ when today.isAfter(last) => GoalPaceStatus.overdue,
      _ when actual > expected => GoalPaceStatus.ahead,
      _ when actual < expected => GoalPaceStatus.behind,
      _ => GoalPaceStatus.onTrack,
    };
    return GoalPace(status: status, actual: actual, expected: expected);
  }

  static DateTime _civilDay(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);
}
