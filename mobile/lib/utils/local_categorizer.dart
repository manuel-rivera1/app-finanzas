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
    required this.merchant,
    required this.category,
    required this.mode,
  });

  final String merchant;
  final String category;
  final ClassificationRuleMode mode;

  Map<String, Object?> toMap() => {
        'merchant': merchant,
        'category': category,
        'mode': mode.name,
      };

  factory ClassificationRule.fromMap(Map<String, Object?> map) =>
      ClassificationRule(
        merchant: map['merchant'] as String,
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
  });

  final String category;
  final ClassificationSource source;
  final bool requiresConfirmation;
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
    Iterable<ClassificationRule> rules = const [],
    Iterable<FinancialContact> contacts = const [],
  }) {
    final normalizedMerchant = normalize(merchant);
    if (normalizedMerchant.isEmpty) return null;

    for (final rule in rules) {
      if (normalize(rule.merchant) != normalizedMerchant) continue;
      final remembered = rule.mode == ClassificationRuleMode.remember;
      return ClassificationSuggestion(
        category: rule.category,
        source: remembered
            ? ClassificationSource.rememberedRule
            : ClassificationSource.askRule,
        requiresConfirmation: !remembered,
      );
    }

    for (final contact in contacts) {
      if (contact.archived || contact.category.trim().isEmpty) continue;
      final name = normalize(contact.name);
      final alias = normalize(contact.alias);
      if (normalizedMerchant == name ||
          (alias.isNotEmpty && normalizedMerchant == alias)) {
        return ClassificationSuggestion(
          category: contact.category,
          source: ClassificationSource.financialContact,
          requiresConfirmation: true,
        );
      }
    }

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
