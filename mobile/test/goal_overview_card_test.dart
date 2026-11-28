import 'package:financontrol/screens/goal_overview_card.dart';
import 'package:financontrol/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('goal completion derives from the amount and can reopen after a withdrawal', () {
    final now = DateTime(2026, 11, 28);
    final data = <String, Object?>{'targetAmount': 100, 'savedAmount': 100, 'targetDate': '2027-01-01'};
    expect(goalDisplayStatus(data, now), 'completed');
    data['savedAmount'] = 80;
    expect(goalDisplayStatus(data, now), 'active');
    data['status'] = 'paused';
    expect(goalDisplayStatus(data, now), 'paused');
    data['status'] = 'archived';
    expect(goalDisplayStatus(data, now), 'archived');
    data['status'] = 'active';
    expect(goalDisplayStatus(data, DateTime(2027, 1, 2)), 'overdue');
  });

  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    testWidgets('pending goal card displays the sync restriction in ${theme.brightness}', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: ListView(children: [
        GoalOverviewCard(record: const {'_id': 'draft-1', 'localPending': true, 'data': {
          'name': 'Computador', 'targetAmount': 3000000, 'savedAmount': 0, 'icon': 'laptop',
        }}, onOpen: null, onEdit: () {}, onSimulate: () {}, onDeleteDraft: () {}),
      ]))));
      await tester.pumpAndSettle();
      expect(find.text('Pendiente de sincronizar'), findsOneWidget);
      expect(find.text('Ver meta'), findsNothing);
      expect(find.text('Simular'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
