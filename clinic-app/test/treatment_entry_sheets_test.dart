import 'package:azo_clinic/models/cost.dart';
import 'package:azo_clinic/models/service_item.dart';
import 'package:azo_clinic/models/treatment_plan.dart';
import 'package:azo_clinic/widgets/tooth_selection_chart.dart';
import 'package:azo_clinic/widgets/treatment_entry_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final _list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
const _doctors = [DoctorOption(id: 'u1', name: 'Dr Sara'), DoctorOption(id: 'u2', name: 'Dr Ali')];
final _catalog = [ServiceItem(id: 's1', name: 'Scaling', cost: 25000, expense: 0, doctorPercentage: 0, clinicId: 'c')];

Future<T?> _open<T>(WidgetTester tester, Future<T?> Function(BuildContext) open) async {
  T? result;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(onPressed: () async => result = await open(context), child: const Text('open')),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  test('number formatter groups thousands', () {
    final f = GroupedNumberFormatter();
    expect(f.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '1250000')).text, '1,250,000');
    expect(parseAmount('1,250,000'), 1250000);
  });

  testWidgets('new treatment: pick type, doctor with share, service and payment', (tester) async {
    TreatmentPlan? saved;
    await _open<void>(tester, (ctx) async {
      saved = await showTreatmentPlanSheet(
        ctx,
        patientId: 'p1',
        arabic: false,
        currency: 'IQD',
        catalog: _catalog,
        doctors: _doctors,
        doctorPercent: (id) => id == 'u2' ? 40 : 0,
        toothLabel: (id) => id,
      );
      return null;
    });

    await tester.tap(find.text('Root canal'));
    await tester.tap(find.text('Dr Ali'));
    await tester.pump();
    expect(find.text('40%'), findsOneWidget);

    await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Price'), 300, scrollable: _list);
    await tester.pumpAndSettle();
    // Tapping the quick chip already filled the service name.
    await tester.enterText(find.widgetWithText(TextField, 'Price'), '100000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Paid now'), 300, scrollable: _list);
    await tester.tap(find.text('Half'));
    await tester.pump();
    expect(find.text('50,000 IQD'), findsWidgets);

    await tester.tap(find.text('Save treatment'));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.type, 'Root canal');
    expect(saved!.doctorId, 'u2');
    expect(saved!.doctorName, 'Dr Ali');
    expect(saved!.totalCost, 100000);
    expect(saved!.services.single.doctorPercentage, 40);
    expect(saved!.totalPaid, 50000);
  });

  testWidgets('editing a plan keeps its payments and id', (tester) async {
    final plan = TreatmentPlan(
      id: 'keep',
      patientId: 'p1',
      type: 'Crown',
      toothIds: const ['16'],
      doctorName: 'Dr Sara',
      doctorId: 'u1',
      services: [ServicePerformed(name: 'Crown', cost: 150000, doctorPercentage: 30, toothId: '16')],
      totalCost: 150000,
      notes: '',
      payments: [Payment(amount: 50000, date: DateTime(2026, 12, 1))],
      date: DateTime(2026, 11, 30),
    );
    TreatmentPlan? saved;
    await _open<void>(tester, (ctx) async {
      saved = await showTreatmentPlanSheet(ctx,
          patientId: 'p1', arabic: false, currency: 'IQD', catalog: const [], doctors: _doctors, doctorPercent: (_) => 0, toothLabel: (id) => id, existingPlan: plan);
      return null;
    });
    expect(find.text('30%'), findsOneWidget);
    await tester.tap(find.text('Save treatment'));
    await tester.pumpAndSettle();
    expect(saved!.id, 'keep');
    expect(saved!.totalPaid, 50000);
    expect(saved!.services.single.doctorPercentage, 30);
    expect(saved!.doctorId, 'u1');
  });

  testWidgets('add service: catalogue chip fills price, Full paid, doctor saved', (tester) async {
    Cost? saved;
    await _open<void>(tester, (ctx) async {
      saved = await showAddCostSheet(ctx,
          patientId: 'p1', arabic: false, currency: 'IQD', catalog: _catalog, doctors: _doctors, doctorPercent: (id) => 50, defaultDoctor: _doctors.first);
      return null;
    });
    // Saved services show their price on the chip.
    await tester.tap(find.text('Scaling  25,000'));
    await tester.pump();
    await tester.tap(find.text('All of it'));
    await tester.pump();
    expect(find.text('12,500 IQD'), findsOneWidget); // doctor's 50% share
    await tester.tap(find.text('Save service'));
    await tester.pumpAndSettle();
    expect(saved!.serviceName, 'Scaling');
    expect(saved!.totalAmount, 25000);
    expect(saved!.paidAmount, 25000);
    expect(saved!.doctorId, 'u1');
    expect(saved!.department, 'Clinic');
  });

  testWidgets('tooth chart: tap picks a tooth, jaw chip picks the jaw, shows the doctor from the main chart', (tester) async {
    var selection = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ToothSelectionChart(
            isMultiSelect: true,
            selectedTeeth: selection,
            onSelectionChanged: (s) => setState(() => selection = s),
            toothStatuses: const {'16': 'filled'},
            toothDoctors: const {'16': 'Dr Ali'},
          ),
        ),
      ),
    ));
    expect(find.byType(ToothDoctorBadge), findsOneWidget);
    expect(ToothDoctorBadge.initial('د. علي'), 'ع');
    await tester.tap(find.text('16'));
    await tester.pump();
    expect(selection, ['16']);
    await tester.tap(find.text('Upper jaw'));
    await tester.pump();
    expect(selection.length, 16);
    await tester.tap(find.text('Upper jaw'));
    await tester.pump();
    expect(selection, isEmpty);
    await tester.tap(find.text('Child'));
    await tester.pump();
    expect(find.text('A'), findsNWidgets(4));
  });
}
