import 'dart:convert';
import 'dart:io';

import 'package:financontrol/data/auth_service.dart';
import 'package:financontrol/data/database.dart';
import 'package:financontrol/models/financial_contact.dart';
import 'package:financontrol/utils/local_categorizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  setUpAll(() {
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  });

  test('retries persisted directory changes, restores and resolves conflicts',
      () async {
    final directory = await Directory.systemTemp.createTemp('classification-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final records = <String, Map<String, Object?>>{};
    final mutations = <String, String>{};
    var loseFirstContactResponse = true;
    server.listen((request) async {
      final response = request.response;
      final parts = request.uri.pathSegments;
      Object? body = [];
      if (request.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer directory-test') {
        response.statusCode = 401;
      } else if (parts.length >= 3 && parts[1] == 'classification') {
        final collection = parts[2];
        if (request.method == 'GET') {
          body = records.entries
              .where((entry) => entry.key.startsWith('$collection/'))
              .map((entry) => entry.value)
              .toList();
        } else {
          final id = parts[3];
          final key = '$collection/$id';
          final change =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final current = records[key];
          final version = current?['version'] as int? ?? 0;
          final mutation = change['mutationId'] as String;
          if (mutations[key] == mutation) {
            body = current;
          } else if (change['baseVersion'] != version) {
            response.statusCode = 409;
            body = {'current': current};
          } else {
            body = records[key] = {
              'id': id,
              'version': version + 1,
              'deleted': change['data'] == null,
              'data': change['data'],
            };
            mutations[key] = mutation;
            if (collection == 'contacts' && loseFirstContactResponse) {
              loseFirstContactResponse = false;
              response.statusCode = 503;
              body = {'error': 'temporary failure after commit'};
            }
          }
        }
      }
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(body));
      await response.close();
    });

    final primaryPath = '${directory.path}${Platform.pathSeparator}primary.db';
    final secondaryPath =
        '${directory.path}${Platform.pathSeparator}secondary.db';
    FinanceDatabase open(String path) => FinanceDatabase(
          AuthService(),
          onSessionExpired: () async {},
          databasePath: path,
          encryptionKeyProvider: () async => List<int>.filled(32, 7),
          accountIdProvider: () async => 'directory-test-user',
          onlineProvider: () async => true,
          accessTokenProvider: () async => 'directory-test',
          apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        );
    var primary = open(primaryPath);
    final secondary = open(secondaryPath);
    try {
      final contact = await primary.saveFinancialContact(
        const FinancialContact(
            name: 'Contacto de prueba', note: 'Nota privada'),
      );
      final rule = ClassificationRule(
        recipientId: contact.id!,
        reason: 'Arriendo',
        category: 'Vivienda',
        mode: ClassificationRuleMode.remember,
      );
      await primary.saveClassificationRule(rule);
      await primary.synchronize();
      expect(primary.syncError, isNotNull);
      expect(records, hasLength(2));
      expect(records['contacts/${contact.id}']?['version'], 1);
      await primary.close();
      final retry = await databaseFactory.openDatabase(primaryPath);
      await retry.update('financial_contacts', {'retry_at': 0});
      await retry.close();

      primary = open(primaryPath);
      await primary.synchronize();
      expect(primary.syncError, isNull);
      expect(records['contacts/${contact.id}']?['version'], 1);
      await secondary.synchronize();
      expect((await secondary.financialContacts()).single.note, 'Nota privada');
      expect((await secondary.classificationRules()).single.reason, 'Arriendo');

      await secondary.saveFinancialContact(
        FinancialContact(id: contact.id, name: 'Versión del servidor'),
      );
      await secondary.forgetClassificationRule(rule);
      await secondary.synchronize();
      await primary.saveFinancialContact(
        FinancialContact(id: contact.id, name: 'Versión local'),
      );
      await primary.saveClassificationRule(ClassificationRule(
        recipientId: contact.id!,
        reason: 'ARRIÉNDO',
        category: 'Hogar',
        mode: ClassificationRuleMode.alwaysAsk,
      ));
      await primary.synchronize();
      expect(primary.nextRetryAt, isNull);
      final conflicts = await primary.classificationConflicts();
      expect(conflicts, hasLength(2));
      final ruleConflict =
          conflicts.singleWhere((item) => item.collection == 'rules');
      expect(ruleConflict.remote, isNull);
      await primary.resolveClassificationConflict(ruleConflict,
          keepLocal: false);
      await primary.resolveClassificationConflict(
        conflicts.singleWhere((item) => item.collection == 'contacts'),
        keepLocal: true,
      );
      await primary.synchronize();
      expect(await primary.classificationRules(), isEmpty);
      expect(await primary.classificationConflicts(), isEmpty);
      await secondary.synchronize();
      expect(
          (await secondary.financialContacts()).single.name, 'Versión local');
      await primary.deleteFinancialContact(contact.id!);
      await primary.synchronize();
      await secondary.synchronize();
      expect(await secondary.financialContacts(), isEmpty);
    } finally {
      await primary.close();
      await secondary.close();
      await server.close(force: true);
      await directory.delete(recursive: true);
    }
  });
}
