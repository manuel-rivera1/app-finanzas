import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class PaymentReminder {
  final String id;
  final String title;
  final String body;
  final DateTime date;

  const PaymentReminder({
    required this.id,
    required this.title,
    required this.body,
    required this.date,
  });
}

class PaymentNotificationService {
  static const _channel = AndroidNotificationDetails(
    'financontrol_payments',
    'Pagos pendientes',
    channelDescription: 'Recordatorios de deudas y gastos recurrentes',
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
  );
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<bool>? _initialization;

  static Future<bool> initialize() {
    final running = _initialization;
    if (running != null) return running;
    final initialize = _initialize();
    _initialization = initialize;
    return initialize;
  }

  static Future<bool> _initialize() async {
    tz_data.initializeTimeZones();
    final localTimeZone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(localTimeZone.identifier));

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_financontrol'),
      ),
    );
    final permission = await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    return permission ?? false;
  }

  static Future<bool> schedule(List<PaymentReminder> reminders) async {
    final allowed = await initialize();
    await _plugin.cancelAll();
    if (!allowed) return false;

    final now = tz.TZDateTime.now(tz.local);
    for (final reminder in reminders) {
      final date = tz.TZDateTime(
        tz.local,
        reminder.date.year,
        reminder.date.month,
        reminder.date.day,
        9,
      );
      if (!date.isAfter(now)) continue;
      await _plugin.zonedSchedule(
        id: _stableId(reminder.id),
        title: reminder.title,
        body: reminder.body,
        scheduledDate: date,
        notificationDetails: const NotificationDetails(android: _channel),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: reminder.id,
      );
    }
    return true;
  }

  static int _stableId(String value) =>
      value.codeUnits.fold(0, (hash, unit) => (hash * 31 + unit) & 0x7fffffff);
}
