import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/perio_exam.dart';
import '../../utils/app_printing.dart';
import '../../utils/pdf_utils.dart';

/// Prints one periodontal exam on an A4 landscape page: the chart as drawn on screen, the summary
/// figures (side by side with a second exam when one is being compared), and the exam notes.
Future<void> printPerioExam({
  required BuildContext context,
  required String clinicName,
  required String patientName,
  required PerioExam exam,
  required PerioStats stats,
  PerioExam? compare,
  PerioStats? compareStats,
  Uint8List? chartPng,
  bool isArabic = true,
}) async {
  String t(String ar, String en) => isArabic ? ar : en;
  String r(String s) => PdfUtils.reshape(s);
  final fmt = DateFormat('yyyy-MM-dd');
  String mm(double? v) => v == null ? '-' : v.toStringAsFixed(1);
  String pct(double v) => '${v.toStringAsFixed(0)}%';

  final theme = await PdfUtils.getPdfTheme();
  final doc = pw.Document();

  final rows = <List<String>>[
    [t('الأسنان الموجودة', 'Teeth present'), '${stats.teethPresent}', if (compareStats != null) '${compareStats.teethPresent}'],
    [t('متوسط عمق الجيب (مم)', 'Mean probing depth (mm)'), mm(stats.meanProbing), if (compareStats != null) mm(compareStats.meanProbing)],
    [t('مواقع بعمق 4-5 مم', 'Sites 4-5 mm'), '${stats.sitesPd4to5}', if (compareStats != null) '${compareStats.sitesPd4to5}'],
    [t('مواقع بعمق 6 مم فأكثر', 'Sites 6 mm or more'), '${stats.sitesPd6Plus}', if (compareStats != null) '${compareStats.sitesPd6Plus}'],
    [t('نسبة النزف عند السبر', 'Bleeding on probing'), pct(stats.bleedingPercent), if (compareStats != null) pct(compareStats.bleedingPercent)],
    [t('نسبة اللويحة', 'Plaque'), pct(stats.plaquePercent), if (compareStats != null) pct(compareStats.plaquePercent)],
    [t('متوسط مستوى الارتباط (مم)', 'Mean attachment level (mm)'), mm(stats.meanAttachment), if (compareStats != null) mm(compareStats.meanAttachment)],
    [t('أكبر فقد ارتباط (مم)', 'Largest attachment loss (mm)'), '${stats.maxAttachment}', if (compareStats != null) '${compareStats.maxAttachment}'],
    [t('مواقع فيها قيح', 'Sites with pus'), '${stats.suppurationSites}', if (compareStats != null) '${compareStats.suppurationSites}'],
    [t('أسنان متحركة', 'Mobile teeth'), '${stats.mobileTeeth}', if (compareStats != null) '${compareStats.mobileTeeth}'],
    [t('مداخل انشعاب مصابة', 'Furcations involved'), '${stats.furcations}', if (compareStats != null) '${compareStats.furcations}'],
  ];
  final header = [
    '',
    fmt.format(exam.date),
    if (compare != null) fmt.format(compare.date),
  ];

  pw.Widget cell(String text, {bool bold = false, pw.TextAlign align = pw.TextAlign.center}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    child: pw.Text(
      r(text),
      textAlign: align,
      style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
    ),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      theme: theme,
      // reshape() already orders Arabic for a left-to-right page.
      textDirection: pw.TextDirection.ltr,
      margin: const pw.EdgeInsets.all(24),
      build: (ctx) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(r(clinicName), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text(r(t('مخطط دواعم الأسنان', 'Periodontal chart')),
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.teal800)),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          r('${t('المريض', 'Patient')}: $patientName   ${t('تاريخ الفحص', 'Exam date')}: ${fmt.format(exam.date)}'
              '${exam.examiner.isNotEmpty ? '   ${t('الفاحص', 'Examiner')}: ${exam.examiner}' : ''}'),
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.Divider(color: PdfColors.teal800),
        if (chartPng != null)
          pw.Center(
            child: pw.Image(pw.MemoryImage(chartPng), height: 360, fit: pw.BoxFit.contain),
          ),
        pw.SizedBox(height: 10),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(3),
            1: const pw.FlexColumnWidth(1),
            if (compare != null) 2: const pw.FlexColumnWidth(1),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [for (final h in header) cell(h, bold: true)],
            ),
            for (final row in rows)
              pw.TableRow(children: [
                cell(row.first, align: pw.TextAlign.left),
                for (final v in row.skip(1)) cell(v),
              ]),
          ],
        ),
        if (exam.notes.trim().isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text(r(t('ملاحظات', 'Notes')), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.Text(r(exam.notes), style: const pw.TextStyle(fontSize: 10)),
        ],
      ],
    ),
  );

  try {
    await AppPrinting.layoutPdf(
      onLayout: (_) async => doc.save(),
      name: 'Perio_${fmt.format(exam.date)}',
      format: PdfPageFormat.a4.landscape,
    );
  } catch (e) {
    debugPrint('printPerioExam: $e');
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
