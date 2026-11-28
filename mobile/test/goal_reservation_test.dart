import 'package:flutter_test/flutter_test.dart';

import 'package:financontrol/models/goal_reservation.dart';
import 'package:financontrol/utils/goal_reservation_rules.dart';

void main() {
  test('reservation serialization retains pending conflict state', () {
    final reservation = GoalReservation.fromMap({
      'id': 'goal-account',
      'goalId': 'goal-1',
      'accountId': 'account-1',
      'amount': 25000,
      'pending': true,
      'conflicted': true,
    });

    expect(reservation.amount, 25000);
    expect(reservation.pending, isTrue);
    expect(reservation.conflicted, isTrue);
    expect(reservation.pendingRemoval, isFalse);
  });

  test('reservation bounds account availability and goal remainder', () {
    expect(
      () => validateGoalReservation(
        amount: 35000,
        calculatedAccountBalance: 40000,
        reservedForOtherGoals: 10000,
        goalRemaining: 50000,
        reservedFromOtherAccounts: 10000,
      ),
      throwsStateError,
    );
    expect(
      () => validateGoalReservation(
        amount: 45000,
        calculatedAccountBalance: 100000,
        reservedForOtherGoals: 0,
        goalRemaining: 50000,
        reservedFromOtherAccounts: 10000,
      ),
      throwsStateError,
    );
    expect(
      () => validateGoalReservation(
        amount: 30000,
        calculatedAccountBalance: 40000,
        reservedForOtherGoals: 10000,
        goalRemaining: 50000,
        reservedFromOtherAccounts: 10000,
      ),
      returnsNormally,
    );
  });
}
