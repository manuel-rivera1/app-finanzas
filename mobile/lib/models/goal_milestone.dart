class GoalMilestone {
  const GoalMilestone({required this.label, required this.amount});

  static const limit = 12;
  final String label;
  final int amount;

  Map<String, Object?> toMap() => {'label': label, 'amount': amount};

  static List<GoalMilestone> readList(Object? value) {
    if (value is! List) return [];
    return [
      for (final item in value)
        if (item is Map && item['label'] is String && item['amount'] is int)
          GoalMilestone(
            label: item['label'] as String,
            amount: item['amount'] as int,
          ),
    ]..sort((a, b) => a.amount.compareTo(b.amount));
  }

  static void preserveLatest(Map incoming, Map? previous) {
    if ((previous?['milestoneVersion'] as int? ?? 0) <=
        (incoming['milestoneVersion'] as int? ?? 0)) {
      return;
    }
    incoming['milestones'] = previous!['milestones'];
    incoming['milestoneVersion'] = previous['milestoneVersion'];
  }
}
