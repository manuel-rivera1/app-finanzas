class Transfer {
  const Transfer({
    this.id,
    this.clientId,
    this.version = 1,
    required this.sourceAccountId,
    required this.destinationAccountId,
    required this.amount,
    this.fee = 0,
    this.description = '',
    required this.date,
    this.reversedAt,
    this.deletedAt,
  });

  final String? id;
  final String? clientId;
  final int version;
  final String sourceAccountId;
  final String destinationAccountId;
  final int amount;
  final int fee;
  final String description;
  final DateTime date;
  final DateTime? reversedAt;
  final DateTime? deletedAt;

  bool get isActive => reversedAt == null && deletedAt == null;

  Map<String, Object?> toMap() => {
        'id': id,
        'clientId': clientId,
        'version': version,
        'sourceAccountId': sourceAccountId,
        'destinationAccountId': destinationAccountId,
        'amount': amount,
        'fee': fee,
        'description': description,
        'date': _dateOnly(date),
        if (reversedAt != null) 'reversedAt': reversedAt!.toIso8601String(),
        if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
      };

  factory Transfer.fromMap(Map<String, Object?> map) => Transfer(
        id: (map['id'] ?? map['_id']) as String?,
        clientId: map['clientId'] as String?,
        version: (map['version'] as num?)?.toInt() ?? 1,
        sourceAccountId: map['sourceAccountId'] as String,
        destinationAccountId: map['destinationAccountId'] as String,
        amount: (map['amount'] as num).toInt(),
        fee: (map['fee'] as num?)?.toInt() ?? 0,
        description: map['description'] as String? ?? '',
        date: DateTime.parse(map['date'] as String),
        reversedAt: DateTime.tryParse(map['reversedAt'] as String? ?? ''),
        deletedAt: DateTime.tryParse(map['deletedAt'] as String? ?? ''),
      );

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
