import 'dart:convert';
import 'dart:io';

import 'package:azo_clinic/models/clinic_user.dart';
import 'package:azo_clinic/models/pharmacy_supplier.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/providers/pharmacy_provider.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The supplier part of clinic-system's API.
class _Server {
  final suppliers = <String, Map<String, dynamic>>{
    's1': {'id': 's1', 'name': 'مذخر بغداد', 'contactNumber': '0770', 'notes': 'قديم'},
  };
  bool offline = false;

  Future<http.Response> handle(http.Request r) async {
    if (offline) throw const SocketException('network is unreachable');
    final path = r.url.path;
    if (!path.contains('/pharmacy-suppliers')) return http.Response('[]', 200);
    http.Response json(Object o, int status) => http.Response.bytes(utf8.encode(jsonEncode(o)), status, headers: {'content-type': 'application/json; charset=utf-8'});
    if (r.method == 'GET') return json(suppliers.values.toList(), 200);
    final body = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    if (r.method == 'POST') {
      suppliers[body['id'] as String] = body;
      return json(body, 201);
    }
    final id = r.url.pathSegments.last;
    if (!suppliers.containsKey(id)) return json({'success': false, 'error': {'code': 'PHARMACY_SUPPLIER_NOT_FOUND', 'message': 'x'}}, 404);
    return json(suppliers[id] = {...body, 'id': id}, 200);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  late Directory dir;

  setUp(() async {
    server = _Server();
    SharedPreferences.setMockInitialValues({'clinic_system_access_token': 'A', 'clinic_system_refresh_token': 'R'});
    ClinicSystemApiService().resetForTest();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('suppliers');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  Future<void> run(Future<void> Function(PharmacyProvider p) body) => http.runWithClient(() async {
        final p = PharmacyProvider()..updateCurrentUser(ClinicUser(id: 'u', username: 'u', email: 'a@b.c', password: '', defaultRole: UserRole.admin, permissions: const []));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await body(p);
        // Not disposed: its start-up loads may still be running, and would then fail the test.
      }, () => MockClient(server.handle));

  PharmacySupplier edited(String name) => PharmacySupplier(id: 's1', name: name, contactNumber: '0780');

  test('an edit reaches the server, and emptied fields are emptied there', () async {
    await run((p) async {
      await p.updateSupplier(edited('مذخر الكرخ'));
      expect(server.suppliers['s1']!['name'], 'مذخر الكرخ');
      expect(server.suppliers['s1']!['notes'], isNull);
      expect(p.isSupplierPending('s1'), isFalse);
      expect(p.suppliers.single.name, 'مذخر الكرخ');
    });
  });

  test('an edit made offline is not undone by a refresh, and is sent when the server is back', () async {
    await run((p) async {
      server.offline = true;
      await p.updateSupplier(edited('مذخر الكرخ'));
      expect(p.isSupplierPending('s1'), isTrue);
      expect(server.suppliers['s1']!['name'], 'مذخر بغداد');

      server.offline = false;
      await p.refreshLists();
      expect(server.suppliers['s1']!['name'], 'مذخر الكرخ');
      expect(p.suppliers.single.name, 'مذخر الكرخ');
      expect(p.isSupplierPending('s1'), isFalse);
    });
  });

  test('an offline edit survives closing the app', () async {
    await run((p) async {
      server.offline = true;
      await p.updateSupplier(edited('مذخر الكرخ'));
    });
    server.offline = false;
    await run((p) async {
      await p.refreshLists();
      expect(server.suppliers['s1']!['name'], 'مذخر الكرخ');
      expect(p.suppliers.single.name, 'مذخر الكرخ');
    });
  });

  test('a drug edit is thrown back when the server is away, not half saved', () async {
    await run((p) async {
      final drug = p.drugs.first;
      server.offline = true;
      await expectLater(p.saveDrugOnServer(drug.copyWith(sellingPrice: 777)), throwsA(anything));
      expect(p.drugs.firstWhere((d) => d.id == drug.id).sellingPrice, isNot(777));
    });
  });

  test('a supplier added offline is created once', () async {
    await run((p) async {
      server.offline = true;
      await p.addSupplier(PharmacySupplier(id: 's2', name: 'مذخر جديد'));
      server.offline = false;
      await p.refreshLists();
      expect(server.suppliers.keys, ['s1', 's2']);
      expect(p.suppliers.length, 2);
      expect(p.isSupplierPending('s2'), isFalse);
    });
  });
}
