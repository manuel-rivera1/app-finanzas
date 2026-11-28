import '../models/financial_contact.dart';

enum ClassificationRuleMode { remember, alwaysAsk }

enum ClassificationSource {
  rememberedRule,
  askRule,
  financialContact,
  colombianMerchant
}

class ClassificationRule {
  const ClassificationRule({
    this.merchant = '',
    this.recipientId = '',
    this.reason = '',
    required this.category,
    required this.mode,
  });

  final String merchant;
  final String recipientId;
  final String reason;
  final String category;
  final ClassificationRuleMode mode;

  List<String> get scope => [
        LocalCategorizer.normalize(merchant),
        recipientId,
        LocalCategorizer.normalize(reason),
      ];

  bool sameScope(ClassificationRule other) {
    final [merchant, recipient, reason] = scope;
    final [otherMerchant, otherRecipient, otherReason] = other.scope;
    return merchant == otherMerchant &&
        recipient == otherRecipient &&
        reason == otherReason;
  }

  Map<String, Object?> toMap() => {
        'merchant': merchant,
        'recipientId': recipientId,
        'reason': reason,
        'category': category,
        'mode': mode.name,
      };

  factory ClassificationRule.fromMap(Map<String, Object?> map) =>
      ClassificationRule(
        merchant: map['merchant'] as String? ?? '',
        recipientId: map['recipientId'] as String? ?? '',
        reason: map['reason'] as String? ?? '',
        category: map['category'] as String,
        mode: ClassificationRuleMode.values.firstWhere(
          (mode) => mode.name == map['mode'],
        ),
      );
}

class ClassificationSuggestion {
  const ClassificationSuggestion({
    required this.category,
    required this.source,
    required this.requiresConfirmation,
    this.rule,
  });

  final String category;
  final ClassificationSource source;
  final bool requiresConfirmation;
  final ClassificationRule? rule;
}

class LocalCategorizer {
  static const Map<String, String> _colombianMerchants = {
    'ara': 'Alimentación',
    'carulla': 'Alimentación',
    'd1': 'Alimentación',
    'exito': 'Alimentación',
    'jumbo': 'Alimentación',
    'olimpica': 'Alimentación',
    'rappi': 'Alimentación',
    'dominos': 'Alimentación',
    'el corral': 'Alimentación',
    'juan valdez': 'Alimentación',
    'uber': 'Transporte',
    'didi': 'Transporte',
    'cabify': 'Transporte',
    'indrive': 'Transporte',
    'transmilenio': 'Transporte',
    'sitp': 'Transporte',
    'metro de medellin': 'Transporte',
    'cine colombia': 'Entretenimiento',
    'netflix': 'Entretenimiento',
    'prime video': 'Entretenimiento',
    'spotify': 'Entretenimiento',
    'farmatodo': 'Salud',
    'cruz verde': 'Salud',
    'homecenter': 'Hogar',
    'enel': 'Servicios',
    'epm': 'Servicios',
    'vanti': 'Servicios',
    'claro': 'Servicios',
    'movistar': 'Servicios',
    'tigo': 'Servicios',
  };

  static String normalize(String value) {
    final withoutAccents = value
        .toLowerCase()
        .replaceAll(RegExp('[áàäâ]'), 'a')
        .replaceAll(RegExp('[éèëê]'), 'e')
        .replaceAll(RegExp('[íìïî]'), 'i')
        .replaceAll(RegExp('[óòöô]'), 'o')
        .replaceAll(RegExp('[úùüû]'), 'u')
        .replaceAll('ñ', 'n');
    return withoutAccents
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static ClassificationSuggestion? suggest({
    required String merchant,
    String description = '',
    String? recipientId,
    String reason = '',
    Iterable<ClassificationRule> rules = const [],
    Iterable<FinancialContact> contacts = const [],
  }) {
    final normalizedMerchant = normalize(merchant);
    final normalizedReason = normalize(reason);
    ClassificationRule? matchingRule;
    var priority = 0;
    for (final rule in rules) {
      final [ruleMerchant, ruleRecipient, ruleReason] = rule.scope;
      if (ruleRecipient.isNotEmpty && ruleRecipient != recipientId) continue;
      if (ruleReason.isNotEmpty && ruleReason != normalizedReason) continue;
      if (ruleMerchant.isNotEmpty && ruleMerchant != normalizedMerchant) {
        continue;
      }
      final rank = ruleRecipient.isNotEmpty
          ? (ruleReason.isNotEmpty ? 4 : 3)
          : ruleReason.isNotEmpty
              ? 2
              : ruleMerchant.isNotEmpty
                  ? 1
                  : 0;
      if (rank > priority) {
        priority = rank;
        matchingRule = rule;
      }
    }
    if (matchingRule != null) {
      final remembered = matchingRule.mode == ClassificationRuleMode.remember;
      return ClassificationSuggestion(
        category: matchingRule.category,
        source: remembered
            ? ClassificationSource.rememberedRule
            : ClassificationSource.askRule,
        requiresConfirmation: !remembered,
        rule: matchingRule,
      );
    }

    for (final contact in contacts) {
      if (contact.archived || contact.category.trim().isEmpty) continue;
      final name = normalize(contact.name);
      final alias = normalize(contact.alias);
      final matches = recipientId == null
          ? normalizedMerchant.isNotEmpty &&
              (normalizedMerchant == name || normalizedMerchant == alias)
          : recipientId == contact.id;
      if (matches) {
        return ClassificationSuggestion(
          category: contact.category,
          source: ClassificationSource.financialContact,
          requiresConfirmation: true,
        );
      }
    }

    if (normalizedMerchant.isEmpty) return null;
    final searchable = ' $normalizedMerchant ${normalize(description)} ';
    for (final entry in _colombianMerchants.entries) {
      if (searchable.contains(' ${entry.key} ')) {
        return ClassificationSuggestion(
          category: entry.value,
          source: ClassificationSource.colombianMerchant,
          requiresConfirmation: true,
        );
      }
    }
    return null;
  }
}
