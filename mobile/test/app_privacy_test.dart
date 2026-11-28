import 'package:financontrol/providers/app_privacy_controller.dart';
import 'package:financontrol/providers/auth_provider.dart';
import 'package:financontrol/screens/app_privacy_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  const channel = MethodChannel('financontrol/app_privacy');

  testWidgets('requires verification at launch and again after backgrounding',
      (tester) async {
    var verified = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'unlock') return verified;
      return {'lockEnabled': true, 'hideScreen': false, 'deviceSecure': true};
    });
    final privacy = AppPrivacyController();
    addTearDown(privacy.dispose);

    expect(privacy.obscured, isTrue);
    await tester.pump();
    expect(privacy.obscured, isTrue);
    await privacy.unlock();
    expect(privacy.obscured, isTrue);
    expect(privacy.error, isNotNull);

    verified = true;
    await privacy.unlock();
    expect(privacy.obscured, isFalse);
    privacy.didChangeAppLifecycleState(AppLifecycleState.hidden);
    expect(privacy.obscured, isTrue);
    await privacy.unlock();
    expect(privacy.obscured, isTrue);
    privacy.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(privacy.obscured, isFalse);
  });

  testWidgets('configurable grace period still hides the app and locks on expiry', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'unlock') return true;
      return {'lockEnabled': true, 'hideScreen': false, 'deviceSecure': true, 'autoLockSeconds': 60};
    });
    var elapsed = Duration.zero;
    final privacy = AppPrivacyController(elapsed: () => elapsed);
    addTearDown(privacy.dispose);
    await tester.pump();
    expect(privacy.obscured, isTrue);
    await privacy.unlock();
    expect(privacy.obscured, isFalse);
    privacy.didChangeAppLifecycleState(AppLifecycleState.hidden);
    expect(privacy.obscured, isTrue);
    elapsed = const Duration(seconds: 30);
    privacy.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(privacy.obscured, isFalse);
    privacy.didChangeAppLifecycleState(AppLifecycleState.hidden);
    elapsed = const Duration(seconds: 90);
    privacy.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(privacy.obscured, isTrue);
  });

  testWidgets('screen privacy can be configured independently of app lock',
      (tester) async {
    var hideScreen = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setHideScreen') {
        hideScreen = call.arguments['enabled'] as bool;
        return null;
      }
      return {
        'lockEnabled': false,
        'hideScreen': hideScreen,
        'deviceSecure': false,
      };
    });
    final privacy = AppPrivacyController();
    addTearDown(privacy.dispose);
    await tester.pump();
    expect(privacy.obscured, isFalse);
    await privacy.setHideScreen(true);
    expect(privacy.settings!.hideScreen, isTrue);
    privacy.didChangeAppLifecycleState(AppLifecycleState.hidden);
    expect(privacy.obscured, isFalse);
  });

  testWidgets('the root gate hides route content until the device verifies',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'unlock') return true;
      return {'lockEnabled': true, 'hideScreen': false, 'deviceSecure': true};
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          builder: (_, child) => ChangeNotifierProvider(
            create: (_) => AppPrivacyController(),
            child: AppPrivacyGate(child: child!),
          ),
          home: const Scaffold(body: Text('Datos financieros')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Datos financieros'), findsNothing);
    await tester.tap(find.text('Desbloquear'));
    await tester.pumpAndSettle();
    expect(find.text('Datos financieros'), findsOneWidget);
  });
}
