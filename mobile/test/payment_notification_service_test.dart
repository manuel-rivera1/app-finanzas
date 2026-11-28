import 'package:financontrol/services/payment_notification_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('rebuilds reminders with private generic notification content',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final messenger = tester.binding.defaultBinaryMessenger;
    const timezoneChannel = MethodChannel('flutter_timezone');
    const notificationsChannel =
        MethodChannel('dexterous.com/flutter/local_notifications');
    final calls = <MethodCall>[];

    messenger.setMockMethodCallHandler(timezoneChannel, (_) async {
      return 'America/Bogota';
    });
    messenger.setMockMethodCallHandler(notificationsChannel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(timezoneChannel, null);
      messenger.setMockMethodCallHandler(notificationsChannel, null);
    });

    final date = DateTime.now().add(const Duration(days: 2));
    final scheduled = await PaymentNotificationService.schedule([
      PaymentReminder(id: 'debt:record-id', date: date),
    ]);

    expect(scheduled, isTrue);
    expect(
        calls.map((call) => call.method),
        containsAllInOrder([
          'cancelAll',
          'zonedSchedule',
        ]));
    final arguments =
        calls.singleWhere((call) => call.method == 'zonedSchedule').arguments;
    expect(arguments['title'], 'Recordatorio de pago');
    expect(arguments['body'], 'Consulta los detalles en FinanControl.');
    expect(arguments['platformSpecifics']['visibility'],
        NotificationVisibility.private.index);
    expect(arguments['payload'], 'debt:record-id');
    final alarm = DateTime.parse(arguments['scheduledDateTime'] as String);
    expect(alarm, DateTime(date.year, date.month, date.day, 9));
  });
}
