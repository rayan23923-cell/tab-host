import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../services/clinic_system_api_service.dart' show ClinicSystemApiException;
import '../services/server_print_service.dart';

/// Drop-in for [Printing.layoutPdf] that prints A4/A5 pages on the clinic server's document
/// printer when this device prints through the server (the browser version, by default).
/// Receipt-sized PDFs go to the server's thermal printer. Any failure falls back to the normal
/// print dialog, so nothing is lost.
class AppPrinting {
  AppPrinting._();

  /// Why the last attempt through the server failed, if it did (for a message to the user).
  static String? lastServerError;

  static Future<bool> layoutPdf({
    required FutureOr<Uint8List> Function(PdfPageFormat format) onLayout,
    String name = 'Document',
    PdfPageFormat format = PdfPageFormat.standard,
  }) async {
    final server = ServerPrintService.instance;
    await server.load();
    if (server.enabled) await server.refresh();
    if (server.handlesDocuments || server.handlesReceipts) {
      Uint8List? bytes;
      try {
        bytes = await onLayout(format);
        final paper = paperOf(bytes);
        // Each page size goes to the printer made for it: A4/A5 to the document printer,
        // receipts and labels to the thermal printer (the server draws them for it).
        if (paper != null && server.handlesDocuments) {
          await server.printPdf(bytes, paper: paper, title: name);
          lastServerError = null;
          return true;
        }
        if (paper == null && server.handlesReceipts) {
          await server.printReceiptPdf(bytes, title: name);
          lastServerError = null;
          return true;
        }
      } catch (e) {
        lastServerError = e is ClinicSystemApiException ? e.message : '$e';
        debugPrint('AppPrinting: the server could not print "$name": $e');
      }
      if (bytes != null) {
        final b = bytes;
        return Printing.layoutPdf(onLayout: (_) async => b, name: name, format: format);
      }
    }
    return Printing.layoutPdf(onLayout: onLayout, name: name, format: format);
  }

  /// 'A4' or 'A5' for a page that fits a document printer, null for receipt/label sizes.
  static String? paperOf(Uint8List pdf) {
    final size = ServerPrintService.pdfPageSize(pdf);
    if (size == null) return 'A4';
    final shortSide = size.$1 < size.$2 ? size.$1 : size.$2;
    if (shortSide < 380) return null; // receipts (≈164-226 pt) and labels
    return shortSide < 500 ? 'A5' : 'A4';
  }
}
