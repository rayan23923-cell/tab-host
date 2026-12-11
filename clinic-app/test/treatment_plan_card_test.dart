import 'package:azo_clinic/models/cost.dart';
import 'package:azo_clinic/models/treatment_plan.dart';
import 'package:azo_clinic/widgets/glass_ui.dart';
import 'package:azo_clinic/widgets/treatment_plan_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

String _money(double v) => '${v.round()} IQD';
String _t(String ar, String en) => en;

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

TreatmentPlan _plan({required double total, required List<double> payments}) => TreatmentPlan(
      id: 'p1',
      patientId: 'pt1',
      type: 'Endo',
      toothIds: const ['16'],
      doctorName: 'Sara',
      services: [ServicePerformed(name: 'Root canal', cost: total)],
      totalCost: total,
      notes: 'Second visit next week',
      payments: [for (final a in payments) Payment(amount: a, date: DateTime(2026, 12, 1))],
      date: DateTime(2026, 11, 30),
    );

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  testWidgets('a plan that still owes shows what is left and a working Pay button', (tester) async {
    var paid = 0;
    await tester.pumpWidget(_wrap(TreatmentPlanCard(
      plan: _plan(total: 100000, payments: [40000]),
      money: _money,
      t: _t,
      toothLabel: (id) => id,
      onPay: () => paid++,
      onEdit: () {},
      onPrint: () {},
      onDelete: () {},
    )));
    expect(find.text('Endo'), findsOneWidget);
    expect(find.text('60000 IQD'), findsOneWidget);
    expect(find.text('#16'), findsOneWidget);
    await tester.tap(find.text('Pay'));
    expect(paid, 1);

    // Details open on tap and show services, payments and notes.
    await tester.tap(find.text('Endo'));
    await tester.pumpAndSettle();
    expect(find.text('Root canal'), findsOneWidget);
    expect(find.text('Second visit next week'), findsOneWidget);
  });

  testWidgets('a settled plan shows Paid and its Pay button does nothing', (tester) async {
    var paid = 0;
    await tester.pumpWidget(_wrap(TreatmentPlanCard(
      plan: _plan(total: 50000, payments: [50000]),
      money: _money,
      t: _t,
      toothLabel: (id) => id,
      onPay: () => paid++,
      onEdit: null,
      onPrint: () {},
      onDelete: null,
    )));
    expect(find.text('Paid'), findsWidgets);
    await tester.tap(find.byIcon(Icons.payments_rounded));
    expect(paid, 0);
  });

  testWidgets('a cost line shows what is still owed on it', (tester) async {
    await tester.pumpWidget(_wrap(CostEntryCard(
      cost: Cost(id: 'c1', patientId: 'pt1', serviceName: 'Filling', totalAmount: 30000, paidAmount: 10000, date: DateTime(2026, 12, 2)),
      money: _money,
      t: _t,
      doctorName: 'Sara',
      onTap: () {},
    )));
    expect(find.text('Filling'), findsOneWidget);
    expect(find.text('30000 IQD'), findsOneWidget);
    expect(find.text('Left 20000 IQD'), findsOneWidget);
  });

  testWidgets('the summary shows owed, paid and total', (tester) async {
    await tester.pumpWidget(_wrap(GlassMoneySummary(total: 150000, paid: 90000, money: _money, t: _t, countLine: '2 plans')));
    expect(find.text('60000 IQD'), findsOneWidget);
    expect(find.text('90000 IQD'), findsOneWidget);
    expect(find.text('150000 IQD'), findsOneWidget);
    expect(find.text('60% paid'), findsOneWidget);
  });
}
