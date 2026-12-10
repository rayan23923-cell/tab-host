import 'package:azo_clinic/screens/pharmacy/ph_count_field.dart';
import 'package:azo_clinic/screens/pharmacy/ph_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(TextEditingController c) => MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: PhCountField(controller: c, label: 'عدد الأشرطة في العلبة', min: 1)),
        ),
      );

  testWidgets('plus and minus change the count and never go below the minimum', (tester) async {
    final c = TextEditingController(text: '1');
    await tester.pumpWidget(host(c));
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    expect(c.text, '3');
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
    }
    expect(c.text, '1');
  });

  testWidgets('typing replaces the count, Arabic digits included', (tester) async {
    final c = TextEditingController(text: '1');
    await tester.pumpWidget(host(c));
    await tester.enterText(find.byType(TextField), '١٠');
    expect(c.text, '10');
  });

  test('formatter keeps the caret and clears composing', () {
    const f = PhNumberFormatter(decimal: false);
    final out = f.formatEditUpdate(
      const TextEditingValue(text: '1'),
      const TextEditingValue(text: '1٢', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 1, end: 2)),
    );
    expect(out.text, '12');
    expect(out.selection.extentOffset, 2);
    expect(out.composing, TextRange.empty);
  });
}
