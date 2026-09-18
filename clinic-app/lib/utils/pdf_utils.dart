import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import 'package:characters/characters.dart';
import 'arabic_helper.dart';
import 'number_formatter.dart';
import '../models/xray_request.dart';
import '../models/lab_request.dart';

class PdfUtils {
  static pw.Font? _arabicFont;
  static pw.Font? _arabicBoldFont;

  static pw.ThemeData? _pdfTheme;
  // Must stay true: pw.Font.helvetica() (the fallback below) has zero Arabic glyph coverage, so
  // disabling this makes every Arabic PDF render blank/missing-glyph boxes rather than text.
  // Cairo loads from local assets (assets/fonts/Cairo-{Regular,Bold}.ttf, bundled in pubspec.yaml)
  // if the PdfGoogleFonts network fetch fails, so this works offline too.
  static bool useCustomFonts = true;

  /// Loads fonts from assets. Should be called at app startup or first use.
  static Future<void> init() async {
     if (_pdfTheme != null) return;
     await getPdfTheme();
  }

  /// Loads the font from assets and returns a ThemeData.
  static Future<pw.ThemeData> getPdfTheme() async {
    if (_pdfTheme != null) return _pdfTheme!;

    if (!useCustomFonts) {
      debugPrint('PdfUtils: useCustomFonts is false, using standard fonts');
      _arabicFont = pw.Font.helvetica();
      _arabicBoldFont = pw.Font.helveticaBold();
    } else {
      try {
        debugPrint('PdfUtils: Attempting to load Cairo fonts via PdfGoogleFonts...');
        
        try {
          // Cairo is generally more robust for modern Arabic UI/PDF
          _arabicFont = await PdfGoogleFonts.cairoRegular();
          _arabicBoldFont = await PdfGoogleFonts.cairoBold();
          debugPrint('PdfUtils: Cairo fonts loaded via PdfGoogleFonts');
        } catch (e) {
          debugPrint('PdfUtils: PdfGoogleFonts failed, trying local assets: $e');
          
          // Fallback to local Cairo
          try {
            final regularData = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
            _arabicFont = pw.Font.ttf(regularData);
            
            final boldData = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
            _arabicBoldFont = pw.Font.ttf(boldData);
            debugPrint('PdfUtils: Local Cairo fallback fonts loaded');
          } catch (e2) {
             debugPrint('PdfUtils: Local fallback also failed: $e2');
          }
        }
      } catch (e) {
        debugPrint('PdfUtils: Critical error in getPdfTheme: $e');
      }
    }

    // Final fallback if both failed
    _arabicFont ??= pw.Font.helvetica();
    _arabicBoldFont ??= pw.Font.helveticaBold();

    _pdfTheme = pw.ThemeData.withFont(
      base: _arabicFont!,
      bold: _arabicBoldFont!,
      fontFallback: [_arabicFont!, _arabicBoldFont!],
    );

    return _pdfTheme!;
  }

  static Future<pw.Font> getArabicFont() async {
    if (_arabicFont == null) {
      await getPdfTheme();
    }
    return _arabicFont!;
  }

  static String _cleanString(String input) {
    if (input.isEmpty) return "";
    
    // DEFINTIVE FIX: Filter characters and ensure valid UTF-8
    try {
      final buffer = StringBuffer();
      for (int rune in input.runes) {
        // Allow common printable ASCII, Arabic Range, and common symbols.
        // Skip Surrogates (D800-DFFF) which cause PDF layout issues.
        if ((rune >= 32 && rune < 0xD800) || (rune > 0xDFFF && rune <= 0x10FFFF)) {
          buffer.writeCharCode(rune);
        } else if (rune == 10 || rune == 13 || rune == 9) { // \n, \r, \t
          buffer.writeCharCode(rune);
        }
      }
      return buffer.toString();
    } catch (e) {
      debugPrint('PdfUtils: _cleanString error: $e');
      // Emergency fallback: keep only standard keyboard characters
      return input.replaceAll(RegExp(r'[^\x20-\x7E\u0600-\u06FF\n\r\t]'), '');
    }
  }

