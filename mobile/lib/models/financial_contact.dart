class FinancialContact {
  const FinancialContact({
    this.id,
    required this.name,
    this.alias = '',
    this.institution = 'other',
    this.category = '',
    this.note = '',
    this.archived = false,
  });

  final String? id;
  final String name;
  final String alias;
  final String institution;
  final String category;
  final String note;
  final bool archived;

  Map<String, Object?> toMap() => {
        'name': name,
        'alias': alias,
        'institution': institution,
        'category': category,
        'note': note,
        'archived': archived,
      };

  factory FinancialContact.fromMap(Map<String, Object?> map, {String? id}) =>
      FinancialContact(
        id: id ?? map['id'] as String?,
        name: map['name'] as String,
        alias: map['alias'] as String? ?? '',
        institution: map['institution'] as String? ?? 'other',
        category: map['category'] as String? ?? '',
        note: map['note'] as String? ?? '',
        archived: map['archived'] as bool? ?? false,
      );
}
