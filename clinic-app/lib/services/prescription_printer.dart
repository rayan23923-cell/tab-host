import 'dart:async';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' show PaperSize;

import '../models/drug.dart';
import '../models/ticket_template.dart';
import '../providers/clinic_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/ticket_provider.dart';
import '../utils/prescription_pdf.dart';
import '../utils/widget_capture.dart';
import '../widgets/prescription_ticket.dart';
import '../widgets/ticket_renderer.dart';
import 'google_drive_service.dart';
import 'server_print_service.dart';
import 'clinic_system_api_service.dart' show ClinicSystemApiException;

/// One place that prints a prescription, used by "Print & Save" and by reprint from history.
///
/// * Thermal paper: connects to the saved printer by itself if needed, draws the built-in
///   [PrescriptionTicket] (or the Ticket Designer template the doctor picked) off screen and
///   sends it. If no printer can be reached it offers to print a PDF instead of just failing.
/// * A4 / A5: builds the PDF first with [PrescriptionPdf] (so a layout problem shows its real
///   message) and hands the finished bytes to the system print dialog.
/// * Printing through the clinic server (the browser version by default): receipts go to the
///   server's receipt printer and A4/A5 PDFs to its document printer. With no receipt printer on
///   the server, thermal falls back to an A5 PDF (on the server's document printer if it has one).
class PrescriptionPrinter {
  PrescriptionPrinter._();

  /// Collects the doctor/clinic details every layout needs.
  static PrescriptionPrintInfo buildInfo(
    BuildContext context, {
    required String id,
    required String patientName,
    required String age,
    required String sex,
    required String notes,
    required DateTime date,
    required List<Drug> drugs,
    String? doctorName,
  }) {
    final clinic = context.read<ClinicProvider>();
    final user = context.read<PermissionProvider>().currentUser;
    final prefs = user?.preferences ?? const {};
    return PrescriptionPrintInfo(
      id: id,
      patientName: patientName,
      age: age,
      sex: sex,
      notes: notes,
      date: date,
      drugs: drugs,
      clinicName: clinic.name,
      clinicAddress: clinic.address,
      clinicPhone: clinic.phone,
      doctorName: doctorName ?? user?.username ?? '',
      headerText: '${prefs['presc_header_text'] ?? ''}',
      footerText: '${prefs['presc_footer_text'] ?? ''}',
      isArabic: context.read<L10nProvider>().isArabic,
    );
  }

  /// Prints [info]. Returns true when the page was sent to a printer or the print dialog.
  static Future<bool> printPrescription(
    BuildContext context,
    PrescriptionPrintInfo info, {
    String? paperType,
    String? templateId,
  }) async {
    final clinic = context.read<ClinicProvider>();
    var paper = paperType ?? clinic.prescriptionPaperType;
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String ar, String en, {bool error = false}) => messenger?.showSnackBar(SnackBar(
          content: Text(info.tr(ar, en)),
          backgroundColor: error ? Colors.red.shade700 : null,
        ));

    final images = await _doctorImages(context);
    if (!context.mounted) return false;

    final server = ServerPrintService.instance;
    await server.load();
    if (server.enabled) await server.refresh();
    if (!context.mounted) return false;

    if (paper == 'Thermal') {
      if (server.handlesReceipts) {
        // The server's receipt printer: handled by PrinterProvider, nothing to connect here.
      } else if (kIsWeb) {
        paper = 'A5';
        say(
          server.handlesDocuments
              ? 'لا توجد طابعة إيصالات على السيرفر، ستُطبع الوصفة A5 على طابعة السيرفر'
              : 'لا توجد طابعة إيصالات على السيرفر، سيتم الطباعة كـ PDF. أضف طابعة من الإعدادات ← الطباعة ← طابعات السيرفر',
          server.handlesDocuments
              ? 'The server has no receipt printer, printing A5 on the server printer'
              : 'The server has no receipt printer, printing a PDF. Add one in Settings > Printing > Server printers',
        );
      } else {
        final printer = context.read<PrinterProvider>();
        if (!await printer.ensureConnected()) {
          if (!context.mounted) return false;
          final choice = await _askWhenNoPrinter(context, info);
          if (!context.mounted || choice == null) return false;
          if (choice == 'settings') {
            Navigator.pushNamed(context, '/printer');
            return false;
          }
          paper = 'A5';
        }
      }
    }

