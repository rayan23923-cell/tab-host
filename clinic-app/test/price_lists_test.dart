import 'package:azo_clinic/models/clinic_user.dart';
import 'package:azo_clinic/models/cost.dart';
import 'package:azo_clinic/models/service_item.dart';
import 'package:azo_clinic/models/treatment_plan.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:azo_clinic/services/doctor_share_store.dart';
import 'package:azo_clinic/services/service_catalog_store.dart';
import 'package:azo_clinic/widgets/treatment_entry_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The clinic's shared settings table, in memory. [online] false makes every call fail.
class _FakeApi implements ClinicSystemApiService {
  final Map<String, String> settings = {};
  bool online = true;
  int saves = 0;

  /// Keys this server drops, like an older server that did not keep the services list.
  final Set<String> refused = {};

  @override
  Future<Map<String, String>> pharmacySettings(String clinicId) async {
    if (!online) throw Exception('offline');
    return Map.of(settings);
  }

  @override
  Future<Map<String, String>> savePharmacySettings({required String clinicId, required Map<String, String?> values}) async {
    if (!online) throw Exception('offline');
    saves++;
    values.forEach((k, v) {
      if (refused.contains(k)) return;
      v == null || v.isEmpty ? settings.remove(k) : settings[k] = v;
    });
    return Map.of(settings);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
const _doctors = [DoctorOption(id: 'u1', name: 'Dr Sara'), DoctorOption(id: 'u2', name: 'Dr Ali')];

Future<void> _open(WidgetTester tester, Future<void> Function(BuildContext) open) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(child: ElevatedButton(onPressed: () => open(context), child: const Text('open'))),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ServiceCatalogStore', () {
    test('a saved service with the same name replaces the old one, sorted by name', () {
      var list = <ServiceItem>[];
      list = ServiceCatalogStore.upserted(list, ServiceItem(id: 'a', name: 'Scaling', cost: 25000));
      list = ServiceCatalogStore.upserted(list, ServiceItem(id: 'b', name: 'Crown', cost: 150000));
      list = ServiceCatalogStore.upserted(list, ServiceItem(id: 'c', name: 'scaling ', cost: 30000));
      expect(list.map((s) => '${s.name}:${s.cost.round()}'), ['Crown:150000', 'scaling :30000']);
      final back = ServiceCatalogStore.parse(ServiceCatalogStore.encode(list));
      expect(back.map((s) => s.id), ['b', 'c']);
      expect(ServiceCatalogStore.parse('not json'), isEmpty);
    });

    test('first load moves the services saved on this device to the server', () async {
      final api = _FakeApi();
      final store = ServiceCatalogStore(api: api);
      await store.load('c1', legacy: [ServiceItem(id: 'x', name: 'Filling', cost: 40000, expense: 5000)]);
      expect(store.items.single.name, 'Filling');
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).single.expense, 5000);

      // Another device sees the server's list, not its own old one.
      final other = ServiceCatalogStore(api: api);
      SharedPreferences.setMockInitialValues({});
      await other.load('c1', legacy: [ServiceItem(id: 'y', name: 'Old', cost: 1)]);
      expect(other.items.map((s) => s.name), ['Filling']);
    });

    test('a change made offline is kept and sent at the next load', () async {
      final api = _FakeApi()..online = false;
      final store = ServiceCatalogStore(api: api);
      await store.load('c1');
      await store.save('c1', ServiceItem.create(name: 'Whitening', cost: 90000));
      expect(store.items.single.name, 'Whitening');
      expect(store.savedOnServer, isFalse);
      expect(api.settings, isEmpty);

      api.online = true;
      final again = ServiceCatalogStore(api: api);
      await again.load('c1');
      expect(again.items.single.name, 'Whitening');
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).single.cost, 90000);
      expect(again.savedOnServer, isTrue);
    });

    test('saving starts from the server list, so another device\'s change stays', () async {
      final api = _FakeApi();
      final a = ServiceCatalogStore(api: api);
      await a.load('c1');
      api.settings[ServiceCatalogStore.key] = ServiceCatalogStore.encode([ServiceItem(id: 'z', name: 'Implant', cost: 500000)]);
      await a.save('c1', ServiceItem.create(name: 'Crown', cost: 150000));
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).map((s) => s.name), ['Crown', 'Implant']);
      await a.remove('c1', 'z');
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).map((s) => s.name), ['Crown']);
    });
  });

  group('kept on the server', () {
    test('an older server that drops the list is noticed, and the list is sent once it is updated', () async {
      final api = _FakeApi()..refused.add(ServiceCatalogStore.key);
      final store = ServiceCatalogStore(api: api);
      await store.load('c1');
      await store.save('c1', ServiceItem.create(name: 'Filling', cost: 5000));
      expect(store.savedOnServer, isFalse);
      expect(store.serverDropsList, isTrue);
      expect(api.settings, isEmpty);

      api.refused.clear();
      final again = ServiceCatalogStore(api: api);
      await again.load('c1');
      expect(again.savedOnServer, isTrue);
      expect(again.serverDropsList, isFalse);
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).single.name, 'Filling');
    });

    test('a list only on this device is sent when the server has none', () async {
      SharedPreferences.setMockInitialValues({
        'dental_services_c1': ServiceCatalogStore.encode([ServiceItem(id: 'a', name: 'Crown', cost: 150000)]),
      });
      final api = _FakeApi();
      await ServiceCatalogStore(api: api).load('c1');
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).single.name, 'Crown');
    });

    test('a share the server refuses stays waiting on this device', () async {
      final api = _FakeApi()..refused.add('doctor_pct_u1');
      final shares = DoctorShareStore(api: api);
      await shares.load('c1');
      await shares.setPercent('c1', 'u1', 30);
      expect(shares.savedOnServer, isFalse);
      api.refused.clear();
      final again = DoctorShareStore(api: api);
      await again.load('c1');
      expect(api.settings['doctor_pct_u1'], '30');
      expect(again.savedOnServer, isTrue);
    });
  });

  group('each doctor once', () {
    ClinicUser user(String id, String name, {UserRole role = UserRole.doctor, String password = ''}) =>
        ClinicUser(id: id, username: name, email: '$id@x', password: password, defaultRole: role, permissions: const []);

    test('the same account with a device id and a server id is kept once, as the server one', () {
      final users = [
        user('1702', 'admin', role: UserRole.admin, password: 'pw'),
        user('uuid-a', 'admin', role: UserRole.admin),
        user('uuid-h', 'hkok'),
        user('1703', 'HKOK '),
        user('uuid-s', 'samer'),
      ];
      final kept = PermissionProvider.collapseDuplicateUsers(users, serverIds: {'uuid-a', 'uuid-h', 'uuid-s'});
      expect(kept.map((u) => u.id), ['uuid-a', 'uuid-h', 'uuid-s']);
      expect(kept.first.password, 'pw');
    });

    test('doctor chips show each name once', () {
      final options = doctorOptionsFromUsers([
        user('a', 'admin', role: UserRole.admin),
        user('h1', 'hkok'),
        user('h2', 'hkok'),
        user('t', 'test'),
        user('t', 'test'),
        user('s', 'samer'),
      ]);
      expect(options.map((d) => d.name), ['hkok', 'test', 'samer']);
    });
  });

  group('treatment windows with saved lists', () {
    late _FakeApi api;
    late PriceLists lists;

    Future<void> setUpLists() async {
      api = _FakeApi();
      api.settings['doctor_pct_u2'] = '40';
      api.settings[ServiceCatalogStore.key] = ServiceCatalogStore.encode([ServiceItem(id: 's1', name: 'Scaling', cost: 25000, expense: 2000)]);
      final services = ServiceCatalogStore(api: api);
      final shares = DoctorShareStore(api: api);
      await services.load('c1');
      await shares.load('c1');
      lists = PriceLists(services: services, shares: shares, clinicId: 'c1');
    }

    testWidgets('new treatment: saved price, fixed share, fix a new share, save a typed service', (tester) async {
      await tester.runAsync(setUpLists);
      TreatmentPlan? saved;
      await _open(tester, (ctx) async {
        saved = await showTreatmentPlanSheet(
          ctx,
          patientId: 'p1',
          arabic: false,
          currency: 'IQD',
          catalog: const [],
          doctors: _doctors,
          doctorPercent: (_) => 0,
          toothLabel: (id) => id,
          lists: lists,
        );
      });

      expect(find.byKey(const ValueKey('open-doctor-shares')), findsOneWidget);
      await tester.tap(find.text('Dr Ali'));
      await tester.pump();
      expect(find.text('40%'), findsOneWidget);
      expect(find.text("This doctor's fixed share"), findsOneWidget);

      // A different share for Dr Sara, made her fixed share from the window.
      await tester.tap(find.text('Dr Sara'));
      await tester.pump();
      expect(find.text('0%'), findsOneWidget);
      for (var i = 0; i < 6; i++) {
        // Each step reads the share shown, so let the window rebuild between taps.
        await tester.tap(find.byIcon(Icons.add_rounded).first);
        await tester.pump();
      }
      expect(find.text('30%'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fix-doctor-percent')));
      await tester.pumpAndSettle();
      expect(lists.shares.percentFor('u1'), 30);
      expect(api.settings['doctor_pct_u1'], '30');

      // The saved service is one tap with its price.
      await tester.scrollUntilVisible(find.text('Scaling  25,000'), 300, scrollable: _list);
      await tester.tap(find.text('Scaling  25,000'));
      await tester.pump();

      // A typed service can be saved to the list from the services added.
      await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Price'), 300, scrollable: _list);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Service'), 'Veneer');
      await tester.enterText(find.widgetWithText(TextField, 'Price'), '200000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.scrollUntilVisible(find.byTooltip('Save to saved services'), 300, scrollable: _list);
      expect(find.byTooltip('Save to saved services'), findsOneWidget); // not for Scaling, already saved
      await tester.tap(find.byTooltip('Save to saved services'));
      await tester.pumpAndSettle();
      expect(find.text('New saved service'), findsOneWidget);
      await tester.tap(find.text('Save to the list'));
      await tester.pumpAndSettle();
      expect(lists.services.byName('Veneer')?.cost, 200000);
      expect(ServiceCatalogStore.parse(api.settings[ServiceCatalogStore.key]).map((s) => s.name), ['Scaling', 'Veneer']);

      await tester.tap(find.text('Save treatment'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!.services.map((s) => s.name), ['Scaling', 'Veneer']);
      expect(saved!.services.first.expense, 2000);
      expect(saved!.services.every((s) => s.doctorPercentage == 30), isTrue);
    });

    testWidgets('saved services list: add and change a price', (tester) async {
      await tester.runAsync(setUpLists);
      await _open(tester, (ctx) => showServiceCatalogSheet(ctx, lists: lists, arabic: false, currency: 'IQD'));
      expect(find.text('Scaling'), findsOneWidget);
      expect(find.text('25,000 IQD'), findsOneWidget);

      await tester.tap(find.text('Scaling'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('catalog-price')), '30000');
      await tester.tap(find.text('Save to the list'));
      await tester.pumpAndSettle();
      expect(find.text('30,000 IQD'), findsOneWidget);

      await tester.tap(find.text('Add a service'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('catalog-name')), 'Crown');
      await tester.enterText(find.byKey(const ValueKey('catalog-price')), '150000');
      await tester.pump();
      await tester.tap(find.text('Save to the list'));
      await tester.pumpAndSettle();
      expect(lists.services.items.map((s) => '${s.name}:${s.cost.round()}'), ['Crown:150000', 'Scaling:30000']);
    });

    testWidgets('doctors\' shares window saves each changed share', (tester) async {
      await tester.runAsync(setUpLists);
      await _open(tester, (ctx) => showDoctorSharesSheet(ctx, lists: lists, doctors: _doctors, arabic: false));
      expect(find.text('40%'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add_rounded).first); // Dr Sara 0 -> 5
      await tester.tap(find.byIcon(Icons.remove_rounded).last); // Dr Ali 40 -> 35
      await tester.pump();
      await tester.tap(find.text('Save shares'));
      await tester.pumpAndSettle();
      expect(lists.shares.percentFor('u1'), 5);
      expect(lists.shares.percentFor('u2'), 35);
      expect(api.settings['doctor_pct_u2'], '35');
    });

    testWidgets('doctors\' shares page: everyone can see the shares, only an admin changes them', (tester) async {
      final api = _FakeApi()..settings.addAll({'doctor_pct_u1': '35', 'doctor_pct_u2': '40'});
      final shares = DoctorShareStore(api: api);
      await shares.load('c1');
      final lists = PriceLists(services: ServiceCatalogStore(api: api), shares: shares, clinicId: 'c1', canEditPercents: false);
      await tester.pumpWidget(MaterialApp(
        home: DoctorSharesSheet(asPage: true, lists: lists, arabic: false, doctors: const [..._doctors, DoctorOption(id: 'u1', name: 'Dr Sara')]),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Dr Sara'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('Only an admin can change the shares.'), findsOneWidget);
      expect(find.text('Save shares'), findsNothing);
      expect(find.byKey(const ValueKey('not-on-server')), findsNothing);
    });

    testWidgets('services page warns when the server does not keep the list', (tester) async {
      final api = _FakeApi()..refused.add(ServiceCatalogStore.key);
      final store = ServiceCatalogStore(api: api);
      await store.load('c1');
      await store.save('c1', ServiceItem.create(name: 'Filling', cost: 5000));
      var opened = false;
      await tester.pumpWidget(MaterialApp(
        home: ServiceCatalogSheet(
          asPage: true,
          arabic: false,
          currency: 'IQD',
          lists: PriceLists(services: store, shares: DoctorShareStore(api: api), clinicId: 'c1'),
          onOpenShares: () => opened = true,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Update the server app'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-doctor-shares')));
      expect(opened, isTrue);
    });

    testWidgets('add service: a saved service fills its price, a new one can be saved', (tester) async {
      await tester.runAsync(setUpLists);
      Cost? saved;
      await _open(tester, (ctx) async {
        saved = await showAddCostSheet(
          ctx,
          patientId: 'p1',
          arabic: false,
          currency: 'IQD',
          catalog: const [],
          doctors: _doctors,
          doctorPercent: (_) => 0,
          lists: lists,
        );
      });
      await tester.tap(find.text('Scaling  25,000'));
      await tester.pump();
      expect(find.byKey(const ValueKey('save-typed-service')), findsNothing);

      await tester.enterText(find.widgetWithText(TextField, 'Service name'), 'Night guard');
      await tester.pump();
      expect(find.byKey(const ValueKey('save-typed-service')), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Dr Ali'), 300, scrollable: _list);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dr Ali'));
      await tester.pump();
      expect(find.text("Doctor's share (40%)"), findsOneWidget);
      await tester.tap(find.text('Save service'));
      await tester.pumpAndSettle();
      expect(saved?.serviceName, 'Night guard');
      expect(saved?.totalAmount, 25000);
      expect(saved?.doctorId, 'u2');
    });
  });
}
