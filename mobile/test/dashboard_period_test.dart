import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:financontrol/utils/dashboard_period.dart';

void main() {
  test('weekly range starts on Monday and ends on Sunday', () {
    final range = DashboardPeriod.current('week', DateTime(2026, 1, 1));

    expect(range.start, DateTime(2025, 12, 29));
    expect(range.end, DateTime(2026, 1, 4));
  });

  test('monthly range and previous month cross the year boundary', () {
    final current = DashboardPeriod.current('month', DateTime(2026, 1, 31));
    final previous = DashboardPeriod.previous('month', current);

    expect(current.start, DateTime(2026, 1, 1));
    expect(current.end, DateTime(2026, 1, 31));
    expect(previous.start, DateTime(2025, 12, 1));
    expect(previous.end, DateTime(2025, 12, 31));
  });

  test('fortnight navigation crosses month boundaries without overlap', () {
    final anchor = DashboardPeriod.shiftAnchor(
      'fortnight',
      DateTime(2026, 1, 31),
      1,
    );
    final current = DashboardPeriod.current('fortnight', anchor);
    final previous = DashboardPeriod.previous('fortnight', current);

    expect(anchor, DateTime(2026, 2, 1));
    expect(current.start, DateTime(2026, 2, 1));
    expect(current.end, DateTime(2026, 2, 15));
    expect(previous.start, DateTime(2026, 1, 16));
    expect(previous.end, DateTime(2026, 1, 31));
  });

  test('month navigation clamps dates in shorter months', () {
    expect(
      DashboardPeriod.shiftAnchor('month', DateTime(2026, 1, 31), 1),
      DateTime(2026, 2, 28),
    );
  });

  test('custom range is used unchanged', () {
    final custom = DateTimeRange(
      start: DateTime(2026, 2, 3),
      end: DateTime(2026, 2, 19),
    );

    final result = DashboardPeriod.current(
      'custom',
      DateTime(2026, 1, 1),
      customRange: custom,
    );
    expect(result.start, custom.start);
    expect(result.end, custom.end);
  });
}
