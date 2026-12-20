import 'package:azo_clinic/models/pharmacy_batch.dart';
import 'package:azo_clinic/models/pharmacy_drug.dart';
import 'package:azo_clinic/models/pharmacy_supplier.dart';
import 'package:azo_clinic/models/pharmacy_transaction.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/pharmacy_provider.dart';
import 'package:azo_clinic/screens/pharmacy/invoice_paste_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeL10n extends ChangeNotifier implements L10nProvider {
  @override
  bool get isArabic => true;
  @override
  String get currencySymbol => 'د.ع';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePharmacy extends ChangeNotifier implements PharmacyProvider {
  @override
  final List<PharmacyDrug> drugs = [
    PharmacyDrug(id: 'razine', name: 'Razine 500mg 30tab', category: 'Other', formCategory: 'Tablet', quantity: 3, purchasePrice: 12000, sellingPrice: 15000),
  ];
  @override
  final List<PharmacySupplier> suppliers = [];
  @override
  List<PharmacyTransaction> get transactions => const [];
  final added = <PharmacyDrug>[];
  final updated = <PharmacyDrug>[];
  List<ReceiveLineDraft>? received;
  String? receivedSupplier;
  String? receivedInvoice;
  String? receivedPayment;

  @override
  Future<void> refreshLists() async {}
  @override
  Future<PharmacySupplier> addSupplier(PharmacySupplier s) async {
    suppliers.add(s);
    return s;
  }

  @override
  Future<void> addDrug(PharmacyDrug d) async {
    added.add(d);
    drugs.add(d);
  }

  @override
  Future<void> updateDrug(PharmacyDrug d) async {
    updated.add(d);
  }

  @override
  Future<void> receive(List<ReceiveLineDraft> lines, {String? supplierId, String? invoiceNumber, String paymentMethod = 'cash', DateTime? date}) async {
    received = lines;
    receivedSupplier = supplierId;
    receivedInvoice = invoiceNumber;
    receivedPayment = paymentMethod;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _json = '''```json
{"supplier": "مذخر أدوية الشفاء", "invoiceNumber": "S100570", "invoiceDate": "2026-11-24", "invoiceTotal": 181198,
 "items": [
  {"name": "ForTuss Syrup 180g", "form": "Syrup", "expiry": "2029-03-01", "quantity": 4, "bonus": 0, "price": 8450, "total": 33800},
  {"name": "ForTuss Syrup 180g", "form": "Syrup", "expiry": "2029-05-01", "quantity": 16, "bonus": 4, "price": 8450, "total": 135200},
  {"name": "RAZINE 500mg 30tab", "form": "tab", "expiry": "01/12/2028", "quantity": 1, "price": "12,198", "total": "12,198"}
 ]}
```''';

void main() {
  testWidgets('paste, preview, save: supplier and missing drug added, existing matched', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pharmacy = _FakePharmacy();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<L10nProvider>.value(value: _FakeL10n()),
        ChangeNotifierProvider<PharmacyProvider>.value(value: pharmacy),
      ],
      child: const MaterialApp(home: InvoicePasteScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('نسخ التعليمات'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, _json);
    await tester.pump();
    await tester.tap(find.text('قراءة القائمة'));
    await tester.pumpAndSettle();

    expect(find.text('3 سطر: 1 موجود، 2 جديد'), findsOneWidget);
    expect(find.text('موجود: Razine 500mg 30tab'), findsOneWidget);
    expect(find.textContaining('مورد جديد: مذخر أدوية الشفاء'), findsOneWidget);

    await tester.tap(find.text('حفظ الاستلام (3 سطر)'));
    await tester.pumpAndSettle();

    expect(pharmacy.suppliers.single.name, 'مذخر أدوية الشفاء');
    // The two ForTuss lines share one new drug.
    expect(pharmacy.added, hasLength(1));
    expect(pharmacy.added.single.formCategory, 'Syrup');
    expect(pharmacy.added.single.sellingPrice, 10563); // 8450 + 25%
    final lines = pharmacy.received!;
    expect(lines, hasLength(3));
    expect(lines[0].drugId, lines[1].drugId);
    expect(lines[1].packs, 20);
    expect(lines[1].purchasePrice, 6760);
    expect(lines[2].drugId, 'razine');
    expect(lines[2].sellingPrice, isNull);
    expect(lines[2].expiryDate, DateTime(2028, 12, 1));
    expect(pharmacy.receivedSupplier, pharmacy.suppliers.single.id);
    expect(pharmacy.receivedInvoice, 'S100570');
    expect(pharmacy.receivedPayment, 'credit');
  });

  testWidgets('barcode and prices are typed on each line and saved', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pharmacy = _FakePharmacy();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<L10nProvider>.value(value: _FakeL10n()),
        ChangeNotifierProvider<PharmacyProvider>.value(value: pharmacy),
      ],
      child: const MaterialApp(home: InvoicePasteScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, _json);
    await tester.pump();
    await tester.tap(find.text('قراءة القائمة'));
    await tester.pumpAndSettle();

    TextField field(String label, int i) =>
        tester.widgetList<TextField>(find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label)).elementAt(i);
    Finder fieldFinder(String label, int i) => find.byWidget(field(label, i));

    // Existing drug shows its own selling price; new lines show invoice price + margin.
    expect(field('سعر البيع (علبة)', 2).controller!.text, '15000');
    expect(field('سعر البيع (علبة)', 0).controller!.text, '10563');

    // New line: barcode, corrected purchase price; selling price follows the margin.
    await tester.enterText(fieldFinder('الباركود', 0), '6251234567890');
    await tester.enterText(fieldFinder('سعر الشراء (علبة)', 0), '8000');
    await tester.pump();
    expect(field('سعر البيع (علبة)', 0).controller!.text, '10000');
    // Existing drug: new barcode and new selling price.
    await tester.enterText(fieldFinder('الباركود', 2), '6259876543210');
    await tester.enterText(fieldFinder('سعر البيع (علبة)', 2), '16000');
    await tester.pump();
    // Strips per pack: typed on the new line, stepped with + on the existing drug.
    await tester.enterText(fieldFinder('عدد الأشرطة في العلبة', 0), '10');
    await tester.pump();
    final plus = find.descendant(of: fieldFinder('عدد الأشرطة في العلبة', 2), matching: find.byIcon(Icons.add_circle_outline));
    await tester.tap(plus);
    await tester.tap(plus);
    await tester.pump();
    expect(find.text('سيتغير عدد الأشرطة لهذا الدواء من 1 إلى 3'), findsOneWidget);
    // Strip price: worked out from the pack price, then typed.
    expect(field('سعر بيع الشريط', 0).controller!.text, '1000');
    expect(field('سعر بيع الشريط', 1).controller!.text, '5333');
    await tester.enterText(fieldFinder('سعر بيع الشريط', 0), '1200');
    await tester.enterText(fieldFinder('سعر بيع الشريط', 1), '6000');
    await tester.pump();
    expect(find.text('السعر الحالي 15,000 د.ع، سيُحدَّث'), findsOneWidget);

    await tester.tap(find.text('حفظ الاستلام (3 سطر)'));
    await tester.pumpAndSettle();

    expect(pharmacy.added.first.barcode, '6251234567890');
    expect(pharmacy.added.first.sellingPrice, 10000);
    expect(pharmacy.received![0].purchasePrice, 8000);
    expect(pharmacy.updated.single.barcode, '6259876543210');
    expect(pharmacy.updated.single.unitsPerPack, 3);
    expect(pharmacy.added.first.unitsPerPack, 10);
    expect(pharmacy.added.first.unitPrice, 1200);
    expect(pharmacy.updated.single.unitPrice, 6000);
    expect(pharmacy.received![2].sellingPrice, 16000);
  });
}
