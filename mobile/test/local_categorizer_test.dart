import 'package:flutter_test/flutter_test.dart';
import 'package:financontrol/models/financial_contact.dart';
import 'package:financontrol/utils/local_categorizer.dart';

void main() {
  test('normalizes Colombian merchant names and matches whole phrases', () {
    expect(LocalCategorizer.normalize('  Éxito—La 70 '), 'exito la 70');
    final grocery = LocalCategorizer.suggest(merchant: 'Compra en Éxito');
    expect(grocery?.category, 'Alimentación');
    expect(grocery?.requiresConfirmation, isTrue);
    expect(LocalCategorizer.suggest(merchant: 'D1ficultad'), isNull);
  });

  test('explicit remembered rule takes precedence and can be removed by policy',
      () {
    final remembered = ClassificationRule(
      merchant: 'Éxito',
      category: 'Hogar personalizado',
      mode: ClassificationRuleMode.remember,
    );
    final suggestion = LocalCategorizer.suggest(
      merchant: 'EXITO',
      rules: [remembered],
    );
    expect(suggestion?.category, 'Hogar personalizado');
    expect(suggestion?.source, ClassificationSource.rememberedRule);
    expect(suggestion?.requiresConfirmation, isFalse);

    final alwaysAsk = LocalCategorizer.suggest(
      merchant: 'Exito',
      rules: [
        ClassificationRule(
          merchant: 'Exito',
          category: 'Personalizada',
          mode: ClassificationRuleMode.alwaysAsk,
        ),
      ],
    );
    expect(alwaysAsk?.category, 'Personalizada');
    expect(alwaysAsk?.source, ClassificationSource.askRule);
    expect(alwaysAsk?.requiresConfirmation, isTrue);
  });

  test('does not invent a category for an unknown merchant', () {
    expect(
      LocalCategorizer.suggest(
        merchant: 'Comercio no identificado',
        description: 'Pago recibido',
      ),
      isNull,
    );
  });

  test('uses an explicitly chosen contact category but asks for confirmation',
      () {
    final suggestion = LocalCategorizer.suggest(
      merchant: 'Mamá',
      contacts: const [
        FinancialContact(
          name: 'María Pérez',
          alias: 'Mamá',
          category: 'Apoyo familiar',
        ),
      ],
    );
    expect(suggestion?.category, 'Apoyo familiar');
    expect(suggestion?.source, ClassificationSource.financialContact);
    expect(suggestion?.requiresConfirmation, isTrue);
  });
}
