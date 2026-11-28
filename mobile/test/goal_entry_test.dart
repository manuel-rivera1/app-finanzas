import 'package:flutter_test/flutter_test.dart';

import 'package:financontrol/models/goal_entry.dart';
import 'package:financontrol/utils/goal_ledger.dart';

void main() {
  test('goal entry serialization preserves local idempotency and sync state',
      () {
    final entry = GoalEntry(
      id: 'local-entry',
      goalId: 'goal-1',
      clientId: 'client-1',
      operation: 'contribution',
      kind: 'extraordinary',
      amount: 125000,
      date: DateTime(2026, 11, 28),
      note: 'Prima',
      pending: true,
    );

    final restored = GoalEntry.fromMap(entry.toMap());

    expect(restored.id, 'local-entry');
    expect(restored.goalId, 'goal-1');
    expect(restored.clientId, 'client-1');
    expect(restored.amount, 125000);
    expect(restored.pending, isTrue);
    expect(restored.affectsBalance, isTrue);
  });

  test('superseded and reversed originals do not count as active ledger rows',
      () {
    final superseded = GoalEntry(
      id: 'old',
      goalId: 'goal-1',
      clientId: 'old',
      operation: 'contribution',
      kind: 'manual',
      amount: 1000,
      date: DateTime(2026),
      supersededAt: DateTime(2026, 11, 28),
    );
    final reversed = GoalEntry(
      id: 'reversed',
      goalId: 'goal-1',
      clientId: 'reversed',
      operation: 'contribution',
      kind: 'manual',
      amount: 1000,
      date: DateTime(2026),
      reversedAt: DateTime(2026, 11, 28),
    );
    final reversal = GoalEntry(
      id: 'compensation',
      goalId: 'goal-1',
      clientId: 'compensation',
      operation: 'withdrawal',
      kind: 'manual',
      amount: 1000,
      date: DateTime(2026),
      reversalOf: 'reversed',
    );

    expect(superseded.affectsBalance, isFalse);
    expect(reversed.affectsBalance, isFalse);
    expect(reversal.affectsBalance, isTrue);
  });

  test('goal ledger applies contributions and rejects overdrawn withdrawals',
      () {
    expect(
      goalBalanceAfterEntry(
        savedAmount: 10000,
        operation: 'contribution',
        amount: 2500,
      ),
      12500,
    );
    expect(
      goalBalanceAfterEntry(
        savedAmount: 10000,
        operation: 'withdrawal',
        amount: 2500,
      ),
      7500,
    );
    expect(
      () => goalBalanceAfterEntry(
        savedAmount: 1000,
        operation: 'withdrawal',
        amount: 1001,
      ),
      throwsStateError,
    );
  });
}
