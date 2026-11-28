import 'package:flutter_test/flutter_test.dart';
import 'package:financontrol/utils/goal_projection.dart';

void main() {
  group('GoalProjection', () {
    test('calculates remaining balance and contribution frequencies', () {
      final projection = GoalProjection(
        targetAmount: 1000000,
        savedAmount: 400000,
        today: DateTime(2026, 1, 1),
        targetDate: DateTime(2026, 1, 31),
      );

      expect(projection.remaining, 600000);
      expect(projection.progress, 0.4);
      expect(projection.dailyContribution, 20000);
      expect(projection.weeklyContribution, 120000);
      expect(projection.fortnightlyContribution, 200000);
      expect(projection.monthlyContribution, 600000);
    });

    test('returns no required contribution after a missed deadline', () {
      final projection = GoalProjection(
        targetAmount: 100000,
        savedAmount: 25000,
        today: DateTime(2026, 3, 1),
        targetDate: DateTime(2026, 2, 28),
      );

      expect(projection.deadlinePassed, isTrue);
      expect(projection.dailyContribution, isNull);
      expect(projection.monthlyContribution, isNull);
    });

    test('completed goals need no further contributions', () {
      final projection = GoalProjection(
        targetAmount: 100000,
        savedAmount: 120000,
        today: DateTime(2026, 3, 1),
        targetDate: DateTime(2026, 2, 28),
      );

      expect(projection.remaining, 0);
      expect(projection.progress, 1);
      expect(projection.dailyContribution, 0);
      expect(projection.deadlinePassed, isFalse);
    });

    test('clamps estimated completion to the last day of shorter months', () {
      final projection = GoalProjection(
        targetAmount: 100000,
        savedAmount: 0,
        today: DateTime(2026, 1, 31),
        targetDate: DateTime(2026, 7, 31),
      );

      expect(
        projection.estimatedCompletionDate(50000),
        DateTime(2026, 3, 31),
      );
    });

    test('avoids creating an out-of-range date for tiny contributions', () {
      final projection = GoalProjection(
        targetAmount: 1000000000000,
        savedAmount: 0,
        today: DateTime(2026, 1, 1),
        targetDate: DateTime(2027, 1, 1),
      );

      expect(projection.estimatedCompletionDate(1), isNull);
    });
  });
}
