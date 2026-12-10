import 'dart:io';

import 'package:azo_clinic/data/ready_prescriptions.dart';
import 'package:azo_clinic/providers/prescription_provider.dart';
import 'package:azo_clinic/providers/ready_prescription_provider.dart';
import 'package:azo_clinic/widgets/custom_drug_sheet.dart';
import 'package:azo_clinic/widgets/ready_prescriptions_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadCairo() async {
  final loader = FontLoader('Cairo')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Cairo-Regular.ttf').readAsBytesSync())))
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Cairo-Bold.ttf').readAsBytesSync())));
  await loader.load();
  final icons = File('/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
}

Widget _host(PrescriptionProvider p, ReadyPrescriptionProvider r, {String allergies = ''}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: p),
      ChangeNotifierProvider.value(value: r),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', colorSchemeSeed: Colors.blue),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Consumer<PrescriptionProvider>(
            builder: (context, pp, _) => Column(
              children: [
                ReadyPrescriptionsSection(isArabic: true, canModify: true, patientAllergies: allergies),
                for (final d in pp.selectedDrugs) ListTile(title: Text(d.name), subtitle: Text(d.instructions)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every built-in drug name tells the dose editor its form', () {
    for (final rx in kBuiltInReadyPrescriptions) {
      for (final d in rx.drugs) {
        expect(guessDrugForm(d.name), isNotNull, reason: d.name);
        expect(d.ar.trim(), isNotEmpty);
        expect(d.en.trim(), isNotEmpty);
      }
    }
  });

  testWidgets('tapping a diagnosis adds its drugs and advice; tapping again takes them off', (tester) async {
    await _loadCairo();
    tester.view.physicalSize = const Size(1080, 1800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final p = PrescriptionProvider();
    final r = ReadyPrescriptionProvider();
    await tester.pumpWidget(_host(p, r));
    await tester.pumpAndSettle();

    await tester.tap(find.text('بعد القلع'));
    await tester.pumpAndSettle();
    expect(p.selectedDrugs.map((d) => d.name), [
      'Ibuprofen 400 mg Tablet (Brufen)',
      'Paracetamol 500 mg Tablet (Panadol)',
      'Chlorhexidine 0.12% Mouthwash',
    ]);
    expect(p.selectedDrugs.first.instructions, 'حبة واحدة 3 مرات يومياً بعد الأكل لمدة 3 أيام');
    expect(p.notes, contains('الشاش'));

    // A second diagnosis adds only the drugs that aren't on the prescription yet.
    await tester.tap(find.text('التهاب حول ضرس العقل'));
    await tester.pumpAndSettle();
    expect(p.selectedDrugs.length, 5);
    // Ibuprofen stays one line, now with the 5-day course of this diagnosis.
    expect(p.selectedDrugs.where((d) => d.name.startsWith('Ibuprofen')).single.instructions, contains('5 أيام'));
    expect(find.text('تراجع'), findsOneWidget);
    await tester.tap(find.text('تراجع'));
    await tester.pumpAndSettle();
    expect(p.selectedDrugs.length, 3);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    // Picture for review: RX_SCREENSHOT=1 flutter test --update-goldens test/ready_prescriptions_test.dart
    if (Platform.environment['RX_SCREENSHOT'] == '1') {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/ready_prescriptions.png'));
    }

    await tester.tap(find.text('بعد القلع'));
    await tester.pumpAndSettle();
    expect(p.selectedDrugs, isEmpty);
    expect(p.notes, isEmpty);
  });

  testWidgets('warns before adding a penicillin set to an allergic patient', (tester) async {
    final p = PrescriptionProvider();
    final r = ReadyPrescriptionProvider();
    await tester.pumpWidget(_host(p, r, allergies: 'حساسية بنسلين'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('خراج مع تورم أو حرارة'));
    await tester.pumpAndSettle();
    expect(find.text('تنبيه حساسية'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(p.selectedDrugs, isEmpty);
  });

  testWidgets('the doctor can save the current prescription as their own ready one', (tester) async {
    final p = PrescriptionProvider();
    final r = ReadyPrescriptionProvider();
    await tester.pumpWidget(_host(p, r));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قرحة الفم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ الحالية كوصفة جاهزة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'قرحة متكررة');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(r.visible.first.titleAr, 'قرحة متكررة');
    expect(r.visible.first.drugs.length, 2);

    final reloaded = ReadyPrescriptionProvider();
    await tester.pump(const Duration(milliseconds: 50));
    expect(reloaded.visible.first.titleAr, 'قرحة متكررة');
  });
}
