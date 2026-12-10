import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import '../models/lab_request.dart';
import '../models/lab_test.dart';
import '../providers/laboratory_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../services/google_drive_service.dart';
import 'pdf_utils.dart';
import 'app_printing.dart';

class LabReportGenerator {
  static const primaryColor = PdfColors.indigo900;
  static const accentColor = PdfColors.blue900;

  static Future<void> generate(BuildContext context, LabRequest request) async {
    final laboratoryProvider = context.read<LaboratoryProvider>();
    final clinicProvider = context.read<ClinicProvider>();
    final l10n = context.read<L10nProvider>();
    final isArabic = l10n.isArabic;
    
    // Fetch full test details
    final List<LabTest> tests = request.testIds
        .map((id) => laboratoryProvider.tests.firstWhere((t) => t.id == id, orElse: () => LabTest(id: '?', name: 'Unknown', department: '', sampleType: '', unit: '', normalRange: '')))
        .toList();

    final theme = await PdfUtils.getPdfTheme();
    
    // Load Images
    final pw.MemoryImage? logoImage = clinicProvider.headerLogoPath != null && File(clinicProvider.headerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinicProvider.headerLogoPath!).readAsBytesSync())
        : (clinicProvider.logoPath != null && File(clinicProvider.logoPath!).existsSync() 
            ? pw.MemoryImage(File(clinicProvider.logoPath!).readAsBytesSync()) 
            : null);

    final pw.MemoryImage? footerImage = clinicProvider.footerLogoPath != null && File(clinicProvider.footerLogoPath!).existsSync()
      ? pw.MemoryImage(File(clinicProvider.footerLogoPath!).readAsBytesSync())
      : null;

    // Doctor specific header/footer
    final user = context.read<PermissionProvider>().currentUser;
    final doctorHeaderImageId = user?.preferences['lab_header_image'];
    final doctorFooterImageId = user?.preferences['lab_footer_image'];
    final labHeaderText = user?.preferences['lab_header_text'];
    final labFooterText = user?.preferences['lab_footer_text'];

    final driveService = GoogleDriveService();
    pw.MemoryImage? doctorHeaderImage;
    if (doctorHeaderImageId != null) {
      try {
        final bytes = await driveService.downloadFileBytes(doctorHeaderImageId);
        if (bytes != null) doctorHeaderImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error downloading doctor lab header image: $e');
      }
    }

    pw.MemoryImage? doctorFooterImage;
    if (doctorFooterImageId != null) {
      try {
        final bytes = await driveService.downloadFileBytes(doctorFooterImageId);
        if (bytes != null) doctorFooterImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error downloading doctor lab footer image: $e');
      }
    }

    final Map<String, String> data = {
      'doctor_name': user?.username ?? clinicProvider.name,
      'clinic_name': clinicProvider.name,
      'patient_name': request.patientName,
      'date': DateFormat('dd/MM/yyyy').format(DateTime.now()),
    };

    String substitute(String text) {
      String res = text;
      data.forEach((k, v) => res = res.replaceAll('{$k}', v));
      return res;
    }

    final doc = pw.Document();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        // Always ltr: PdfUtils.reshape() already reverses Arabic runs itself for an ltr
        // container (see its doc comment) — pairing that with an rtl page direction here
        // double-reverses the text, which is what made Arabic PDFs render backwards.
        textDirection: pw.TextDirection.ltr,
        margin: const pw.EdgeInsets.all(32),
        header: (pw.Context context) => _buildHeader(context, clinicProvider, doctorHeaderImage ?? logoImage, isArabic),
        footer: (pw.Context context) => _buildFooter(context, clinicProvider, doctorFooterImage ?? footerImage, isArabic, l10n),
        build: (pw.Context context) => [
          if (labHeaderText != null && labHeaderText.isNotEmpty) ...[
             pw.Text(PdfUtils.reshape(substitute(labHeaderText), reverse: isArabic), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: accentColor)),
             pw.SizedBox(height: 10),
          ],
          _buildPatientInfo(request, isArabic, l10n),
          pw.SizedBox(height: 20),
          _buildResultsTable(request, tests, isArabic, l10n),
          
