class GoalReservation {
  const GoalReservation({
    required this.id,
    required this.goalId,
    required this.accountId,
    required this.amount,
  });

  final String id;
  final String goalId;
  final String accountId;
  final int amount;

  factory GoalReservation.fromMap(Map<String, Object?> map) => GoalReservation(
        id: map['_id'] as String,
        goalId: map['goalId'] as String,
        accountId: map['accountId'] as String,
        amount: (map['amount'] as num).toInt(),
      );
}
