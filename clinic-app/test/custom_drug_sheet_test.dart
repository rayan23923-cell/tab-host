import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:azo_clinic/widgets/custom_drug_sheet.dart';

void main() {
  test('guesses the form from the drug name', () {
    expect(guessDrugForm('Augmentin syrup 228mg')?.key, 'syrup');
    expect(guessDrugForm('Brufen Susp.')?.key, 'suspension');
    expect(guessDrugForm('فولتارين جل')?.key, 'gel');
    expect(guessDrugForm('Amoxil')?.key, isNull);
  });

  testWidgets('chips write the directions and the form joins the name', (tester) async {
    CustomDrugResult? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showCustomDrugSheet(context, initialName: 'Amoxil 250mg', isArabic: true),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شراب'));
    await tester.pump();
    await tester.ensureVisible(find.text('3 مرات يومياً'));
    await tester.tap(find.text('3 مرات يومياً'));
    await tester.pump();
    await tester.ensureVisible(find.text('بعد الأكل'));
    await tester.tap(find.text('بعد الأكل'));
    await tester.pump();
    await tester.ensureVisible(find.text('لمدة 5 أيام'));
    await tester.tap(find.text('لمدة 5 أيام'));
    await tester.pump();
    await tester.ensureVisible(find.text('إضافة للوصفة'));
    await tester.tap(find.text('إضافة للوصفة'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.drug.name, 'Amoxil 250mg Syrup');
    expect(result!.drug.instructions, '5 مل 3 مرات يومياً بعد الأكل لمدة 5 أيام');
  });
}