  static String reshape(String input, {bool reverse = true}) {
    input = _cleanString(input);
    if (input.isEmpty) return "";
    
    // REGEX for Arabic character ranges (Basic, Extended, Presentation Forms)
    final arabicRegex = RegExp(
      r'[\u{0600}-\u{06FF}\u{0750}-\u{077F}\u{08A0}-\u{08FF}\u{FB50}-\u{FDFF}\u{FE70}-\u{FEFF}]',
      unicode: true,
    );

    if (!arabicRegex.hasMatch(input)) {
        return input;
    }

    final lines = input.split('\n');
    final reshapedLines = <String>[];

    for (var line in lines) {
      if (line.isEmpty) {
        reshapedLines.add("");
        continue;
      }

      // Split into segments of Arabic and non-Arabic.
      // High-precision segmenting to keep words and punctuation intact.
      final segmentRegex = RegExp(
        r'([\u{0600}-\u{06FF}\u{0750}-\u{077F}\u{08A0}-\u{08FF}\u{FB50}-\u{FDFF}\u{FE70}-\u{FEFF}]+|[^\u{0600}-\u{06FF}\u{0750}-\u{077F}\u{08A0}-\u{08FF}\u{FB50}-\u{FDFF}\u{FE70}-\u{FEFF}]+)',
        unicode: true,
      );
      
      final matches = segmentRegex.allMatches(line);
      final List<String> segments = [];

      for (final match in matches) {
        final segment = match.group(0)!;
        if (arabicRegex.hasMatch(segment)) {
          // Arabic segments MUST be reshaped AND reversed internally 
          // to connect correctly and flow Right-to-Left in an LTR container.
          segments.add(ArabicHelper.reshape(segment, reverse: true));
        } else {
          // Non-Arabic segments (English, numbers, punctuation) are kept in original character order.
          segments.add(segment);
        }
      }

      // CRITICAL FIX: To maintain correct RTL word order in an LTR container, 
      // we must reverse the order of the segments list.
      // Example: "Patient: محمد" -> Segments ["Patient: ", "محمد"] -> Reshaped ["Patient: ", "دمحم"] 
      // -> Reversed segments ["دمحم", "Patient: "] -> Result "دمحمPatient: " 
      // -> Visual LTR: "محمد Patient: " (Correct RTL flow).
      reshapedLines.add(segments.reversed.join(''));
    }

    return reshapedLines.join('\n');
  }

  /// Safely get a substring using characters to avoid breaking surrogate pairs (Emojis)
  /// and handling out of range indices gracefully.
  static String safeSubstring(String input, int start, [int? length]) {
    if (input.isEmpty) return "";
    final chars = Characters(input);
    final totalLen = chars.length;

    int actualStart = start < 0 ? totalLen + start : start;
    if (actualStart < 0) actualStart = 0;
    if (actualStart >= totalLen) return "";

    int actualTake = length ?? totalLen;
    if (actualTake < 0) actualTake = 0;

    return chars.skip(actualStart).take(actualTake).toString();
  }

  /// Get the end of a string safely (e.g. for IDs)
  static String safeGetEnd(String input, int count) {
    if (input.isEmpty) return "";
    final chars = Characters(input);
    if (chars.length <= count) return input;
    return chars.takeLast(count).toString();
  }