    final printerProvider = context.read<PrinterProvider>();
    try {
      if (paper == 'Thermal') {
        final ok = await _printThermal(context, info, templateId, images);
        if (ok) {
          say('تم إرسال الوصفة إلى الطابعة', 'Sent to the printer');
        } else {
          final reason = printerProvider.viaServer ? printerProvider.lastServerError : null;
          say(
            reason != null ? 'تعذرت الطباعة عبر السيرفر: $reason' : 'تعذر الإرسال إلى الطابعة، تأكد من تشغيلها واتصالها',
            reason != null ? 'Printing through the server failed: $reason' : 'Could not reach the printer. Check that it is on and connected',
            error: true,
          );
        }
        return ok;
      }
      return await _printPdf(context, info, paper, images);
    } catch (e, s) {
      debugPrint('Prescription print failed: $e\n$s');
      say('تعذرت الطباعة: $e', 'Printing failed: $e', error: true);
      return false;
    }
  }

  static Future<String?> _askWhenNoPrinter(BuildContext context, PrescriptionPrintInfo info) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(info.tr('الطابعة غير متصلة', 'Printer not connected')),
        content: Text(info.tr(
            'لم يتم العثور على الطابعة الحرارية. يمكنك الاتصال بها من إعدادات الطابعة، أو طباعة الوصفة كملف PDF الآن.',
            'The receipt printer could not be reached. Connect it in printer settings, or print the prescription as a PDF now.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(info.tr('إلغاء', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'settings'), child: Text(info.tr('إعدادات الطابعة', 'Printer settings'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'pdf'), child: Text(info.tr('طباعة PDF', 'Print PDF'))),
        ],
      ),
    );
  }

  static Future<bool> _printThermal(
    BuildContext context,
    PrescriptionPrintInfo info,
    String? templateId,
    _DoctorImages images,
  ) async {
    final printer = context.read<PrinterProvider>();
    final tickets = context.read<TicketProvider>();
    final width = printer.paperSize == PaperSize.mm80 ? 576.0 : 384.0;

    // A template the doctor explicitly picked (or designed as the prescription template) wins;
    // otherwise the built-in layout is used, so nothing has to be designed first.
    TicketTemplate? template = templateId != null ? tickets.templates[templateId] : null;
    final effective = tickets.getEffectiveTemplate(TicketTemplateType.prescription);
    if (template == null && effective != null && effective.id != 'default_prescription') template = effective;

    final Widget ticket = template != null
        ? TicketRenderer(template: template, data: _ticketData(info), headerText: info.headerText, footerText: info.footerText)
        : PrescriptionTicket(info: info, width: width, headerImage: images.header, footerImage: images.footer);

    for (final b in [images.header, images.footer]) {
      if (b != null) {
        try {
          await precacheImage(MemoryImage(b), context);
        } catch (_) {}
      }
    }
    if (!context.mounted) return false;

    final png = await _renderOffscreen(context, ticket);
    if (png == null) throw StateError('Could not draw the prescription');
    return printer.printReceiptImage(png);
  }

  /// Draws [child] outside the visible screen for a moment and returns it as PNG.
  static Future<Uint8List?> _renderOffscreen(BuildContext context, Widget child) async {
    final key = GlobalKey();
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -10000,
        top: 0,
        child: IgnorePointer(
          child: RepaintBoundary(
            key: key,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.noScaling),
              child: Material(color: Colors.white, child: child),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      return await captureBoundaryPng(key, pixelRatio: 2.0);
    } finally {
      entry.remove();
    }
  }

  static Map<String, String> _ticketData(PrescriptionPrintInfo info) {
    final meds = StringBuffer();
    for (var i = 0; i < info.drugs.length; i++) {
      meds.write('${i + 1}. ${info.drugs[i].name}\n   ${info.drugs[i].instructions}\n');
    }
    return {
      'id': info.id,
      'patient': info.patientName,
      'age': info.age,
      'sex': info.sex,
      'age_sex': '${info.age} / ${info.sex}',
      'notes': info.notes,
      'medications': meds.toString(),
      'medications_list': info.drugs.map((d) => '• ${d.name}\n  (${d.instructions})').join('\n\n'),
      'date': DateFormat('dd/MM/yyyy HH:mm').format(info.date),
      'doctor': info.doctorName,
    };
  }

  static Future<bool> _printPdf(
    BuildContext context,
    PrescriptionPrintInfo info,
    String paper,
    _DoctorImages images,
  ) async {
    final clinic = context.read<ClinicProvider>();
    final user = context.read<PermissionProvider>().currentUser;
    final style = '${user?.preferences['presc_style'] ?? clinic.prescriptionTemplate}';

    final bytes = await PrescriptionPdf.build(
      info: info,
      paperType: paper,
      style: style,
      headerImage: images.header ?? _readLocal(clinic.headerLogoPath),
      footerImage: images.footer ?? _readLocal(clinic.footerLogoPath),
      logo: _readLocal(clinic.logoPath),
      signature: _readLocal(clinic.signaturePath),
    );

    final server = ServerPrintService.instance;
    if (server.handlesDocuments) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      try {
        await server.printPdf(bytes, paper: paper == 'A4' ? 'A4' : 'A5', title: 'Prescription ${info.shortId}');
        messenger?.showSnackBar(SnackBar(
          content: Text(info.tr('تم إرسال الوصفة إلى طابعة السيرفر (${server.documentPrinter?.name ?? ''})', 'Sent to the server printer (${server.documentPrinter?.name ?? ''})')),
        ));
        return true;
      } catch (e) {
        final reason = e is ClinicSystemApiException ? e.message : '$e';
        messenger?.showSnackBar(SnackBar(
          content: Text(info.tr('تعذرت الطباعة عبر السيرفر ($reason)، سيُفتح مربع الطباعة', 'The server could not print ($reason); opening the print dialog')),
          backgroundColor: Colors.orange.shade800,
        ));
      }
    }

    return Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'Prescription_${info.shortId}',
      format: paper == 'A4' ? PdfPageFormat.a4 : PdfPageFormat.a5,
    );
  }

  static Uint8List? _readLocal(String? path) {
    if (kIsWeb || path == null || path.isEmpty) return null;
    try {
      final f = File(path);
      return f.existsSync() ? f.readAsBytesSync() : null;
    } catch (_) {
      return null;
    }
  }

  /// The doctor's own letterhead/footer pictures. They live on Google Drive, which the clinic's
  /// network may not reach, so each download gets a few seconds at most.
  static Future<_DoctorImages> _doctorImages(BuildContext context) async {
    final prefs = context.read<PermissionProvider>().currentUser?.preferences ?? const {};
    final headerId = prefs['presc_header_image'];
    final footerId = prefs['presc_footer_image'];
    if (headerId == null && footerId == null) return const _DoctorImages();
    final drive = GoogleDriveService();
    Future<Uint8List?> get(dynamic id) async {
      if (id == null || '$id'.isEmpty) return null;
      try {
        return await drive.downloadFileBytes('$id').timeout(const Duration(seconds: 6));
      } catch (e) {
        debugPrint('Doctor print image $id not loaded: $e');
        return null;
      }
    }

    final results = await Future.wait([get(headerId), get(footerId)]);
    return _DoctorImages(header: results[0], footer: results[1]);
  }
}

class _DoctorImages {
  final Uint8List? header;
  final Uint8List? footer;
  const _DoctorImages({this.header, this.footer});
}
