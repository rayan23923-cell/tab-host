import 'dart:io';
import 'dart:ui' as ui;

import 'package:azo_clinic/models/drug.dart';
import 'package:azo_clinic/utils/pdf_utils.dart';
import 'package:azo_clinic/utils/prescription_pdf.dart';
import 'package:azo_clinic/widgets/prescription_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

PrescriptionPrintInfo _info({bool ar = true}) => PrescriptionPrintInfo(
      id: '1765291234567',
      patientName: 'حكم',
      age: '15',
      sex: 'ذكر',
      notes: 'راجع العيادة بعد أسبوع',
      date: DateTime(2026, 12, 9, 17, 47),
      drugs: [
        Drug(id: '1', name: 'Paracetamol (Panadol) Tablet 500mg', instructions: 'عند اللزوم كل 4-6 ساعات لتسكين الألم أو خفض الحرارة.'),
        Drug(id: '2', name: 'Paracetamol Syrup 125mg/5ml', instructions: 'للأطفال: تحسب الجرعة حسب الوزن. يعطى عند اللزوم لتخفيف الألم والحرارة.'),
        Drug(id: '3', name: 'Amoxicillin 500mg Capsule', instructions: 'كبسولة كل 8 ساعات لمدة 7 أيام'),
      ],
      clinicName: 'عيادة أزو لطب الأسنان',
      clinicAddress: 'بغداد - المنصور',
      clinicPhone: '0770 000 0000',
      doctorName: 'أحمد علي',
      isArabic: ar,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('prescription PDF builds in every style and paper size', () async {
    PdfUtils.useCustomFonts = true;
    for (final style in ['Standard', 'Modern', 'Minimal']) {
      for (final paper in ['A5', 'A4']) {
        final bytes = await PrescriptionPdf.build(info: _info(), paperType: paper, style: style);
        expect(bytes.length, greaterThan(1000));
        final out = Platform.environment['PRESC_OUT'];
        if (out != null) File('$out/presc-$style-$paper.pdf').writeAsBytesSync(bytes);
      }
    }
  });

  testWidgets('thermal prescription ticket draws without errors', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('Cairo')
        ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
      await loader.load();
    });
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(key: key, child: PrescriptionTicket(info: _info())),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final out = Platform.environment['PRESC_OUT'];
    if (out != null) {
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/ticket.png').writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
  });
}
