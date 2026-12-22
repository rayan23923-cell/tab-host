import 'dart:io';

import 'package:azo_clinic/models/pharmacy_accounts.dart';
import 'package:azo_clinic/models/pharmacy_batch.dart';
import 'package:azo_clinic/models/pharmacy_customer.dart';
import 'package:azo_clinic/models/pharmacy_drug.dart';
import 'package:azo_clinic/models/pharmacy_supplier.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/providers/pharmacy_provider.dart';
import 'package:azo_clinic/screens/pharmacy/accounts_screens.dart';
import 'package:azo_clinic/screens/pharmacy/receiving_tab.dart';
import 'package:azo_clinic/screens/pharmacy/supplier_drugs_screen.dart';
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
  @override
  final List<PharmacyDrug> drugs = [
    PharmacyDrug(id: 'd1', name: 'Amoxicillin 500mg', genericName: 'Amoxicillin', category: 'Antibiotic', formCategory: 'Capsule', quantity: 24, unitsPerPack: 2, unitName: 'شريط', purchasePrice: 3000, sellingPrice: 4000, supplierId: 'a'),
    // Linked to another supplier now, but once received from supplier a.
    PharmacyDrug(id: 'd2', name: 'Panadol Extra', category: 'Analgesic', formCategory: 'Tablet', quantity: 10, purchasePrice: 1500, sellingPrice: 2000, supplierId: 'b'),
    PharmacyDrug(id: 'd3', name: 'Zinc', category: 'Other', formCategory: 'Tablet', sellingPrice: 1000, supplierId: 'b'),
  ];
  final drugSaves = <PharmacyDrug>[];
  final batchCosts = <String, double?>{};
  Object? failWith;
  @override
  Future<void> syncDrugsRemote() async {}
  @override
  Future<List<PharmacyBatch>> fetchBatches(String? drugId, {bool includeEmpty = false}) async => [
        PharmacyBatch(id: 'old', drugId: 'd1', quantity: 4, initialQuantity: 10, purchasePrice: 2800, supplierId: 'a', receivedAt: DateTime(2026, 1, 1)),
        PharmacyBatch(id: 'new', drugId: 'd1', quantity: 20, initialQuantity: 20, purchasePrice: 3000, supplierId: 'a', receivedAt: DateTime(2026, 5, 1)),
        PharmacyBatch(id: 'gone', drugId: 'd2', quantity: 0, initialQuantity: 5, purchasePrice: 1400, supplierId: 'a', receivedAt: DateTime(2026, 2, 1)),
      ];
  @override
  Future<void> saveDrugOnServer(PharmacyDrug d) async {
    if (failWith != null) throw failWith!;
    drugSaves.add(d);
    drugs[drugs.indexWhere((x) => x.id == d.id)] = d;
    notifyListeners();
  }

  @override
  Future<void> updateBatch(PharmacyBatch b, {String? batchNumber, DateTime? expiryDate, double? purchasePrice}) async => batchCosts[b.id] = purchasePrice;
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

  testWidgets("a supplier's drugs: opened from its card, prices edited with the newest delivery's cost", (tester) async {
    final p = await pump(tester, const PharmacySuppliersScreen());
    await tester.tap(find.text('الأدوية').first);
    await tester.pumpAndSettle();
    expect(find.text('Amoxicillin 500mg'), findsOneWidget);
    expect(find.text('Panadol Extra'), findsOneWidget); // received from it before
    expect(find.text('Zinc'), findsNothing);
    await shot('supplier_drugs');

    await tester.tap(find.text('تعديل الأسعار').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'سعر شراء العلبة'), '٣٢٠٠');
    await tester.tap(find.text('+25%'));
    await tester.pumpAndSettle();
    await shot('supplier_drug_prices');
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();
    expect(p.drugSaves.single.purchasePrice, 3200);
    expect(p.drugSaves.single.sellingPrice, 4000);
    expect(p.drugSaves.single.quantity, 24);
    expect(p.drugSaves.single.supplierId, 'a');
    expect(p.batchCosts, {'new': 3200});
  });

  testWidgets('a price the server did not take keeps the sheet open', (tester) async {
    final p = await pump(tester, const SupplierDrugsScreen(supplierId: 'a', name: 'مذخر بغداد'));
    p.failWith = const SocketException('network is unreachable');
    await tester.tap(find.text('تعديل الأسعار').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();
    expect(find.text('حفظ التعديلات'), findsOneWidget);
    expect(find.textContaining('تعذر الوصول للسيرفر'), findsOneWidget);
    expect(p.batchCosts, isEmpty);
  });

  testWidgets('adding a drug of another supplier asks before moving it', (tester) async {
    final p = await pump(tester, const SupplierDrugsScreen(supplierId: 'a', name: 'مذخر بغداد'));
    await tester.tap(find.text('إضافة دواء للمورد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zinc'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مرتبط بالمورد "مذخر النور"'), findsOneWidget);
    await tester.tap(find.text('نقل'));
    await tester.pumpAndSettle();
    expect(p.drugSaves.single.id, 'd3');
    expect(p.drugSaves.single.supplierId, 'a');
    expect(find.text('Zinc'), findsOneWidget);
  });
}