  static pw.Widget buildHeader({
    required String clinicName,
    String? clinicAddress,
    String? clinicPhone,
    pw.MemoryImage? logo,
    required bool isArabic,
    String? barcodeData,
    String? headerText,
  }) {
    return pw.Column(
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: isArabic 
            ? [
                if (barcodeData != null)
                  pw.Container(
                    width: 80,
                    height: 40,
                    child: pw.BarcodeWidget(
                      barcode: pw.Barcode.code128(),
                      data: barcodeData,
                      drawText: true,
                      textStyle: pw.TextStyle(fontSize: 7),
                    ),
                  ),
                pw.Expanded(
                  child: pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          reshape(clinicName, reverse: true), 
                          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                        ),
                        if (clinicAddress != null) 
                          pw.Text(reshape(clinicAddress, reverse: true), style: const pw.TextStyle(fontSize: 8)),
                        if (clinicPhone != null) 
                          pw.Text(reshape(clinicPhone, reverse: true), style: const pw.TextStyle(fontSize: 8)),
                        if (headerText != null && headerText.isNotEmpty)
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 4),
                            child: pw.Text(reshape(headerText, reverse: true), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
                          ),
                      ],
                    ),
                  ),
                ),
                if (logo != null) pw.Image(logo, width: 60, height: 60),
              ]
            : [
                if (logo != null) pw.Image(logo, width: 60, height: 60),
                pw.Expanded(
                  child: pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          clinicName, 
                          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                        ),
                        if (clinicAddress != null) 
                          pw.Text(clinicAddress, style: const pw.TextStyle(fontSize: 8)),
                        if (clinicPhone != null) 
                          pw.Text(clinicPhone, style: const pw.TextStyle(fontSize: 8)),
                        if (headerText != null && headerText.isNotEmpty)
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 4),
                            child: pw.Text(headerText, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
                          ),
                      ],
                    ),
                  ),
                ),
                if (barcodeData != null)
                  pw.Container(
                    width: 80,
                    height: 40,
                    child: pw.BarcodeWidget(
                      barcode: pw.Barcode.code128(),
                      data: barcodeData,
                      drawText: true,
                      textStyle: pw.TextStyle(fontSize: 7),
                    ),
                  ),
              ],
        ),
        pw.SizedBox(height: 5),
        pw.Divider(thickness: 1, color: PdfColors.blue900),
        pw.SizedBox(height: 10),
      ],
    );
  }

  static pw.Widget buildFooter({
    required int pageNumber,
    required int totalPages,
    required bool isArabic,
    String? footerText,
    pw.MemoryImage? footerImage,
  }) {
    return pw.Column(
      children: [
        pw.Divider(thickness: 0.5, color: PdfColors.grey400),
        if (footerImage != null)
          pw.Container(
            height: 40,
            width: double.infinity,
            alignment: pw.Alignment.center,
            child: pw.Image(footerImage, fit: pw.BoxFit.contain),
          ),
        if (footerText != null && footerText.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Text(reshape(footerText, reverse: isArabic), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
          ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: isArabic 
            ? [
                pw.Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
                  style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
                ),
                pw.Text(
                  reshape(isArabic ? 'صفحة $pageNumber من $totalPages' : 'Page $pageNumber of $totalPages', reverse: true),
                  style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)
                ),
              ]
            : [
                pw.Text(
                  'Page $pageNumber of $totalPages',
                  style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)
                ),
                pw.Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
                  style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
                ),
              ],
        ),
      ],
    );
  }

  static Future<pw.Document> buildAccountantReceipt({
    required String patientName,
    required String serviceName,
    required double totalAmount,
    required double paidAmount,
    required DateTime date,
    required String currency,
    required bool isArabic,
    String? clinicName,
    String? clinicAddress,
    String? clinicPhone,
    pw.MemoryImage? logo,
    List<Map<String, String>>? details,
    bool isA4 = true,
  }) async {
    final pdf = pw.Document();
    final theme = await getPdfTheme();
    
    // Clean all input strings FIRST
    patientName = _cleanString(patientName);
    serviceName = _cleanString(serviceName);
    currency = _cleanString(currency);
    clinicName = _cleanString(clinicName ?? '');
    clinicAddress = _cleanString(clinicAddress ?? '');
    clinicPhone = _cleanString(clinicPhone ?? '');
    
    pdf.addPage(
      pw.Page(
        pageFormat: isA4 ? PdfPageFormat.a4 : const PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 2 * PdfPageFormat.mm),
        theme: theme,
        textDirection: pw.TextDirection.ltr, // Always use LTR for manual reshaping/reversal
        build: (pw.Context context) {

          if (isA4) {
             return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (clinicName!.isNotEmpty)
                  buildHeader(
                    clinicName: clinicName,
                    clinicAddress: clinicAddress,
                    clinicPhone: clinicPhone,
                    logo: logo,
                    isArabic: isArabic,
                  ),
                
                pw.Center(
                  child: pw.Text(
                    reshape(isArabic ? 'وصل استلام مالي' : 'Payment Receipt', reverse: isArabic),
                    style: pw.TextStyle(font: _arabicBoldFont, fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                  ),
                ),
                pw.SizedBox(height: 10),
                
                pw.SizedBox(height: 5),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: isArabic 
                    ? [
                        pw.Text(
                          DateFormat('yyyy-MM-dd HH:mm').format(date),
                          style: pw.TextStyle(font: _arabicFont, fontSize: 9, color: PdfColors.grey700),
                        ),
                        pw.Text(
                          '${reshape(isArabic ? 'المريض' : 'Patient', reverse: true)}: ${reshape(patientName, reverse: true)}',
                          style: pw.TextStyle(font: _arabicFont, fontSize: 11),
                        ),
                      ]
                    : [
                        pw.Text(
                          'Patient: ${reshape(patientName, reverse: true)}',
                          style: pw.TextStyle(font: _arabicFont, fontSize: 11),
                        ),
                        pw.Text(
                          DateFormat('yyyy-MM-dd HH:mm').format(date),
                          style: pw.TextStyle(font: _arabicFont, fontSize: 9, color: PdfColors.grey700),
                        ),
                      ],
                ),
                pw.SizedBox(height: 15),
                
                // Service Table-like structure
                pw.Container(
                  decoration: const pw.BoxDecoration(
                    color: PdfColors.grey100,
                    borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
                  ),
                  padding: const pw.EdgeInsets.all(8),
                  child: pw.Column(
                    crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        reshape(isArabic ? 'الخدمة / التفاصيل' : 'Service / Details', reverse: isArabic),
                        style: pw.TextStyle(font: _arabicBoldFont, fontWeight: pw.FontWeight.bold, fontSize: 10),
                      ),
                      pw.Divider(thickness: 0.5),
                      pw.Text(
                        reshape(serviceName, reverse: isArabic),
                        style: pw.TextStyle(font: _arabicFont, fontSize: 12),
                      ),
                    ],
                  ),
                ),

                if (details != null && details.isNotEmpty) ...[
                  pw.SizedBox(height: 10),
                  ...details.map((item) {
                    return pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(
                            reshape(item['name'] ?? '', reverse: isArabic),
                            style: pw.TextStyle(font: _arabicFont, fontSize: 10),
                          ),
                          pw.Text(
                            item['qty'] ?? '',
                            style: pw.TextStyle(font: _arabicFont, fontSize: 10),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
                
                pw.SizedBox(height: 20),
                pw.Divider(thickness: 1),
                
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: isArabic 
                    ? [
                        pw.Text(
                          '${formatCurrency(totalAmount)} $currency', 
                          style: pw.TextStyle(font: _arabicBoldFont, fontWeight: pw.FontWeight.bold, fontSize: 12),
                        ),
                        pw.Text(
                          reshape(isArabic ? 'المبلغ الإجمالي' : 'Total Amount', reverse: true),
                          style: pw.TextStyle(font: _arabicBoldFont, fontSize: 12),
                        ),
                      ]
                    : [
                        pw.Text(
                          'Total Amount',
                          style: pw.TextStyle(font: _arabicBoldFont, fontSize: 12),
                        ),
                        pw.Text(
                          '${formatCurrency(totalAmount)} $currency', 
                          style: pw.TextStyle(font: _arabicBoldFont, fontWeight: pw.FontWeight.bold, fontSize: 12),
                        ),
                      ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: isArabic 
                    ? [
                        pw.Text(
                          '${formatCurrency(paidAmount)} $currency', 
                          style: pw.TextStyle(font: _arabicBoldFont, fontWeight: pw.FontWeight.bold, color: PdfColors.green, fontSize: 14),
                        ),
                        pw.Text(
                          reshape(isArabic ? 'المبلغ المدفوع' : 'Paid Amount', reverse: true),
                          style: pw.TextStyle(font: _arabicBoldFont, fontSize: 12),
                        ),
                      ]
                    : [
                        pw.Text(
                          'Paid Amount',
                          style: pw.TextStyle(font: _arabicBoldFont, fontSize: 12),
                        ),
                        pw.Text(
                          '${formatCurrency(paidAmount)} $currency', 
                          style: pw.TextStyle(font: _arabicBoldFont, fontWeight: pw.FontWeight.bold, color: PdfColors.green, fontSize: 14),
                        ),
                      ],
                ),
                
                if (totalAmount - paidAmount > 0)
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: isArabic 
                      ? [
                          pw.Text(
                            '${formatCurrency(totalAmount - paidAmount)} $currency', 
                            style: pw.TextStyle(font: _arabicBoldFont, fontSize: 11, color: PdfColors.red),
                          ),
                          pw.Text(
                            reshape(isArabic ? 'المتبقي' : 'Remaining', reverse: true),
                            style: pw.TextStyle(font: _arabicFont, fontSize: 11, color: PdfColors.red),
                          ),
                        ]
                      : [
                          pw.Text(
                            'Remaining',
                            style: pw.TextStyle(font: _arabicFont, fontSize: 11, color: PdfColors.red),
                          ),
                          pw.Text(
                            '${formatCurrency(totalAmount - paidAmount)} $currency', 
                            style: pw.TextStyle(font: _arabicBoldFont, fontSize: 11, color: PdfColors.red),
                          ),
                        ],
                  ),

                pw.Spacer(),
                pw.Center(
                  child: pw.Text(
                    reshape(isArabic ? 'شكراً لزيارتكم' : 'Thank you for your visit!', reverse: isArabic), 
                    style: pw.TextStyle(font: _arabicFont, fontSize: 10, fontStyle: pw.FontStyle.italic),
                  ),
                ),
                buildFooter(pageNumber: 1, totalPages: 1, isArabic: isArabic),
              ],
            );
          } else {
            // COMPACT THERMAL VERSION
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logo != null) pw.Image(logo, width: 30, height: 30),
                pw.Text(
                  reshape(clinicName!.isNotEmpty ? clinicName : (isArabic ? 'عيادة' : 'Clinic'), reverse: isArabic),
                  style: pw.TextStyle(font: _arabicBoldFont, fontSize: 10, fontWeight: pw.FontWeight.bold),
                ),
                if (clinicAddress!.isNotEmpty)
                   pw.Text(reshape(clinicAddress, reverse: isArabic), style: const pw.TextStyle(fontSize: 6)),
                if (clinicPhone!.isNotEmpty)
                   pw.Text(reshape(clinicPhone, reverse: isArabic), style: const pw.TextStyle(fontSize: 6)),
                
                pw.SizedBox(height: 4),
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 0.5), bottom: pw.BorderSide(width: 0.5))),
                  child: pw.Center(
                    child: pw.Text(
                      reshape(isArabic ? 'وصل استلام' : 'Payment Receipt', reverse: isArabic),
                      style: pw.TextStyle(font: _arabicBoldFont, fontSize: 10, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ),
                pw.SizedBox(height: 4),
                
                pw.Table(
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1),
                    1: const pw.FlexColumnWidth(2),
                  },
                  children: [
                    _thermalTableRow(isArabic ? 'المريض' : 'Patient', patientName, isArabic),
                    _thermalTableRow(isArabic ? 'التاريخ' : 'Date', DateFormat('yyyy-MM-dd HH:mm').format(date), isArabic),
                  ],
                ),
                pw.Divider(thickness: 0.2),
                pw.Table(
                   columnWidths: {
                    0: const pw.FlexColumnWidth(1),
                    1: const pw.FlexColumnWidth(2),
                  },
                  children: [
                    _thermalTableRow(isArabic ? 'الخدمة' : 'Service', serviceName, isArabic),
                    if (details != null && details.isNotEmpty)
                      ...details.map((item) => _thermalTableRow(item['name'] ?? '', item['qty'] ?? '', isArabic)),
                  ],
                ),
                
                pw.Divider(thickness: 0.5),
                pw.Table(
                   columnWidths: {
                    0: const pw.FlexColumnWidth(1),
                    1: const pw.FlexColumnWidth(2),
                  },
                  children: [
                    _thermalTableRow(isArabic ? 'الإجمالي' : 'Total', '${formatCurrency(totalAmount)} $currency', isArabic, bold: true),
                    _thermalTableRow(isArabic ? 'المدفوع' : 'Paid', '${formatCurrency(paidAmount)} $currency', isArabic, bold: true),
                    if (totalAmount - paidAmount > 0)
                      _thermalTableRow(isArabic ? 'المتبقي' : 'Balance', '${formatCurrency(totalAmount - paidAmount)} $currency', isArabic, bold: true),
                  ],
                ),
                
                pw.SizedBox(height: 8),
                pw.Text(
                  reshape(isArabic ? 'شكراً لزيارتكم' : 'Thank you!', reverse: isArabic), 
                  style: pw.TextStyle(font: _arabicFont, fontSize: 8, fontStyle: pw.FontStyle.italic),
                ),
              ],
            );
          }
        },
      ),
    );
    return pdf;
  }

  static pw.TableRow _thermalTableRow(String label, String value, bool isArabic, {bool bold = false}) {
    final style = pw.TextStyle(fontSize: 8, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    return pw.TableRow(
      children: isArabic 
      ? [
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1), child: pw.Text(reshape(value, reverse: true), style: style, textAlign: pw.TextAlign.left)),
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1), child: pw.Text('${reshape(label, reverse: true)}:', style: style, textAlign: pw.TextAlign.right)),
        ]
      : [
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1), child: pw.Text('$label:', style: style, textAlign: pw.TextAlign.left)),
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1), child: pw.Text(reshape(value, reverse: true), style: style, textAlign: pw.TextAlign.right)),
        ]
    );
  }

  static Future<pw.Document> buildIncomingReport({
    required List<dynamic> requests,
    required String currency,
    required bool isArabic,
    required String filterInfo,
    String? clinicName,
    String? clinicAddress,
    String? clinicPhone,
    pw.MemoryImage? logo,
  }) async {
    final pdf = pw.Document();
    final theme = await getPdfTheme();
    
    // Clean all input strings FIRST
    currency = _cleanString(currency);
    filterInfo = _cleanString(filterInfo);
    clinicName = _cleanString(clinicName ?? '');
    clinicAddress = _cleanString(clinicAddress ?? '');
    clinicPhone = _cleanString(clinicPhone ?? '');
    
    // Calculate totals
    double totalExpected = 0;
    double totalPaid = 0;
    for (var r in requests) {
      totalExpected += r is XRayRequest ? r.totalPrice : (r as LabRequest).totalPrice;
      totalPaid += r is XRayRequest ? r.paidAmount : (r as LabRequest).paidAmount;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        textDirection: pw.TextDirection.ltr, // Re-enable as LTR to ensure consistent base direction
        header: (context) => pw.Column(
          children: [
            if (clinicName!.isNotEmpty)
              buildHeader(
                clinicName: clinicName,
                clinicAddress: clinicAddress,
                clinicPhone: clinicPhone,
                logo: logo,
                isArabic: isArabic,
              ),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: isArabic 
                ? [
                    pw.Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()), 
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                    pw.Text(
                      reshape(isArabic ? 'تقرير الواردات' : 'Incoming Requests Report', reverse: true),
                      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                    ),
                  ]
                : [
                    pw.Text(
                      'Incoming Requests Report',
                      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                    ),
                    pw.Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()), 
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  ],
            ),
            pw.SizedBox(height: 5),
            pw.Row(
              children: [
                pw.Text('${reshape(isArabic ? 'الفلتر' : 'Filter', reverse: isArabic)}: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text(reshape(filterInfo, reverse: isArabic), style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
            pw.Divider(thickness: 0.5),
            pw.SizedBox(height: 10),
          ],
        ),
        footer: (context) => buildFooter(
          pageNumber: context.pageNumber,
          totalPages: context.pagesCount,
          isArabic: isArabic,
        ),
        build: (pw.Context context) {
          return [
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: isArabic 
                    ? [
                        _tableCell(isArabic ? 'المدفوع' : 'Paid', isHeader: true, isArabic: isArabic),
                        _tableCell(isArabic ? 'الإجمالي' : 'Total', isHeader: true, isArabic: isArabic),
                        _tableCell(isArabic ? 'التفاصيل' : 'Details', isHeader: true, isArabic: isArabic),
                        _tableCell(isArabic ? 'القسم' : 'Dept', isHeader: true, isArabic: isArabic),
                        _tableCell(isArabic ? 'المريض' : 'Patient', isHeader: true, isArabic: isArabic),
                        _tableCell(isArabic ? 'التاريخ' : 'Date', isHeader: true, isArabic: isArabic),
                      ]
                    : [
                        _tableCell('Date', isHeader: true, isArabic: false),
                        _tableCell('Patient', isHeader: true, isArabic: false),
                        _tableCell('Dept', isHeader: true, isArabic: false),
                        _tableCell('Details', isHeader: true, isArabic: false),
                        _tableCell('Total', isHeader: true, isArabic: false),
                        _tableCell('Paid', isHeader: true, isArabic: false),
                      ],
                ),
                ...requests.map((r) {
                  final isXray = r is XRayRequest;
                  final String patientName = isXray ? r.patientName : (r as LabRequest).patientName;
                  final String dept = isXray ? (isArabic ? 'أشعة' : 'X-Ray') : (isArabic ? 'مختبر' : 'Lab');
                  final String details = isXray ? r.xrayTypeName : '${(r as LabRequest).testIds.length} Tests';
                  final String date = DateFormat('MM-dd HH:mm').format(isXray ? r.date : (r as LabRequest).date);
                  final double total = isXray ? r.totalPrice : (r as LabRequest).totalPrice;
                  final double paid = isXray ? r.paidAmount : (r as LabRequest).paidAmount;

                  final List<pw.Widget> cells = [
                    _tableCell(date, isArabic: isArabic),
                    _tableCell(patientName, isArabic: isArabic),
                    _tableCell(dept, isArabic: isArabic),
                    _tableCell(details, isArabic: isArabic),
                    _tableCell(formatCurrency(total), isArabic: isArabic),
                    _tableCell(formatCurrency(paid), isArabic: isArabic),
                  ];

                  return pw.TableRow(
                    children: isArabic ? cells.reversed.toList() : cells,
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 20),
            pw.Container(
              alignment: isArabic ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
              child: pw.Container(
                width: 200,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.TableBorder.all(color: PdfColors.blue900, width: 1),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(reshape(isArabic ? 'إجمالي المتوقع' : 'Total Expected', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        pw.Text('${formatCurrency(totalExpected)} $currency', style: const pw.TextStyle(fontSize: 10)),
                      ],
                    ),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(reshape(isArabic ? 'إجمالي المدفوع' : 'Total Paid', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: PdfColors.green)),
                        pw.Text('${formatCurrency(totalPaid)} $currency', style: const pw.TextStyle(fontSize: 10, color: PdfColors.green)),
                      ],
                    ),
                    pw.Divider(thickness: 0.5),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(reshape(isArabic ? 'المتبقي' : 'Remaining', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11, color: PdfColors.red)),
                        pw.Text('${formatCurrency(totalExpected - totalPaid)} $currency', style: const pw.TextStyle(fontSize: 11, color: PdfColors.red)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ];
        },
      ),
    );
    return pdf;
  }

  static pw.Widget _tableCell(String text, {bool isHeader = false, required bool isArabic, String? debugLabel}) {
    final cleaned = _cleanString(text);
    final reshaped = reshape(cleaned, reverse: isArabic);
    
    if (debugLabel != null && kDebugMode) {
      debugPrint('PdfUtils: _tableCell [$debugLabel] original: "$text", cleaned: "$cleaned", reshaped: "$reshaped"');
    }

    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(
        reshaped,
        style: pw.TextStyle(
          font: isHeader ? _arabicBoldFont : _arabicFont,
          fontSize: 9,
          fontWeight: isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
        textAlign: isArabic ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
  }
}

