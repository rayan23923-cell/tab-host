import 'package:azo_clinic/models/pharmacy_customer.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/pharmacy_provider.dart';
import 'package:azo_clinic/screens/pharmacy/customers_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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
  final List<PharmacyCustomer> customers = const [
    PharmacyCustomer(id: 'a', name: 'علي حسن', phone: '07701234567', balance: 25000, creditLimit: 100000),
    PharmacyCustomer(id: 'b', name: 'سارة', balance: 0),
    PharmacyCustomer(id: 'c', name: 'علاء', balance: 150000, creditLimit: 100000),
  ];
  @override
  Future<List<PharmacyCustomer>> fetchCustomers() async => customers;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<({String name, String? customerId})?> open(WidgetTester tester, void Function(Future<({String name, String? customerId})?>) onOpen) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<L10nProvider>.value(value: _FakeL10n()),
        ChangeNotifierProvider<PharmacyProvider>.value(value: _FakePharmacy()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () => onOpen(nameInvoiceDialog(context)), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return null;
  }

  testWidgets('lists debtors with balance and limit; search and pick', (tester) async {
    late Future<({String name, String? customerId})?> result;
    await open(tester, (f) => result = f);

    // Debtors only by default: the settled customer is hidden.
    expect(find.text('علي حسن'), findsOneWidget);
    expect(find.text('علاء'), findsOneWidget);
    expect(find.text('سارة'), findsNothing);
    expect(find.textContaining('عليه'), findsNWidgets(2));
    expect(find.textContaining('الحد'), findsNWidgets(2));
    expect(find.text('تجاوز حد الدين'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'علي');
    await tester.pumpAndSettle();
    expect(find.text('علاء'), findsNothing);
    await tester.tap(find.text('علي حسن'));
    await tester.pumpAndSettle();
    final r = await result;
    expect(r?.name, 'علي حسن');
    expect(r?.customerId, 'a');
  });

  testWidgets('a free-text name is saved unlinked', (tester) async {
    late Future<({String name, String? customerId})?> result;
    await open(tester, (f) => result = f);
    await tester.tap(find.text('الكل'));
    await tester.pumpAndSettle();
    expect(find.text('سارة'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'زبون جديد');
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    final r = await result;
    expect(r?.name, 'زبون جديد');
    expect(r?.customerId, isNull);
  });
}
