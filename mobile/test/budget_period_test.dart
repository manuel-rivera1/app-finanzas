import 'package:financontrol/models/movement.dart';
import 'package:financontrol/models/transfer.dart';
import 'package:financontrol/utils/budget_period.dart';
import 'package:flutter_test/flutter_test.dart';

Movement _movement(DateTime date,
        {String category = 'Mercado', bool income = false}) =>
    Movement(
        title: 'Prueba',
        category: category,
        amount: 100,
        income: income,
        date: date);

Transfer _transfer(DateTime date, {bool reversed = false}) => Transfer(
      sourceAccountId: 'origen',
      destinationAccountId: 'destino',
      amount: 800,
      fee: 10,
      date: date,
      reversedAt: reversed ? date : null,
    );

void main() {
  test('weekly budgets follow Monday and Sunday across year boundaries', () {
    const data = {'period': 'weekly', 'startsOn': '2025-12-31'};
    final first = BudgetPeriod.range(data, DateTime(2026, 1, 1))!;
    expect(first.start, DateTime(2025, 12, 31));
    expect(first.end, DateTime(2026, 1, 4));
    expect(BudgetPeriod.contains(first, DateTime(2025, 12, 30)), isFalse);
    expect(BudgetPeriod.contains(first, DateTime(2026, 1, 4, 23, 59)), isTrue);
    expect(BudgetPeriod.contains(first, DateTime(2026, 1, 5)), isFalse);

    final following = BudgetPeriod.range(data, DateTime(2026, 1, 5))!;
    expect(following.start, DateTime(2026, 1, 5));
    expect(following.end, DateTime(2026, 1, 11));
    expect(BudgetPeriod.range(data, DateTime(2025, 12, 20)), isNull);
  });

  test('legacy months and fortnights retain the calendar boundaries', () {
    const monthly = {'period': 'monthly', 'startsOn': '2024-02-14'};
    const fortnightly = {'period': 'fortnightly', 'startsOn': '2024-02-14'};
    final month = BudgetPeriod.range(monthly, DateTime(2024, 2, 20))!;
    final firstHalf = BudgetPeriod.range(fortnightly, DateTime(2024, 2, 15))!;
    final secondHalf = BudgetPeriod.range(fortnightly, DateTime(2024, 2, 16))!;
    expect(month.start, DateTime(2024, 2, 14));
    expect(month.end, DateTime(2024, 2, 29));
    expect(firstHalf.start, DateTime(2024, 2, 14));
    expect(firstHalf.end, DateTime(2024, 2, 15));
    expect(secondHalf.start, DateTime(2024, 2, 16));
    expect(secondHalf.end, DateTime(2024, 2, 29));
    expect(BudgetPeriod.parseDate('2025-02-29'), isNull);
  });

  test('fixed ranges count qualifying expenses and active fees inclusively',
      () {
    const data = {
      'period': 'custom',
      'startsOn': '2026-01-30',
      'endsOn': '2026-02-02',
    };
    final range = BudgetPeriod.range(data, DateTime(2026, 4, 1))!;
    expect(range.start, DateTime(2026, 1, 30));
    expect(range.end, DateTime(2026, 2, 2));
    expect(BudgetPeriod.contains(range, DateTime(2026, 4, 1)), isFalse);
    expect(
      BudgetPeriod.range({...data, 'endsOn': '2026-01-29'}, DateTime(2026, 2)),
      isNull,
    );
    final movements = [
      _movement(DateTime(2026, 1, 29)),
      _movement(DateTime(2026, 1, 30)),
      _movement(DateTime(2026, 2, 2, 23, 59), category: 'Comisiones'),
      _movement(DateTime(2026, 2, 1), income: true),
      _movement(DateTime(2026, 2, 3)),
    ];
    final transfers = [
      _transfer(DateTime(2026, 1, 29)),
      _transfer(DateTime(2026, 2, 2, 23, 59)),
      _transfer(DateTime(2026, 2, 1), reversed: true),
    ];
    int spent(String category) => BudgetPeriod.spent(
          range,
          category: category,
          movements: movements,
          transfers: transfers,
        );
    expect(spent(''), 210);
    expect(spent('Mercado'), 100);
    expect(spent('Comisiones'), 110);
  });
}
