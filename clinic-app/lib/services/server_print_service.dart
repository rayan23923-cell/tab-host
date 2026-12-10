import 'dart:convert';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' as esc_pos;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'clinic_system_api_service.dart';
import 'printer_service.dart';

/// A printer attached to the clinic server machine (USB, Bluetooth, Windows printer or network).
class ServerPrinterInfo {
  final String id;
  final String name;
  final String kind;
  final String address;
  /// `receipt` (thermal paper) or `document` (A4/A5).
  final String role;
  final int paperWidth;
  /// Blank lines after a receipt before the cut.
  final int feedLines;

  const ServerPrinterInfo({
    required this.id,
    required this.name,
    required this.kind,
    required this.address,
    required this.role,
    required this.paperWidth,
    this.feedLines = 3,
  });

  ServerPrinterInfo copyWith({int? paperWidth, int? feedLines, String? name}) => ServerPrinterInfo(
        id: id,
        name: name ?? this.name,
        kind: kind,
        address: address,
        role: role,
        paperWidth: paperWidth ?? this.paperWidth,
        feedLines: feedLines ?? this.feedLines,
      );

  bool get isReceipt => role == ServerPrintService.roleReceipt;

  esc_pos.PaperSize get paperSize => paperWidth <= 60 ? esc_pos.PaperSize.mm58 : esc_pos.PaperSize.mm80;

  factory ServerPrinterInfo.fromJson(Map<String, dynamic> j) => ServerPrinterInfo(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        kind: '${j['kind'] ?? ''}',
        address: '${j['address'] ?? ''}',
        role: '${j['role'] ?? ServerPrintService.roleReceipt}',
        paperWidth: (j['paperWidth'] as num?)?.toInt() ?? 80,
        feedLines: (j['feedLines'] as num?)?.toInt() ?? 3,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'address': address,
        'role': role,
        'paperWidth': paperWidth,
        'feedLines': feedLines,
      };
}

/// One way the server can reach printers ("network", "system", "serial", "bluetooth", "usb").
class ServerPrinterTransport {
  final String kind;
  final String labelAr;
  final String labelEn;
  final bool supportsPdf;
  const ServerPrinterTransport(this.kind, this.labelAr, this.labelEn, this.supportsPdf);
}

class ServerPrintJob {
  final String at;
  final String printerName;
  final String title;
  final bool ok;
  final String? message;
  final String? by;
  const ServerPrintJob(this.at, this.printerName, this.title, this.ok, this.message, this.by);
}

/// Printing through the clinic server: the page is prepared here (ESC/POS for receipts, a PDF for
/// A4/A5) and sent to the server, which prints it on its own printer. The browser version uses
/// this by default, because a browser can't reach a USB/Bluetooth receipt printer; any other
/// device can turn it on in Settings > Printing > Server printers.
class ServerPrintService extends ChangeNotifier {
  ServerPrintService._();
  static final ServerPrintService instance = ServerPrintService._();

  static const roleReceipt = 'receipt';
  static const roleDocument = 'document';
  static const _prefKey = 'print_via_server';

  final _api = ClinicSystemApiService();

  bool _loaded = false;
  bool _enabled = kIsWeb;
  List<ServerPrinterInfo> printers = const [];
  String? defaultReceiptId;
  String? defaultDocumentId;
  List<ServerPrinterTransport> transports = const [];
  List<ServerPrintJob> recentJobs = const [];
  DateTime? _fetchedAt;
  String? lastError;

  /// Whether this device sends its prints to the server.
  bool get enabled => _enabled;

  ServerPrinterInfo? get receiptPrinter => _pick(roleReceipt, defaultReceiptId);
  ServerPrinterInfo? get documentPrinter => _pick(roleDocument, defaultDocumentId);

  /// Receipts go to the server: printing through it is on and it has a receipt printer.
  bool get handlesReceipts => _enabled && receiptPrinter != null;

  /// A4/A5 documents go to the server.
  bool get handlesDocuments => _enabled && documentPrinter != null;

