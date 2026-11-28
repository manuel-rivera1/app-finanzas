class Movement {
  final String? id;
  final String title, category, description;
  final String? accountId, cardId, contactId;
  final String reason;
  final int amount;
  final bool income;
  final DateTime date;
  const Movement(
      {this.id,
      required this.title,
      required this.category,
      required this.amount,
      required this.income,
      required this.date,
      this.accountId,
      this.cardId,
      this.contactId,
      this.reason = '',
      this.description = ''});

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'category': category,
        'description': description,
        'accountId': accountId,
        'cardId': cardId,
        'contactId': contactId,
        'reason': reason,
        'amount': amount,
        'income': income,
        'date':
            '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}'
      };
  factory Movement.fromMap(Map<String, Object?> m) => Movement(
      id: (m['id'] ?? m['_id']) as String?,
      title: m['title'] as String,
      category: m['category'] as String,
      description: m['description'] as String? ?? '',
      accountId: m['accountId'] as String?,
      cardId: m['cardId'] as String?,
      contactId: m['contactId'] as String?,
      reason: m['reason'] as String? ?? '',
      amount: m['amount'] as int,
      income: m['income'] == true,
      date: DateTime.parse(m['date'] as String));
}
