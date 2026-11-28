import 'package:material_ui/material_ui.dart';

import '../models/movement.dart';
import '../models/transfer.dart';
import 'dashboard_period.dart';

class BudgetPeriod {
  const BudgetPeriod._();

  static DateTime? parseDate(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return null;
    }
    final parsed = DateTime.tryParse(value);
    return parsed != null && parsed.toIso8601String().startsWith('${value}T')
        ? parsed
        : null;
  }

  static DateTimeRange? range(Map<String, Object?> data, DateTime anchor) {
    final startsOn = parseDate(data['startsOn']);
    if (startsOn == null) return null;
    if (data['period'] == 'custom') {
      final endsOn = parseDate(data['endsOn']);
      return endsOn == null || endsOn.isBefore(startsOn)
          ? null
          : DateTimeRange(start: startsOn, end: endsOn);
    }

    final date = _dateOnly(anchor);
    final cycle = switch (data['period']) {
      'monthly' => DashboardPeriod.current('month', date),
      'fortnightly' => DashboardPeriod.fortnight(date),
      'weekly' => _week(date),
      _ => null,
    };
    if (cycle == null || startsOn.isAfter(cycle.end)) return null;
    return DateTimeRange(
      start: startsOn.isAfter(cycle.start) ? startsOn : cycle.start,
      end: cycle.end,
    );
  }

  static bool contains(DateTimeRange range, DateTime date) {
    final day = _dateOnly(date);
    return !day.isBefore(range.start) && !day.isAfter(range.end);
  }

  static int spent(
    DateTimeRange range, {
    required String category,
    required Iterable<Movement> movements,
    required Iterable<Transfer> transfers,
  }) {
    final expenses = movements
        .where((movement) =>
            !movement.income &&
            contains(range, movement.date) &&
            (category.isEmpty || movement.category == category))
        .fold<int>(0, (total, movement) => total + movement.amount);
    if (category.isNotEmpty && category != 'Comisiones') return expenses;
    return transfers
        .where(
            (transfer) => transfer.isActive && contains(range, transfer.date))
        .fold<int>(expenses, (total, transfer) => total + transfer.fee);
  }

  static DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static DateTimeRange _week(DateTime anchor) {
    final start =
        DateTime(anchor.year, anchor.month, anchor.day - anchor.weekday + 1);
    final end = DateTime(start.year, start.month, start.day + 6);
    return DateTimeRange(start: start, end: end);
  }
}
