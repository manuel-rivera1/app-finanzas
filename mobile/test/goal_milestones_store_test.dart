import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:financontrol/models/goal_milestone.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  setUpAll(() {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  });

  test('conserva los hitos cifrados ante una lectura remota anterior',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final directory = await Directory.systemTemp.createTemp('goal-milestones-');
    addTearDown(() => directory.delete(recursive: true));

    var online = true;
    final database = FinanceDatabase(
      AuthService(),
      onSessionExpired: () async {},
      databasePath: p.join(directory.path, 'finance.db'),
      accountIdProvider: () async => 'owner',
      encryptionKeyProvider: () async => List<int>.filled(32, 12),
      onlineProvider: () async => online,
      accessTokenProvider: () async => 'test-token',
      apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    );
    addTearDown(database.close);
    final staleRequested = Completer<void>();
    final releaseStale = Completer<void>();
    var reads = 0;
    server.listen((request) async {
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (request.method == 'PUT') {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        response.write(jsonEncode({
          'version': 1,
          'milestones': body['milestones'],
        }));
      } else {
        final stale = ++reads > 1;
        if (stale) {
          staleRequested.complete();
          await releaseStale.future;
        }
        response.write(jsonEncode([
          {
            '_id': 'goal-id',
            'data': {
              'name': 'Meta de prueba',
              'savedAmount': stale ? 40000 : 30000,
              'targetAmount': 150000,
            },
          },
        ]));
      }
      await response.close();
    });

    await database.records('goal');
    final pendingRead = database.records('goal');
    await staleRequested.future;
    const milestone = GoalMilestone(label: 'Primer hito', amount: 75000);
    expect(
      await database.saveGoalMilestones(
        goalId: 'goal-id',
        version: 0,
        milestones: [milestone],
      ),
      1,
    );
    releaseStale.complete();
    final refreshed = (await pendingRead).single['data'] as Map;
    expect(refreshed['savedAmount'], 40000);
    expect(refreshed['milestoneVersion'], 1);
    expect(refreshed['milestones'], [milestone.toMap()]);

    online = false;
    final cached = (await database.records('goal')).single['data'];
    expect(cached, refreshed);
  });
}
