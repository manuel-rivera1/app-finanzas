import 'package:material_ui/material_ui.dart';

class DashboardPeriod {
  const DashboardPeriod._();

  static DateTimeRange current(
    String type,
    DateTime anchor, {
    DateTimeRange? customRange,
  }) {
    if (type == 'custom' && customRange != null) return customRange;
    final start = switch (type) {
      'day' => DateTime(anchor.year, anchor.month, anchor.day),
      'week' => DateTime(anchor.year, anchor.month, anchor.day)
          .subtract(Duration(days: anchor.weekday - 1)),
      'fortnight' =>
        DateTime(anchor.year, anchor.month, anchor.day <= 15 ? 1 : 16),
      'year' => DateTime(anchor.year),
      _ => DateTime(anchor.year, anchor.month),
    };
    final end = switch (type) {
      'day' => start,
      'week' => start.add(const Duration(days: 6)),
      'fortnight' => anchor.day <= 15
          ? DateTime(anchor.year, anchor.month, 15)
          : DateTime(anchor.year, anchor.month + 1, 0),
      'year' => DateTime(anchor.year, 12, 31),
      _ => DateTime(anchor.year, anchor.month + 1, 0),
    };
    return DateTimeRange(start: start, end: end);
  }

  static DateTimeRange previous(String type, DateTimeRange current) {
    if (type == 'month') {
      final start = DateTime(current.start.year, current.start.month - 1);
      return DateTimeRange(
        start: start,
        end: DateTime(start.year, start.month + 1, 0),
      );
    }
    if (type == 'year') {
      final start = DateTime(current.start.year - 1);
      return DateTimeRange(start: start, end: DateTime(start.year, 12, 31));
    }
    if (type == 'fortnight') {
      if (current.start.day > 15) {
        return DateTimeRange(
          start: DateTime(current.start.year, current.start.month),
          end: DateTime(current.start.year, current.start.month, 15),
        );
      }
      final previousMonthEnd =
          DateTime(current.start.year, current.start.month, 0);
      return DateTimeRange(
        start: DateTime(previousMonthEnd.year, previousMonthEnd.month, 16),
        end: previousMonthEnd,
      );
    }
    final days = current.end.difference(current.start).inDays + 1;
    final shift = Duration(days: days);
    return DateTimeRange(
      start: current.start.subtract(shift),
      end: current.end.subtract(shift),
    );
  }

  static DateTime shiftAnchor(String type, DateTime anchor, int delta) {
    if (type == 'day') return anchor.add(Duration(days: delta));
    if (type == 'week') return anchor.add(Duration(days: 7 * delta));
    if (type == 'fortnight') return _shiftFortnight(anchor, delta);
    if (type == 'year') return _shiftYear(anchor, delta);
    return _shiftMonth(anchor, delta);
  }

  static DateTimeRange fortnight(DateTime date) {
    final start = DateTime(date.year, date.month, date.day <= 15 ? 1 : 16);
    final end = date.day <= 15
        ? DateTime(date.year, date.month, 15)
        : DateTime(date.year, date.month + 1, 0);
    return DateTimeRange(start: start, end: end);
  }

  static DateTime _shiftMonth(DateTime date, int months) {
    final firstOfTarget = DateTime(date.year, date.month + months);
    final lastDay =
        DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
    return DateTime(
      firstOfTarget.year,
      firstOfTarget.month,
      date.day.clamp(1, lastDay).toInt(),
    );
  }

  static DateTime _shiftYear(DateTime date, int years) {
    final year = date.year + years;
    final lastDay = DateTime(year, date.month + 1, 0).day;
    return DateTime(year, date.month, date.day.clamp(1, lastDay).toInt());
  }

  static DateTime _shiftFortnight(DateTime date, int periods) {
    var shifted = date;
    final direction = periods.sign;
    for (var index = 0; index < periods.abs(); index++) {
      final range = fortnight(shifted);
      shifted = direction > 0
          ? range.start.day == 1
              ? DateTime(range.start.year, range.start.month, 16)
              : DateTime(range.start.year, range.start.month + 1, 1)
          : range.start.day == 16
              ? DateTime(range.start.year, range.start.month, 1)
              : DateTime(range.start.year, range.start.month - 1, 16);
    }
    return shifted;
  }
}
