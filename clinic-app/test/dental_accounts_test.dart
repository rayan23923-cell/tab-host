import 'dart:io';

import 'package:azo_clinic/models/clinic_user.dart';
import 'package:azo_clinic/models/cost.dart';
import 'package:azo_clinic/models/patient.dart';
import 'package:azo_clinic/providers/cost_provider.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/patient_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/screens/dental_accounts_screen.dart';
import 'package:azo_clinic/services/doctor_share_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader('Cairo')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Cairo-Regular.ttf').readAsBytesSync())))
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Cairo-Bold.ttf').readAsBytesSync())));
  await loader.load();
  final icons = File('/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
}

class _Costs extends ChangeNotifier implements CostProvider {
  final List<Cost> list;
  _Costs(this.list);
  @override
  List<Cost> get costs => list;
  @override
  String get currency => 'د.ع';
  @override
  Future<void> updateCost(Cost c) async {
    final i = list.indexWhere((x) => x.id == c.id);
    list[i] = c;
    notifyListeners();
  }

  @override
  Future<void> fetchInitialCosts() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Patients extends ChangeNotifier implements PatientProvider {
  final Map<String, Patient> byId;
  _Patients(this.byId);
  @override
  Patient? getPatientById(String id) => byId[id];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Perms extends ChangeNotifier implements PermissionProvider {
  @override
  final List<ClinicUser> users;
  @override
  final ClinicUser currentUser;
  _Perms(this.users, this.currentUser);
  @override
  bool canAccess(String f) => true;
  @override
  bool get canModifyData => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _L10n extends ChangeNotifier implements L10nProvider {
  @override
  bool get isArabic => true;
  @override
  String translate(String key, {Map<String, dynamic>? arguments}) => key;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

ClinicUser _user(String id, String name, UserRole role) =>
    ClinicUser(id: id, username: name, email: '$id@x', password: '', defaultRole: role, permissions: const [], clinicId: 'c1');

Patient _patient(String id, String name, String phone) =>
    Patient(id: id, name: name, age: '30', sex: 'M', phone: phone, createdAt: DateTime(2026, 1, 1));

void main() {
  test('reads doctor percentages out of the clinic settings', () {
    expect(DoctorShareStore.parse({'usd_rate': '1500', 'doctor_pct_u1': '40', 'doctor_pct_u2': '150', 'doctor_pct_': '9'}),
        {'u1': 40.0, 'u2': 100.0});
  });

  testWidgets('debtors list, payment goes to the oldest service, doctor shares add up', (tester) async {
    SharedPreferences.setMockInitialValues({'doctor_share_percents_c1': '{"d1":40,"d2":30}'});
    await _loadFonts();
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final costs = _Costs([
      Cost(id: 'a', patientId: 'p1', serviceName: 'حشوة ضوئية', totalAmount: 50000, paidAmount: 20000, date: now.subtract(const Duration(days: 40)), doctorId: 'd1'),
      Cost(id: 'b', patientId: 'p1', serviceName: 'تنظيف', totalAmount: 25000, paidAmount: 0, date: now, doctorId: 'd1'),
      Cost(id: 'c', patientId: 'p2', serviceName: 'علاج عصب', totalAmount: 150000, paidAmount: 100000, date: now, doctorId: 'd2'),
      Cost(id: 'd', patientId: 'p3', serviceName: 'قلع', totalAmount: 20000, paidAmount: 20000, date: now, doctorId: 'd2'),
      Cost(id: 'e', patientId: 'p4', serviceName: 'تاج زركون', totalAmount: 300000, paidAmount: 75000, date: now.subtract(const Duration(days: 75)), doctorId: 'd1'),
    ]);
    final patients = _Patients({
      'p1': _patient('p1', 'علي حسين', '07701234567'),
      'p2': _patient('p2', 'زينب كاظم', '07809876543'),
      'p3': _patient('p3', 'محمد جاسم', '07501112222'),
      'p4': _patient('p4', 'حسن عبد الله', '07712223333'),
    });
    final admin = _user('admin', 'المدير', UserRole.admin);
    final perms = _Perms([admin, _user('d1', 'د. أحمد الربيعي', UserRole.dentist), _user('d2', 'د. سارة العبيدي', UserRole.dentist)], admin);

    Widget app(int tab) => MultiProvider(
          providers: [
            ChangeNotifierProvider<CostProvider>.value(value: costs),
            ChangeNotifierProvider<PatientProvider>.value(value: patients),
            ChangeNotifierProvider<PermissionProvider>.value(value: perms),
            ChangeNotifierProvider<L10nProvider>.value(value: _L10n()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
            theme: ThemeData(fontFamily: 'Cairo', colorSchemeSeed: const Color(0xFF0F766E)),
            home: DentalAccountsScreen(key: ValueKey(tab), initialTab: tab),
          ),
        );

    await tester.pumpWidget(app(0));
    await tester.pumpAndSettle();
    expect(find.text('علي حسين'), findsOneWidget);
    expect(find.text('زينب كاظم'), findsOneWidget);
    expect(find.text('محمد جاسم'), findsNothing); // paid in full
    if (Platform.environment['DA_SCREENSHOT'] == '1') {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/dental_debtors.png'));
    }

    // Pay 40,000 for Ali: 30,000 closes the older filling, 10,000 goes to the cleaning.
    await tester.tap(find.text('تسديد').at(1)); // second card = Ali (sorted by amount owed)
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '40000');
    await tester.tap(find.text('تأكيد التسديد'));
    await tester.pumpAndSettle();
    expect(costs.list.firstWhere((c) => c.id == 'a').paidAmount, 50000);
    expect(costs.list.firstWhere((c) => c.id == 'b').paidAmount, 10000);

    await tester.pumpWidget(app(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الكل'));
    await tester.pumpAndSettle();
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    if (Platform.environment['DA_SCREENSHOT'] == '1') {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/dental_doctor_shares.png'));
    }
  });
}
