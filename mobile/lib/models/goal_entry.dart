class GoalEntry {
  const GoalEntry({
    required this.id,
    required this.goalId,
    required this.clientId,
    required this.operation,
    required this.kind,
    required this.amount,
    required this.date,
    this.note = '',
    this.linkedMovementId,
    this.version = 1,
    this.supersedes,
    this.supersededAt,
    this.reversalOf,
    this.reversedAt,
    this.pending = false,
    this.conflicted = false,
  });

  final String id;
  final String goalId;
  final String clientId;
  final String operation;
  final String kind;
  final int amount;
  final DateTime date;
  final String note;
  final String? linkedMovementId;
  final int version;
  final String? supersedes;
  final DateTime? supersededAt;
  final String? reversalOf;
  final DateTime? reversedAt;
  final bool pending;
  final bool conflicted;

  bool get affectsBalance =>
      supersededAt == null && reversedAt == null && !conflicted;

  Map<String, Object?> toMap() => {
        'id': id,
        'goalId': goalId,
        'clientId': clientId,
        'operation': operation,
        'kind': kind,
        'amount': amount,
        'date': _dateOnly(date),
        'note': note,
        'linkedMovementId': linkedMovementId,
        'version': version,
        if (supersedes != null) 'supersedes': supersedes,
        if (supersededAt != null)
          'supersededAt': supersededAt!.toIso8601String(),
        if (reversalOf != null) 'reversalOf': reversalOf,
        if (reversedAt != null) 'reversedAt': reversedAt!.toIso8601String(),
        'pending': pending,
        'conflicted': conflicted,
      };

  factory GoalEntry.fromMap(Map<String, Object?> map) => GoalEntry(
        id: (map['id'] ?? map['_id'] ?? map['clientId']) as String,
        goalId: map['goalId'] as String,
        clientId: map['clientId'] as String,
        operation: map['operation'] as String,
        kind: map['kind'] as String,
        amount: (map['amount'] as num).toInt(),
        date: DateTime.parse(map['date'] as String),
        note: map['note'] as String? ?? '',
        linkedMovementId: map['linkedMovementId'] as String?,
        version: (map['version'] as num?)?.toInt() ?? 1,
        supersedes: map['supersedes'] as String?,
        supersededAt: DateTime.tryParse(map['supersededAt'] as String? ?? ''),
        reversalOf: map['reversalOf'] as String?,
        reversedAt: DateTime.tryParse(map['reversedAt'] as String? ?? ''),
        pending: map['pending'] == true,
        conflicted: map['conflicted'] == true,
      );

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
