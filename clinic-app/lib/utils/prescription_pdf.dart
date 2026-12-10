import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../widgets/prescription_ticket.dart' show PrescriptionPrintInfo;
import 'pdf_utils.dart';

/// Builds the A4/A5 prescription PDF.
///
/// Three looks, picked in Settings (clinic) or Printing settings (per doctor):
/// * `Standard` (default): clinic header, patient card, numbered medicines, notes, signature
///   and a QR code that the history screen's scanner opens.
/// * `Modern`: coloured banner and a medicines table.
/// * `Minimal`: plain text, no colour.
///
/// Arabic text goes through [PdfUtils.reshape] on an left-to-right page (see the note in
/// [build]); every row that should read right-to-left is mirrored by [_dir].
class PrescriptionPdf {
  PrescriptionPdf._();

  static const _accent = PdfColor.fromInt(0xFF0B4F9C);
  static const _soft = PdfColor.fromInt(0xFFEFF4FB);
  static const _line = PdfColor.fromInt(0xFFD5DEEA);

  static Future<Uint8List> build({
    required PrescriptionPrintInfo info,
    required String paperType,
    String style = 'Standard',
    Uint8List? headerImage,
    Uint8List? footerImage,
    Uint8List? logo,
    Uint8List? signature,
  }) async {
    final theme = await PdfUtils.getPdfTheme();
    final format = paperType == 'A4' ? PdfPageFormat.a4 : PdfPageFormat.a5;
    final small = format == PdfPageFormat.a5;

    pw.MemoryImage? img(Uint8List? b) => (b == null || b.isEmpty) ? null : pw.MemoryImage(b);
    final headerImg = img(headerImage);
    final footerImg = img(footerImage);
    final logoImg = img(logo);
    final signatureImg = img(signature);

    final doc = pw.Document(title: 'Prescription ${info.shortId}', author: info.clinicName);
    doc.addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: pw.EdgeInsets.symmetric(horizontal: small ? 22 : 32, vertical: small ? 20 : 28),
        theme: theme,
        // Always ltr: PdfUtils.reshape() already reverses Arabic runs itself for an ltr
        // container. Pairing that with an rtl page direction double-reverses the text.
        textDirection: pw.TextDirection.ltr,
        header: (ctx) => style == 'Minimal'
            ? pw.SizedBox()
            : _header(info, headerImg ?? logoImg, small),
        footer: (ctx) => _footer(info, footerImg, ctx, small),
        build: (ctx) {
          switch (style) {
            case 'Modern':
              return _modern(info, small);
            case 'Minimal':
              return _minimal(info, small);
            default:
              return _standard(info, small, signatureImg);
          }
        },
      ),
    );
    return doc.save();
  }

  // ---------------------------------------------------------------- helpers

  static String _t(String s) => PdfUtils.reshape(s);

  /// Mirrors a row's children for Arabic, since the page itself is laid out left-to-right.
  static List<pw.Widget> _dir(bool ar, List<pw.Widget> children) => ar ? children.reversed.toList() : children;

  static pw.CrossAxisAlignment _start(bool ar) => ar ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start;
  static pw.TextAlign _align(bool ar) => ar ? pw.TextAlign.right : pw.TextAlign.left;

  static pw.Widget _header(PrescriptionPrintInfo info, pw.MemoryImage? image, bool small) {
    final ar = info.isArabic;
    final headerText = info.substitute(info.headerText).trim();

    // A doctor's full-width letterhead image replaces the text header.
    if (image != null && headerText.isEmpty && info.clinicAddress.isEmpty && info.clinicPhone.isEmpty) {
      return pw.Column(children: [
        pw.Container(height: small ? 70 : 95, alignment: pw.Alignment.center, child: pw.Image(image, fit: pw.BoxFit.contain)),
        pw.SizedBox(height: 6),
        pw.Container(height: 2, color: _accent),
        pw.SizedBox(height: 10),
      ]);
    }

    final clinicBlock = pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: _start(ar),
        children: [
          pw.Text(_t(info.clinicName),
              style: pw.TextStyle(fontSize: small ? 15 : 19, fontWeight: pw.FontWeight.bold, color: _accent)),
          if (info.doctorName.isNotEmpty)
            pw.Text(_t(info.tr('الدكتور ${info.doctorName}', 'Dr. ${info.doctorName}')),
                style: pw.TextStyle(fontSize: small ? 11 : 13, fontWeight: pw.FontWeight.bold)),
          if (headerText.isNotEmpty)
            pw.Text(_t(headerText), textAlign: _align(ar), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
        ],
      ),
    );
    final contact = pw.Column(
      crossAxisAlignment: ar ? pw.CrossAxisAlignment.start : pw.CrossAxisAlignment.end,
      children: [
        if (info.clinicAddress.isNotEmpty)
          pw.Text(_t(info.clinicAddress), style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800)),
        if (info.clinicPhone.isNotEmpty)
          pw.Text(info.clinicPhone, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800)),
      ],
    );

    return pw.Column(children: [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: _dir(ar, [
          if (image != null) ...[pw.Image(image, width: small ? 46 : 60, height: small ? 46 : 60), pw.SizedBox(width: 10)],
          clinicBlock,
          contact,
        ]),
      ),
      pw.SizedBox(height: 6),
      pw.Container(height: 2, color: _accent),
      pw.SizedBox(height: small ? 8 : 12),
    ]);
  }

  static pw.Widget _footer(PrescriptionPrintInfo info, pw.MemoryImage? image, pw.Context ctx, bool small) {
    final ar = info.isArabic;
    final footerText = info.substitute(info.footerText).trim();
    return pw.Column(children: [
      pw.Divider(thickness: 0.5, color: _line),
      if (image != null)
        pw.Container(height: small ? 34 : 44, alignment: pw.Alignment.center, child: pw.Image(image, fit: pw.BoxFit.contain)),
      if (footerText.isNotEmpty)
        pw.Text(_t(footerText), textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: _dir(ar, [
          pw.Text(_t(info.tr('نتمنى لكم الشفاء العاجل', 'Get well soon')),
              style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600)),
          if (ctx.pagesCount > 1)
            pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600)),
        ]),
      ),
    ]);
  }

  static pw.Widget _field(PrescriptionPrintInfo info, String label, String value, {bool big = false}) {
    final ar = info.isArabic;
    return pw.Column(
      crossAxisAlignment: _start(ar),
      children: [
        pw.Text(_t(label), style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
        pw.Text(_t(value.isEmpty ? '-' : value),
            style: pw.TextStyle(fontSize: big ? 16 : 10.5, fontWeight: pw.FontWeight.bold)),
      ],
    );
  }

  static pw.Widget _patientCard(PrescriptionPrintInfo info) {
    final ar = info.isArabic;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: pw.BoxDecoration(color: _soft, borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Row(
        children: _dir(ar, [
          pw.Expanded(flex: 4, child: _field(info, info.tr('اسم المريض', 'Patient'), info.patientName, big: true)),
          pw.Expanded(flex: 2, child: _field(info, info.tr('العمر', 'Age'), info.age)),
          pw.Expanded(flex: 2, child: _field(info, info.tr('الجنس', 'Sex'), info.sex)),
          pw.Expanded(flex: 3, child: _field(info, info.tr('التاريخ', 'Date'), DateFormat('yyyy/MM/dd').format(info.date))),
          pw.Expanded(flex: 2, child: _field(info, info.tr('رقم الوصفة', 'No.'), info.shortId)),
        ]),
      ),
    );
  }

  static pw.Widget _rxTitle(PrescriptionPrintInfo info) {
    final ar = info.isArabic;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: _dir(ar, [
        pw.Text('Rx',
            style: pw.TextStyle(
                font: pw.Font.timesBoldItalic(), fontSize: 30, color: _accent)),
        pw.SizedBox(width: 8),
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Text(_t(info.tr('الأدوية الموصوفة', 'Prescribed medications')),
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _accent)),
        ),
        pw.Expanded(child: pw.SizedBox()),
      ]),
    );
  }

  static List<pw.Widget> _standard(PrescriptionPrintInfo info, bool small, pw.MemoryImage? signature) {
    final ar = info.isArabic;
    return [
      _patientCard(info),
      pw.SizedBox(height: small ? 10 : 16),
      _rxTitle(info),
      pw.SizedBox(height: 4),
      for (var i = 0; i < info.drugs.length; i++)
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 7),
          decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.7))),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: _dir(ar, [
              pw.Container(
                width: 20,
                height: 20,
                alignment: pw.Alignment.center,
                decoration: const pw.BoxDecoration(color: _accent, shape: pw.BoxShape.circle),
                child: pw.Text('${i + 1}',
                    style: pw.TextStyle(fontSize: 9, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
              ),
              pw.SizedBox(width: 10),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: _start(ar),
                  children: [
                    pw.Text(_t(info.drugs[i].name),
                        textAlign: _align(ar), style: pw.TextStyle(fontSize: small ? 11.5 : 13, fontWeight: pw.FontWeight.bold)),
                    if (info.drugs[i].instructions.trim().isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 2),
                        child: pw.Text(_t(info.drugs[i].instructions.trim()),
                            textAlign: _align(ar), style: pw.TextStyle(fontSize: small ? 9.5 : 10.5, color: PdfColors.grey800)),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      if (info.notes.trim().isNotEmpty) ...[
        pw.SizedBox(height: 12),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(9),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _line),
            borderRadius: pw.BorderRadius.circular(5),
          ),
          child: pw.Column(
            crossAxisAlignment: _start(ar),
            children: [
              pw.Text(_t(info.tr('ملاحظات وتعليمات', 'Notes')),
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: _accent)),
              pw.Text(_t(info.notes.trim()), textAlign: _align(ar), style: const pw.TextStyle(fontSize: 10)),
            ],
          ),
        ),
      ],
      pw.SizedBox(height: small ? 18 : 28),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: _dir(ar, [
          pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: info.qrData, width: small ? 52 : 64, height: small ? 52 : 64),
          pw.Expanded(child: pw.SizedBox()),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (signature != null) pw.Image(signature, height: 40),
              if (signature == null) pw.SizedBox(height: 34),
              pw.Container(width: 140, height: 0.8, color: PdfColors.grey700),
              pw.SizedBox(height: 3),
              pw.Text(_t(info.tr('توقيع وختم الطبيب', 'Doctor signature & stamp')),
                  style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
            ],
          ),
        ]),
      ),
    ];
  }

  static List<pw.Widget> _modern(PrescriptionPrintInfo info, bool small) {
    final ar = info.isArabic;
    pw.Widget cell(String text, {bool header = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: pw.Text(_t(text),
              textAlign: _align(ar),
              style: pw.TextStyle(
                fontSize: header ? 10.5 : 10,
                fontWeight: header ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: header ? _accent : PdfColors.grey900,
              )),
        );
    return [
      pw.Container(
        color: _accent,
        padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: _dir(ar, [
            pw.Text(_t(info.tr('وصفة طبية', 'PRESCRIPTION')),
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
            pw.Column(
              crossAxisAlignment: ar ? pw.CrossAxisAlignment.start : pw.CrossAxisAlignment.end,
              children: [
                pw.Text(_t(info.patientName), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                pw.Row(
                  mainAxisSize: pw.MainAxisSize.min,
                  children: _dir(ar, [
                    for (final part in [
                      '${info.tr('العمر', 'Age')}: ${info.age}',
                      info.sex,
                      DateFormat('yyyy/MM/dd').format(info.date),
                      '#${info.shortId}',
                    ])
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 4),
                        child: pw.Text(_t(part), style: const pw.TextStyle(fontSize: 9, color: PdfColors.blue100)),
                      ),
                  ]),
                ),
              ],
            ),
          ]),
        ),
      ),
      pw.SizedBox(height: 14),
      pw.Table(
        border: pw.TableBorder.all(color: _line, width: 0.5),
        columnWidths: ar
            ? {0: const pw.FlexColumnWidth(), 1: const pw.FixedColumnWidth(28)}
            : {0: const pw.FixedColumnWidth(28), 1: const pw.FlexColumnWidth()},
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _soft),
            children: _dir(ar, [cell('#', header: true), cell(info.tr('الدواء والإرشادات', 'Medication & instructions'), header: true)]),
          ),
          for (var i = 0; i < info.drugs.length; i++)
            pw.TableRow(children: _dir(ar, [
              cell('${i + 1}'),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: pw.Column(crossAxisAlignment: _start(ar), children: [
                  pw.Text(_t(info.drugs[i].name), style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold)),
                  if (info.drugs[i].instructions.trim().isNotEmpty)
                    pw.Text(_t(info.drugs[i].instructions.trim()), textAlign: _align(ar),
                        style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey800)),
                ]),
              ),
            ])),
        ],
      ),
      if (info.notes.trim().isNotEmpty) ...[
        pw.SizedBox(height: 12),
        pw.Text(_t(info.tr('ملاحظات:', 'Notes:')), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _accent)),
        pw.Text(_t(info.notes.trim()), textAlign: _align(ar), style: const pw.TextStyle(fontSize: 10)),
      ],
      pw.SizedBox(height: 26),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: _dir(ar, [
          pw.Expanded(child: pw.SizedBox()),
          pw.Text(_t(info.tr('توقيع الطبيب', 'Doctor signature')), style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(width: 8),
          pw.Container(width: 120, height: 0.8, color: PdfColors.grey700),
        ]),
      ),
    ];
  }

  static List<pw.Widget> _minimal(PrescriptionPrintInfo info, bool small) {
    final ar = info.isArabic;
    return [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: _dir(ar, [
          pw.Text(_t(info.clinicName), style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          pw.Text('#${info.shortId}  ${DateFormat('yyyy/MM/dd').format(info.date)}', style: const pw.TextStyle(fontSize: 9)),
        ]),
      ),
      pw.SizedBox(height: 10),
      pw.Text(_t('${info.tr('إلى', 'To')}: ${info.patientName}'), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.Text(_t('(${info.age} / ${info.sex})'), style: const pw.TextStyle(fontSize: 10)),
      pw.Divider(),
      for (var i = 0; i < info.drugs.length; i++)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Column(crossAxisAlignment: _start(ar), children: [
            pw.Text(_t('${i + 1}. ${info.drugs[i].name}'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
            if (info.drugs[i].instructions.trim().isNotEmpty)
              pw.Text(_t(info.drugs[i].instructions.trim()), textAlign: _align(ar), style: const pw.TextStyle(fontSize: 9.5)),
          ]),
        ),
      pw.Divider(),
      if (info.notes.trim().isNotEmpty) pw.Text(_t(info.notes.trim()), textAlign: _align(ar), style: const pw.TextStyle(fontSize: 9.5)),
    ];
  }
}