  ServerPrinterInfo? _pick(String role, String? id) {
    for (final p in printers) {
      if (p.id == id && p.role == role) return p;
    }
    for (final p in printers) {
      if (p.role == role) return p;
    }
    return null;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_prefKey) ?? kIsWeb;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, value);
    notifyListeners();
    if (value) await refresh(force: true);
  }

  /// Reads the server's printers (at most every 30 s unless [force]). Returns false if the server
  /// couldn't be asked; the last known list is kept then.
  Future<bool> refresh({bool force = false}) async {
    await load();
    final last = _fetchedAt;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(seconds: 30)) return true;
    try {
      _apply(await _api.getServerPrinters());
      lastError = null;
      return true;
    } catch (e) {
      lastError = '$e';
      debugPrint('ServerPrintService: could not read the server printers: $e');
      notifyListeners();
      return false;
    }
  }

  void _apply(Map<String, dynamic> j) {
    printers = ((j['printers'] as List?) ?? const []).map((e) => ServerPrinterInfo.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    defaultReceiptId = j['defaultReceiptId'] as String?;
    defaultDocumentId = j['defaultDocumentId'] as String?;
    transports = ((j['transports'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .map((t) => ServerPrinterTransport('${t['kind']}', '${t['labelAr']}', '${t['labelEn']}', t['supportsPdf'] == true))
        .toList();
    recentJobs = ((j['recentJobs'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .map((r) => ServerPrintJob('${r['at'] ?? ''}', '${r['printerName'] ?? ''}', '${r['title'] ?? ''}', r['ok'] == true, r['message'] as String?, r['by'] as String?))
        .toList();
    _fetchedAt = DateTime.now();
    notifyListeners();
  }

  // ---- Setup (needs the `printers` permission on the server) ----

  Future<List<Map<String, dynamic>>> discover(String? kind) => _api.discoverServerPrinters(kind: kind);

  Future<void> savePrinter(ServerPrinterInfo printer) async => _apply(await _api.saveServerPrinter(printer.toJson()));

  Future<void> deletePrinter(String id) async => _apply(await _api.deleteServerPrinter(id));

  Future<void> setDefault(String role, String id) async => _apply(await _api.setServerDefaultPrinter(role: role, printerId: id));

  Future<void> testPrint(String id) async {
    await _api.testServerPrinter(id);
    await refresh(force: true);
  }

  // ---- Printing. Each throws ClinicSystemApiException with the server's (Arabic) reason. ----

  Future<void> printReceiptPng(Uint8List png, {String title = ''}) async {
    final printer = receiptPrinter;
    final bytes = await PrinterService.receiptImageBytes(png, printer?.paperSize ?? esc_pos.PaperSize.mm80, feedLines: printer?.feedLines ?? 3);
    if (bytes == null) throw StateError('Could not read the receipt image');
    await sendEscPos(bytes, title: title);
  }

  Future<void> sendEscPos(List<int> bytes, {String title = ''}) async {
    await _api.submitServerPrintJob(
      role: roleReceipt,
      format: 'escpos',
      bytes: Uint8List.fromList(bytes),
      printerId: receiptPrinter?.id,
      title: title,
    );
  }

  /// Sends an A4/A5 PDF to the server's document printer.
  Future<void> printPdf(Uint8List pdf, {String paper = 'A4', String title = '', int copies = 1}) async {
    await _api.submitServerPrintJob(
      role: roleDocument,
      format: 'pdf',
      bytes: pdf,
      printerId: documentPrinter?.id,
      paper: paper,
      copies: copies,
      title: title,
    );
  }

  /// Sends a receipt-sized PDF (pharmacy/cost receipts, labels) to the thermal printer; the
  /// server draws it at the printer's width.
  Future<void> printReceiptPdf(Uint8List pdf, {String title = ''}) async {
    await _api.submitServerPrintJob(
      role: roleReceipt,
      format: 'pdf',
      bytes: pdf,
      printerId: receiptPrinter?.id,
      title: title,
    );
  }

  /// Reads the first page's size from a PDF made by package:pdf. Returns (width, height) in
  /// points, or null when it can't be found.
  static (double, double)? pdfPageSize(Uint8List pdf) {
    final head = latin1.decode(pdf.length > 200000 ? pdf.sublist(0, 200000) : pdf, allowInvalid: true);
    final m = RegExp(r'/MediaBox\s*\[\s*([\d.\-]+)\s+([\d.\-]+)\s+([\d.\-]+)\s+([\d.\-]+)\s*\]').firstMatch(head);
    if (m == null) return null;
    final x0 = double.tryParse(m.group(1)!) ?? 0, y0 = double.tryParse(m.group(2)!) ?? 0;
    final x1 = double.tryParse(m.group(3)!) ?? 0, y1 = double.tryParse(m.group(4)!) ?? 0;
    return ((x1 - x0).abs(), (y1 - y0).abs());
  }
}
