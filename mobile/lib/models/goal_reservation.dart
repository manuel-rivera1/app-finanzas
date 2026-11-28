class GoalReservation {
  const GoalReservation({
    required this.id,
    required this.goalId,
    required this.accountId,
    required this.amount,
    this.pending = false,
    this.conflicted = false,
    this.pendingRemoval = false,
  });

  final String id;
  final String goalId;
  final String accountId;
  final int amount;
  final bool pending;
  final bool conflicted;
  final bool pendingRemoval;

  factory GoalReservation.fromMap(Map<String, Object?> map) => GoalReservation(
        id: (map['id'] ?? map['_id']) as String,
        goalId: map['goalId'] as String,
        accountId: map['accountId'] as String,
        amount: (map['amount'] as num).toInt(),
        pending: map['pending'] == true,
        conflicted: map['conflicted'] == true,
        pendingRemoval: map['pendingRemoval'] == true,
      );
}