          if (request.technicianNotes != null && request.technicianNotes!.isNotEmpty) ...[
             pw.SizedBox(height: 20),
             pw.Text(PdfUtils.reshape(l10n.translate('technician_notes'), reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: accentColor)),
             pw.Text(PdfUtils.reshape(request.technicianNotes!, reverse: isArabic), style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic)),
          ],

          if (labFooterText != null && labFooterText.isNotEmpty) ...[
             pw.SizedBox(height: 10),
             pw.Text(PdfUtils.reshape(substitute(labFooterText), reverse: isArabic), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          ],

          pw.Spacer(),
          pw.Align(
            alignment: isArabic ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
            child: pw.Column(
              crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.start : pw.CrossAxisAlignment.end,
              children: [
                pw.SizedBox(height: 40),
                pw.Text(PdfUtils.reshape(l10n.translate('specialist_signature'), reverse: isArabic), style: pw.TextStyle(fontSize: 10)),
              ],
            ),
          ),
        ],
      ),
    );

    try {
      await AppPrinting.layoutPdf(
        onLayout: (PdfPageFormat format) async => doc.save(),
        name: 'LabReport_${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      debugPrint('Error generating Lab PDF: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error generating PDF: $e')),
        );
      }
    }
  }

  static pw.Widget _buildHeader(pw.Context context, ClinicProvider clinic, pw.MemoryImage? logo, bool isArabic) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        if (logo != null) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 10), child: pw.Image(logo, width: 70, height: 70)),
        pw.Text(PdfUtils.reshape(clinic.name, reverse: isArabic), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: accentColor)),
        pw.Text(PdfUtils.reshape(clinic.address, reverse: isArabic), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
        pw.Text(PdfUtils.reshape('Phone: ${clinic.phone}  |  Email: ${clinic.email}', reverse: isArabic), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
        pw.SizedBox(height: 5),
        pw.Divider(thickness: 1.5, color: accentColor),
        pw.SizedBox(height: 10),
      ],
    );
  }

  static pw.Widget _buildFooter(pw.Context context, ClinicProvider clinic, pw.MemoryImage? footer, bool isArabic, L10nProvider l10n) {
    return pw.Column(
      children: [
        pw.Divider(thickness: 0.5, color: PdfColors.grey400),
        if (footer != null)
           pw.Container(
             height: 50,
             width: double.infinity,
             alignment: pw.Alignment.center,
             child: pw.Image(footer, fit: pw.BoxFit.contain),
           ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
             pw.Row(
              children: [
                if (clinic.facebook.isNotEmpty) _socialItem(clinic.facebook, isArabic),
                if (clinic.instagram.isNotEmpty) _socialItem(clinic.instagram, isArabic),
              ]
            ),
            pw.Text(PdfUtils.reshape('${l10n.translate('page')} ${context.pageNumber} ${l10n.translate('of')} ${context.pagesCount}', reverse: isArabic), style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
            pw.Text(DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          ],
        )
      ],
    );
  }
 
  static pw.Widget _socialItem(String text, bool isArabic) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5),
      child: pw.Text(PdfUtils.reshape(text, reverse: isArabic), style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
    );
  }
 
  static pw.Widget _buildPatientInfo(LabRequest request, bool isArabic, L10nProvider l10n) {
    return pw.Container(
      color: accentColor,
      padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                PdfUtils.reshape(l10n.translate('lab_report_title'), reverse: isArabic), 
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.white)
              ),
              pw.Text(
                '${l10n.translate('patient_id')}: ${PdfUtils.safeGetEnd(request.id, 8)}', 
                style: pw.TextStyle(fontSize: 8, color: PdfColors.blue100)
              ),
              if (request.sampleType != null && request.sampleType!.isNotEmpty)
                pw.Text(
                  PdfUtils.reshape('${l10n.translate('sample_type_label')}: ${request.sampleType!}', reverse: isArabic), 
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white)
                ),
            ]
          ),
          pw.Column(
            crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.start : pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                PdfUtils.reshape('${l10n.translate('patient_label')}: ${request.patientName.toUpperCase()}', reverse: isArabic), 
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 13)
              ),
              pw.Text(
                DateFormat('dd MMM yyyy').format(request.date).toUpperCase(), 
                style: pw.TextStyle(color: PdfColors.blue100, fontSize: 10)
              ),
            ]
          ),
        ],
      ),
    );
  }
 
  static pw.Widget _buildResultsTable(LabRequest request, List<LabTest> tests, bool isArabic, L10nProvider l10n) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.blue100, width: 0.5),
      children: [
        // Header
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.blue50),
          children: [
            _pCell(PdfUtils.reshape(l10n.translate('test_name_header'), reverse: isArabic), isHeader: true, isArabic: isArabic),
            _pCell(PdfUtils.reshape(l10n.translate('result_header'), reverse: isArabic), isHeader: true, isArabic: isArabic),
            _pCell(PdfUtils.reshape(l10n.translate('unit_header'), reverse: isArabic), isHeader: true, isArabic: isArabic),
            _pCell(PdfUtils.reshape(l10n.translate('normal_range_header'), reverse: isArabic), isHeader: true, isArabic: isArabic),
          ]
        ),
        // Rows
        ...tests.asMap().entries.map((entry) {
          final idx = entry.key;
          final test = entry.value;
          final resultValue = request.results[test.id] ?? '-';
          return pw.TableRow(
            decoration: pw.BoxDecoration(
              color: idx % 2 == 0 ? PdfColors.white : PdfColors.blue50,
            ),
            children: [
              _pCell(PdfUtils.reshape(test.name, reverse: isArabic), isArabic: isArabic),
              _pCell(PdfUtils.reshape(resultValue, reverse: isArabic), isBold: true, isArabic: isArabic),
              _pCell(PdfUtils.reshape(test.unit, reverse: isArabic), isArabic: isArabic),
              _pCell(PdfUtils.reshape(test.normalRange, reverse: isArabic), isArabic: isArabic),
            ]
          );
        }).toList()
      ]
    );
  }

  static pw.Widget _pCell(String text, {bool isHeader = false, bool isBold = false, bool isArabic = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontWeight: (isHeader || isBold) ? pw.FontWeight.bold : pw.FontWeight.normal,
          fontSize: isHeader ? 11 : 10,
          color: isHeader ? accentColor : (isBold ? PdfColors.black : PdfColors.grey900),
        ),
        textAlign: isArabic ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
  }
}
