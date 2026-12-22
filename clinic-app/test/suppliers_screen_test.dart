import 'dart:io';

import 'package:azo_clinic/models/pharmacy_accounts.dart';
import 'package:azo_clinic/models/pharmacy_customer.dart';
import 'package:azo_clinic/models/pharmacy_supplier.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/providers/pharmacy_provider.dart';
import 'package:azo_clinic/screens/pharmacy/accounts_screens.dart';
import 'package:azo_clinic/screens/pharmacy/receiving_tab.dart';
import 'package:azo_clinic/screens/pharmacy/suppliers_screen.dart';
import 'package:azo_clinic/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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

class _L10n extends ChangeNotifier implements L10nProvider {
  @override
  bool get isArabic => true;
  @override
  String get currencySymbol => 'د.ع';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Perms extends ChangeNotifier implements PermissionProvider {
  final Set<String> denied;
  _Perms([this.denied = const {}]);
  @override
  bool canAccess(String f) => !denied.contains(f);
  @override
  bool get canModifyData => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Pharmacy extends ChangeNotifier implements PharmacyProvider {
  @override
  final List<PharmacySupplier> suppliers = [
    PharmacySupplier(id: 'a', name: 'مذخر بغداد', contactNumber: '07701234567', address: 'بغداد، شارع السعدون'),
    PharmacySupplier(id: 'b', name: 'مذخر النور', contactNumber: '07809876543', address: 'البصرة'),
    PharmacySupplier(id: 'c', name: 'شركة الشفاء'),
  ];
  @override
  final List<SupplierAccount> supplierAccounts = [const SupplierAccount(supplierId: 'a', name: 'مذخر بغداد', phone: '07701234567', balance: 350000, creditPurchases: 500000, paid: 150000)];
  final updates = <PharmacySupplier>[];
  @override
  Future<void> updateSupplier(PharmacySupplier s) async {
    updates.add(s);
    suppliers[suppliers.indexWhere((x) => x.id == s.id)] = s;
    notifyListeners();
  }

  @override
  bool isSupplierPending(String id) => id == 'b';
  @override
  Future<void> refreshLists() async {}
  @override
  Future<List<SupplierAccount>> fetchSupplierAccounts() async => supplierAccounts;
  @override
  Future<(SupplierAccount, List<CustomerStatementEntry>)> fetchSupplierStatement(String id) async => (supplierAccounts.first, const <CustomerStatementEntry>[]);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUpAll(_loadFonts);

  Future<_Pharmacy> pump(WidgetTester tester, Widget home, {_Perms? perms}) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.8;
    addTearDown(tester.view.reset);
    final p = _Pharmacy();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<L10nProvider>.value(value: _L10n()),
        ChangeNotifierProvider<PermissionProvider>.value(value: perms ?? _Perms()),
        ChangeNotifierProvider<PharmacyProvider>.value(value: p),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        theme: AppTheme.build(AppAccent.blue, Brightness.light),
        home: home,
      ),
    ));
    await tester.pumpAndSettle();
    return p;
  }

  Future<void> shot(String name) async {
    if (Platform.environment['SUP_SCREENSHOT'] == '1') {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }
  }

  testWidgets('edit from the list: save is off until something changes, Arabic digits are accepted', (tester) async {
    final p = await pump(tester, const PharmacySuppliersScreen());
    await shot('suppliers_list');
    await tester.tap(find.text('تعديل').at(0));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد تعديلات'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'الهاتف'), '٠٧٧١١١١٢٢٢٢');
    await tester.pumpAndSettle();
    await shot('supplier_edit');
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();
    expect(p.updates.single.id, 'a');
    expect(p.updates.single.contactNumber, '07711112222');
    expect(p.updates.single.address, 'بغداد، شارع السعدون');
    expect(find.text('تم تحديث بيانات المورد'), findsOneWidget);
    expect(find.text('07711112222'), findsOneWidget);
  });

  testWidgets('closing with unsaved changes asks first', (tester) async {
    final p = await pump(tester, const PharmacySuppliersScreen());
    await tester.tap(find.text('تعديل').at(0));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'العنوان'), 'الكرادة');
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20)); // outside the sheet
    await tester.pumpAndSettle();
    await tester.tap(find.text('متابعة التعديل'));
    await tester.pumpAndSettle();
    expect(find.text('الكرادة'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('خروج بدون حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('حفظ التعديلات'), findsNothing);
    expect(p.updates, isEmpty);
  });

  testWidgets('search by name, address and phone', (tester) async {
    await pump(tester, const PharmacySuppliersScreen());
    for (final q in ['النور', 'البصرة', '٠٧٨٠٩']) {
      await tester.enterText(find.byType(TextField), q);
      await tester.pumpAndSettle();
      expect(find.text('مذخر النور'), findsOneWidget, reason: q);
      expect(find.text('مذخر بغداد'), findsNothing, reason: q);
    }
  });

  testWidgets('deleting a supplier who is owed money says so', (tester) async {
    await pump(tester, const PharmacySuppliersScreen());
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('له مبلغ مستحق'), findsOneWidget);
  });

  testWidgets('the account statement edits the same supplier and shows the new name', (tester) async {
    final p = await pump(tester, const SupplierStatementScreen(supplierId: 'a', name: 'مذخر بغداد'));
    await tester.tap(find.byTooltip('تعديل البيانات'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'اسم المورد / المذخر'), 'مذخر الكرخ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();
    expect(p.updates.single.name, 'مذخر الكرخ');
    expect(find.text('مذخر الكرخ'), findsOneWidget);
    await shot('supplier_statement');
  });

  testWidgets('the accounts list fits its edit button; no button without permission', (tester) async {
    await pump(tester, const SupplierAccountsScreen());
    expect(find.byTooltip('تعديل البيانات'), findsOneWidget);
    await shot('supplier_accounts');
    await pump(tester, const SupplierAccountsScreen(), perms: _Perms({'pharmacy_tabs_suppliers'}));
    expect(find.byTooltip('تعديل البيانات'), findsNothing);
  });

  testWidgets('the receiving screen edits the chosen supplier', (tester) async {
    final p = await pump(tester, const ReceivingTab());
    expect(find.byTooltip('إضافة مورد'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مذخر النور').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تعديل المورد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'اسم المورد / المذخر'), 'مذخر الأنوار');
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();
    expect(p.updates.single.id, 'b');
    expect(find.text('مذخر الأنوار'), findsOneWidget);
    await shot('receiving');
  });
}
