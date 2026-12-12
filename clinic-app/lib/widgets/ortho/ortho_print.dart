import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/ortho_record.dart';
import '../../utils/app_printing.dart';
import '../../utils/pdf_utils.dart';

/// One printed orthodontic visit: its chart picture and the lines that go with it.
class OrthoPrintPage {
  final OrthoVisit visit;
  final int index;
  final int count;
  final Uint8List? chartPng;
  final String? upperWire;
  final String? lowerWire;
  final List<String> log;

  const OrthoPrintPage({
    required this.visit,
    required this.index,
    required this.count,
    this.chartPng,
    this.upperWire,
    this.lowerWire,
    this.log = const [],
  });
}

/// Prints orthodontic visits on A4 landscape pages, one visit per page: the chart as drawn on
/// screen, the arch wires, what changed since the visit before, and the notes.
Future<void> printOrthoVisits({
  required BuildContext context,
  required String clinicName,
  required String patientName,
  required List<OrthoPrintPage> pages,
  bool isArabic = true,
}) async {
  if (pages.isEmpty) return;
  String t(String ar, String en) => isArabic ? ar : en;
  String r(String s) => PdfUtils.reshape(s);
  final fmt = DateFormat('yyyy-MM-dd');

  final theme = await PdfUtils.getPdfTheme();
  final doc = pw.Document();

  pw.Widget line(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.Text(r('$label: $value'), style: const pw.TextStyle(fontSize: 10)),
  );

  for (final p in pages) {
    final v = p.visit;
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        theme: theme,
        textDirection: pw.TextDirection.ltr,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(r(clinicName), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
              pw.Text(
                r(t('تقويم الأسنان', 'Orthodontics')),
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple700),
              ),
            ],
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            r('${t('المريض', 'Patient')}: $patientName   '
                '${t('الزيارة', 'Visit')} ${p.index} ${t('من', 'of')} ${p.count}   '
                '${t('التاريخ', 'Date')}: ${fmt.format(v.date)}'
                '${v.doctor.isNotEmpty ? '   ${t('الطبيب', 'Doctor')}: ${v.doctor}' : ''}'
                '${v.starred ? '   (${t('زيارة مهمة', 'important visit')})' : ''}'),
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.Divider(color: PdfColors.deepPurple700),
          if (p.chartPng != null) pw.Center(child: pw.Image(pw.MemoryImage(p.chartPng!), height: 300, fit: pw.BoxFit.contain)),
          pw.SizedBox(height: 8),
          line(t('السلك العلوي', 'Upper wire'), p.upperWire ?? t('لا يوجد', 'none')),
          line(t('السلك السفلي', 'Lower wire'), p.lowerWire ?? t('لا يوجد', 'none')),
          if (p.log.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(r(t('ما تغيّر في هذه الزيارة', 'What changed at this visit')),
                style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            for (final l in p.log) pw.Text(r(l), style: const pw.TextStyle(fontSize: 10)),
          ],
          if (v.notes.trim().isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(r(t('ملاحظات', 'Notes')), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.Text(r(v.notes), style: const pw.TextStyle(fontSize: 10)),
          ],
        ],
      ),
    );
  }

  try {
    await AppPrinting.layoutPdf(
      onLayout: (_) async => doc.save(),
      name: 'Ortho_${fmt.format(pages.first.visit.date)}',
      format: PdfPageFormat.a4.landscape,
    );
  } catch (e) {
    debugPrint('printOrthoVisits: $e');
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
