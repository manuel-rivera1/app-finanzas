import 'dart:convert';
import 'dart:io';

import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:financontrol/models/financial_contact.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

const _owner = 'finance-queue-owner';
const _privateName = 'Presupuesto privado de prueba';
final _testKey = List<int>.generate(32, (index) => index);

Map<String, Object?> _budget(String name, int amount) => {
      'name': name,
      'amount': amount,
      'period': 'weekly',
      'startsOn': '2026-11-28',
      'endsOn': '',
    };

FinanceDatabase _open(String path, {
  Future<String?> Function()? account,
  Future<bool> Function()? online,
  Uri? base,
}) => FinanceDatabase(
  AuthService(), onSessionExpired: () async {}, databasePath: path,
  accountIdProvider: account ?? (() async => _owner),
  encryptionKeyProvider: () async => _testKey,
  onlineProvider: online ?? (() async => false),
  accessTokenProvider: () async => 'test-token', apiBaseUri: base,
);

void main() {
  setUpAll(() {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  });

  test('offline drafts persist encrypted through restart and isolate accounts', () async {
    final dir = await Directory.systemTemp.createTemp('fc-module-');
    final path = p.join(dir.path, 'test.db');
    var account = _owner;
    var db = _open(path, account: () async => account);
    try {
      await db.saveRecord('budget', data: _budget(_privateName, 20000));
      final draft = (await db.records('budget')).single;
      final id = draft['_id'] as String;
      expect(id, startsWith('draft-'));
      expect(draft['localPending'], isTrue);
      await db.saveRecord('budget', id: id, baseVersion: 0,
          data: _budget(_privateName, 30000));
      expect((await db.financeModulePending()).length, 1);
      expect((await db.records('budget')).single['data'], _budget(_privateName, 30000));
      final raw = await databaseFactory.openDatabase(path,
          options: OpenDatabaseOptions(singleInstance: false));
      expect((await raw.query('finance_module_queue')).single['encrypted_payload'],
          isNot(contains(_privateName)));
      await raw.close();
      await db.close();
      db = _open(path, account: () async => account);
      expect((await db.records('budget')).single['data'], _budget(_privateName, 30000));
      account = 'other-user';
      expect(await db.records('budget'), isEmpty);
      expect(await db.financeModulePending(), isEmpty);
      account = _owner;
      await db.removeRecord('budget', id, baseVersion: 0);
      expect(await db.records('budget'), isEmpty);
      expect(await db.financeModulePending(), isEmpty);
      await expectLater(db.saveRecord('budget', data: _budget('Inválido', -1)),
          throwsA(isA<FormatException>()));
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('account, card and goal drafts are persisted but never exposed as ledger IDs', () async {
    final dir = await Directory.systemTemp.createTemp('fc-reference-draft-');
    final path = p.join(dir.path, 'test.db');
    var db = _open(path);
    final account = <String, Object?>{'name': 'Nequi', 'kind': 'wallet', 'initialBalance': 10000};
    final card = <String, Object?>{'name': 'Tarjeta', 'creditLimit': 300000, 'closingDay': 5, 'dueDay': 20};
    final goal = <String, Object?>{'name': 'Computador', 'targetAmount': 2000000,
      'savedAmount': 0, 'targetDate': '2027-05-28', 'priority': 'high', 'icon': 'laptop', 'status': 'active'};
    try {
      await db.saveRecord('account', data: account);
      await db.saveRecord('card', data: card);
      await db.saveRecord('goal', data: goal);
      await db.close();
      db = _open(path);
      for (final type in ['account', 'card', 'goal']) {
        expect(await db.records(type), isEmpty);
        final draft = (await db.financeModuleManagementRecords(type)).single;
        expect(draft['_id'], startsWith('draft-'));
        expect(draft['localPending'], isTrue);
        expect(draft['confirmedRecord'], isNull);
      }
      final draft = (await db.financeModuleManagementRecords('goal')).single;
      final id = draft['_id'] as String;
      await db.saveRecord('goal', id: id, baseVersion: 0, data: {...goal, 'status': 'paused'});
      expect(((await db.financeModuleManagementRecords('goal')).single['data'] as Map)['status'], 'paused');
      await expectLater(db.saveRecord('goal', data: {...goal, 'savedAmount': 100}), throwsA(isA<FormatException>()));
      await db.removeRecord('goal', id, baseVersion: 0);
      expect(await db.financeModuleManagementRecords('goal'), isEmpty);
      expect((await db.financeModulePending()).length, 2);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('v11 migration creates queue without replacing existing contacts', () async {
    final dir = await Directory.systemTemp.createTemp('fc-module-migration-');
    final path = p.join(dir.path, 'legacy.db');
    var db = _open(path);
    try {
      await db.all();
      await db.saveFinancialContact(const FinancialContact(name: 'Contacto anterior'));
      await db.close();
      final legacy = await databaseFactory.openDatabase(path);
      await legacy.execute('DROP TABLE finance_module_queue');
      await legacy.setVersion(11);
      await legacy.close();
      db = _open(path);
      expect((await db.financialContacts()).single.name, 'Contacto anterior');
      await db.saveRecord('category', data: {'name': 'Mercado', 'kind': 'expense'});
      expect((await db.financeModulePending()).single.type, 'category');
      expect((await db.records('category')).single['data'], {'name': 'Mercado', 'kind': 'expense'});
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('old deployment is not written to; retry reuses create ID and reviews stale edits', () async {
    final dir = await Directory.systemTemp.createTemp('fc-module-http-');
    final path = p.join(dir.path, 'http.db');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const remoteId = '507f1f77bcf86cd799439012';
    bool protocol = false;
    bool failFirstCreate = true;
    final createIds = <String>[];
    final updateVersions = <int>[];
    Map<String, Object?>? remote;
    server.listen((request) async {
      Future<void> reply(int code, [Object? body]) async {
        request.response.statusCode = code;
        if (protocol && request.uri.path.startsWith('/api/finance/category')) {
          request.response.headers.set('X-FinanControl-Finance-Protocol', '1');
        }
        if (body != null) {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(body));
        }
        await request.response.close();
      }
      final text = await utf8.decoder.bind(request).join();
      final body = text.isEmpty ? <String, Object?>{} :
          Map<String, Object?>.from(jsonDecode(text) as Map);
      if (request.headers.value(HttpHeaders.authorizationHeader) != 'Bearer test-token') {
        await reply(401, {'error': 'No autorizado'});
        return;
      }
      final endpoint = request.uri.path;
      if (request.method == 'GET' && endpoint == '/api/finance/category') {
        await reply(200, remote == null ? [] : [remote]);
      } else if (request.method == 'POST' && endpoint == '/api/finance/category/versioned') {
        createIds.add(body['clientId'] as String);
        remote ??= {'_id': remoteId, 'version': 1, 'data': body['data'], 'deletedAt': null};
        if (failFirstCreate) {
          failFirstCreate = false;
          await reply(503, {'error': 'Respuesta perdida de prueba'});
        } else {
          await reply(200, remote);
        }
      } else if (request.method == 'PUT' && endpoint == '/api/finance/category/$remoteId/versioned') {
        final version = body['baseVersion'] as int;
        updateVersions.add(version);
        if (version != remote!['version']) {
          await reply(409, {'error': 'conflict', 'current': remote});
        } else {
          remote = {...remote!, 'version': version + 1, 'data': body['data']};
          await reply(200, remote);
        }
      } else if (request.method == 'DELETE' && endpoint == '/api/finance/category/$remoteId/versioned') {
        remote = {...remote!, 'version': (remote!['version'] as int) + 1,
          'deletedAt': '2026-11-28T00:00:00.000Z'};
        await reply(204);
      } else if (request.method == 'GET' &&
          (endpoint == '/api/movements' || endpoint == '/api/transfers' ||
           endpoint == '/api/finance/goal' || endpoint.startsWith('/api/classification/'))) {
        await reply(200, []);
      } else {
        await reply(404, {'error': 'not found'});
      }
    });
    var online = false;
    final base = Uri.parse('http://127.0.0.1:${server.port}');
    var db = _open(path, online: () async => online, base: base);
    try {
      await db.saveRecord('category', data: {'name': 'Local', 'kind': 'expense'});
      online = true;
      await db.synchronize();
      expect(createIds, isEmpty);
      expect(await db.financeModulePending(), hasLength(1));
      protocol = true;
      await db.retryFinanceModuleWrites();
      await db.synchronize();
      expect(createIds, hasLength(1));
      expect((await db.financeModulePending()).single.attempted, isTrue);
      await db.close();
      db = _open(path, online: () async => online, base: base);
      await db.retryFinanceModuleWrites();
      await db.synchronize();
      expect(createIds, hasLength(2));
      expect(createIds.first, createIds.last);
      expect(await db.financeModulePending(), isEmpty);
      expect((await db.records('category')).single['_id'], remoteId);
      online = false;
      await db.saveRecord('category', id: remoteId, baseVersion: 1,
          data: {'name': 'Mi edición', 'kind': 'expense'});
      remote = {...remote!, 'version': 2, 'data': {'name': 'Otro dispositivo', 'kind': 'expense'}};
      online = true;
      await db.synchronize();
      final conflict = (await db.financeModulePending()).single;
      expect(conflict.requiresReview, isTrue);
      expect(conflict.canKeepLocal, isTrue);
      expect(conflict.remote!['version'], 2);
      await db.resolveFinanceModulePending('category', remoteId, keepLocal: true);
      await db.synchronize();
      expect(updateVersions, [1, 2]);
      expect(remote!['version'], 3);
      expect(remote!['data'], {'name': 'Mi edición', 'kind': 'expense'});
      expect(await db.financeModulePending(), isEmpty);
      online = false;
      await db.removeRecord('category', remoteId, baseVersion: 3);
      expect(await db.records('category'), isEmpty);
      expect((await db.financeModulePending()).single.action, 'delete');
      online = true;
      await db.synchronize();
      expect(await db.financeModulePending(), isEmpty);
      expect(remote!['deletedAt'], isNotNull);
    } finally {
      await db.close();
      await server.close(force: true);
      await dir.delete(recursive: true);
    }
  });
}
