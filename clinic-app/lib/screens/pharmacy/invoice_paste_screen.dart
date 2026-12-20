import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_batch.dart';
import '../../models/pharmacy_drug.dart';
import '../../models/pharmacy_supplier.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/invoice_json.dart';
import '../../services/pharmacy_scan_parser.dart';
import 'drug_picker.dart';
import 'ph_count_field.dart';
import 'ph_strings.dart';
import 'pharmacy_scanner.dart';

/// Receiving a supplier's invoice from JSON: copy the ready instructions into a free AI chat with
/// a photo of the invoice, paste its reply here, check the lines, save. Drugs are matched by
/// barcode, then name; missing ones are added; the supplier is found or added.
class InvoicePasteScreen extends StatefulWidget {
  const InvoicePasteScreen({super.key});

  @override
  State<InvoicePasteScreen> createState() => _InvoicePasteScreenState();
}

/// One invoice line and what it will be received as. The barcode and the two prices are edited
/// right on the line's card, so each line has its own fields.
class _Row {
  final InvoiceLine line;
  /// The existing drug it goes to; null means a new drug.
  PharmacyDrug? drug;
  bool include = true;
  /// The selling price was typed (or set for all lines) rather than worked out.
  bool sellEdited;
  /// The barcode was typed or scanned here, so it may replace an existing drug's barcode.
  bool barcodeEdited = false;
  final TextEditingController barcode;
  final TextEditingController cost;
  final TextEditingController sell = TextEditingController();
  /// Strips (units) in one pack. An existing drug starts with its own count.
  final TextEditingController upp;
  /// The count was changed here, so an existing drug's pack size is updated on save.
  bool uppEdited = false;
  /// The count the invoice gave, for when the line goes back to being a new drug.
  final int invoiceUpp;
  /// Selling price of one strip, when typed here; otherwise the pack price ÷ strips.
  final TextEditingController strip = TextEditingController();
  bool stripEdited = false;
  double? stripPrice;

  _Row(this.line, this.drug)
      : sellEdited = line.sellingPrice != null,
        invoiceUpp = line.unitsPerPack,
        upp = TextEditingController(text: '${drug?.unitsPerPack ?? line.unitsPerPack}'),
        barcode = TextEditingController(text: line.barcode ?? ''),
        cost = TextEditingController(text: _fmtNum(line.price));

  bool get valid => line.expiry != null && line.totalPacks > 0;

  void dispose() {
    barcode.dispose();
    cost.dispose();
    sell.dispose();
    upp.dispose();
    strip.dispose();
  }
}

String _fmtNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

/// Puts [text] in [c] without moving the caret of a field being typed in when nothing changed.
void _setText(TextEditingController c, String text) {
  if (c.text == text) return;
  c.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
}

const _marginKey = 'invoice_import_margin_pct';
/// A value no supplier id can take: "add the invoice's supplier as a new one".
const _newSupplier = '__new__';

class _InvoicePasteScreenState extends State<InvoicePasteScreen> {
  final _json = TextEditingController();
  final _invoiceNo = TextEditingController();
  final _margin = TextEditingController(text: '25');
  InvoiceDoc? _doc;
  List<_Row> _rows = [];
  String? _supplierChoice;
  DateTime? _date;
  String _payment = 'credit';
  bool _saving = false;
  bool _showErrors = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getString(_marginKey);
      if (v != null && mounted) setState(() => _margin.text = v);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PharmacyProvider>().refreshLists().catchError((_) => <void>[]);
    });
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _json.dispose();
    _invoiceNo.dispose();
    _margin.dispose();
    super.dispose();
  }

  Future<void> _copyPrompt() async {
    await Clipboard.setData(const ClipboardData(text: invoicePrompt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'inv_prompt_copied'))));
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text == null || data!.text!.trim().isEmpty) return;
    _json.text = data.text!;
    _read();
  }

  Future<void> _openFile() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json', 'txt'], withData: true);
    final bytes = res?.files.firstOrNull?.bytes;
    if (bytes == null) return;
    _json.text = utf8.decode(bytes, allowMalformed: true);
    _read();
  }

  PharmacyDrug? _match(List<PharmacyDrug> drugs, InvoiceLine l) {
    if (l.barcode != null) {
      final byCode = drugs.where((d) => d.barcode == l.barcode).firstOrNull;
      if (byCode != null) return byCode;
    }
    final key = normalizeDrugName(l.name);
    final compact = key.replaceAll(' ', '');
    return drugs.where((d) => normalizeDrugName(d.name) == key).firstOrNull ??
        drugs.where((d) => normalizeDrugName(d.name).replaceAll(' ', '') == compact).firstOrNull ??
        drugs.where((d) => d.strength != null && normalizeDrugName('${d.name} ${d.strength}').replaceAll(' ', '') == compact).firstOrNull;
  }

  void _read() {
    final p = context.read<PharmacyProvider>();
    try {
      final doc = parseInvoiceJson(_json.text);
      final supplierKey = doc.supplier == null ? null : normalizeDrugName(doc.supplier!);
      final supplier = supplierKey == null ? null : p.suppliers.where((s) => normalizeDrugName(s.name) == supplierKey).firstOrNull;
      final old = _rows;
      setState(() {
        _doc = doc;
        _rows = doc.items.map((l) => _Row(l, _match(p.drugs, l))).toList();
        for (final r in _rows) {
          _syncSell(r);
        }
        _supplierChoice = supplier?.id ?? (doc.supplier != null ? _newSupplier : null);
        _invoiceNo.text = doc.invoiceNumber ?? '';
        _date = doc.invoiceDate;
        _payment = doc.paymentMethod;
        _error = null;
        _showErrors = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in old) {
          r.dispose();
        }
      });
    } catch (e) {
      setState(() {
        _doc = null;
        _rows = [];
        _error = ph(context, 'inv_bad_json');
      });
    }
  }

  double get _marginPct => phParseNum(_margin.text) ?? 0;

  double _marginSellPrice(InvoiceLine l) => (l.price * (1 + _marginPct / 100)).roundToDouble();

  double _newSellPrice(InvoiceLine l) => l.sellingPrice ?? _marginSellPrice(l);

  /// What the line will sell at: typed, else the existing drug's price, else invoice price + margin.
  double _sellPrice(_Row r) => r.line.sellingPrice ?? r.drug?.sellingPrice ?? _marginSellPrice(r.line);

  /// Refreshes the selling price field of a line whose price wasn't typed (margin, cost or link changed).
  void _syncSell(_Row r) {
    if (!r.uppEdited) {
      r.line.unitsPerPack = r.drug?.unitsPerPack ?? r.invoiceUpp;
      _setText(r.upp, '${r.line.unitsPerPack}');
    }
    if (!r.sellEdited) _setText(r.sell, _fmtNum(_sellPrice(r)));
    _syncStrip(r);
  }

  /// A strip's price as shown: typed, else the drug's own strip price (same pack size), else pack ÷ strips.
  double _stripPrice(_Row r) {
    if (r.stripEdited && r.stripPrice != null) return r.stripPrice!;
    final upp = r.line.unitsPerPack;
    final d = r.drug;
    if (d != null && d.unitPrice != null && d.unitsPerPack == upp && !r.sellEdited) return d.unitPrice!;
    return upp > 0 ? (_sellPrice(r) / upp).roundToDouble() : _sellPrice(r);
  }

  void _syncStrip(_Row r) {
    if (!r.stripEdited) _setText(r.strip, _fmtNum(_stripPrice(r)));
  }

  void _onStripChanged(_Row r, String text) {
    final v = invoiceNumber(text);
    setState(() {
      r.stripEdited = text.trim().isNotEmpty && v != null;
      r.stripPrice = r.stripEdited ? v : null;
    });
  }

  void _onUppChanged(_Row r, String text) {
    final v = phParseInt(text);
    if (v == null || v < 1) return;
    setState(() {
      r.line.unitsPerPack = v;
      r.uppEdited = true;
      _syncStrip(r);
    });
  }

  void _syncAllSell() {
    for (final r in _rows) {
      _syncSell(r);
    }
  }

  void _onCostChanged(_Row r, String text) {
    final v = invoiceNumber(text);
    setState(() {
      r.line.price = v ?? 0;
      // The written total no longer holds once the price is corrected.
      r.line.total = null;
      _syncSell(r);
    });
  }

  void _onSellChanged(_Row r, String text) {
    final v = invoiceNumber(text);
    setState(() {
      r.sellEdited = text.trim().isNotEmpty;
      r.line.sellingPrice = v;
      _syncStrip(r);
    });
  }

  /// Another drug already has this barcode (not the one the line is linked to).
  PharmacyDrug? _barcodeOwner(_Row r) {
    final code = r.line.barcode;
    if (code == null || code.isEmpty) return null;
    final owner = context.read<PharmacyProvider>().drugs.where((d) => d.barcode == code).firstOrNull;
    return owner == null || owner.id == r.drug?.id ? null : owner;
  }

  void _onBarcodeChanged(_Row r, String text) {
    final code = phNormalizeDigits(text).trim();
    setState(() {
      r.line.barcode = code.isEmpty ? null : code;
      r.barcodeEdited = true;
    });
  }

  /// Applies a scan to a line: its barcode, and the expiry and batch a GS1 code carries when the
  /// invoice left them out. A new line whose code belongs to a drug already here is linked to it.
  void _applyScan(_Row r, PharmacyScan scan) {
    final code = scan.code.trim();
    if (code.isEmpty) return;
    final p = context.read<PharmacyProvider>();
    setState(() {
      r.line.barcode = code;
      r.barcodeEdited = true;
      _setText(r.barcode, code);
      if (r.line.expiry == null && scan.expiryDate != null) r.line.expiry = scan.expiryDate;
      if ((r.line.batch ?? '').isEmpty && scan.batchNumber != null) r.line.batch = scan.batchNumber;
      if (r.drug == null) {
        final owner = p.drugs.where((d) => d.barcode == code || (scan.gtin != null && d.barcode == scan.gtin)).firstOrNull;
        if (owner != null) {
          r.drug = owner;
          _syncSell(r);
        }
      }
    });
  }

  Future<void> _scanRow(_Row r) async {
    final scan = await Navigator.of(context).push<PharmacyScan>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PharmacyScannerPage(title: r.line.name, onScan: (_) async => false),
    ));
    if (scan != null && mounted) _applyScan(r, scan);
  }

  /// Scans the boxes one after another for every included line that has no barcode yet; the
  /// title says which drug to scan next, and "skip" moves past a box without a barcode.
  Future<void> _scanAllMissing() async {
    final queue = _rows.where((r) => r.include && (r.line.barcode ?? '').isEmpty).toList();
    if (queue.isEmpty) return;
    var i = 0;
    var done = 0;
    await Navigator.of(context).push<PharmacyScan>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PharmacyScannerPage(
        titleOf: () => i < queue.length ? '${i + 1}/${queue.length} · ${queue[i].line.name}' : '',
        onScan: (scan) async {
          if (i >= queue.length) return false;
          _applyScan(queue[i], scan);
          done++;
          i++;
          return i < queue.length;
        },
        onSkip: () {
          i++;
          return i < queue.length;
        },
      ),
    ));
    if (!mounted || done == 0) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'inv_barcodes_added', args: {'n': done}))));
  }

  /// Sets every line's selling price to its invoice price + the margin, existing drugs included.
  void _applyMarginToAll() {
    setState(() {
      for (final r in _rows) {
        r.line.sellingPrice = _marginSellPrice(r.line);
        r.sellEdited = true;
        _setText(r.sell, _fmtNum(r.line.sellingPrice!));
      }
    });
  }

  /// Back to the worked-out prices: existing drugs keep theirs, new ones get invoice price + margin.
  void _resetSellPrices() {
    setState(() {
      for (final r in _rows) {
        r.line.sellingPrice = null;
        r.sellEdited = false;
        _syncSell(r);
      }
    });
  }

  Future<void> _editRow(_Row r) async {
    final l = r.line;
    final name = TextEditingController(text: l.name);
    final code = TextEditingController(text: l.barcode ?? '');
    final qty = TextEditingController(text: '${l.quantity}');
    final upp = TextEditingController(text: '${l.unitsPerPack}');
    final bonus = TextEditingController(text: '${l.bonus}');
    final price = TextEditingController(text: _fmt(l.price));
    final total = TextEditingController(text: l.total == null ? '' : _fmt(l.total!));
    final sell = TextEditingController(text: _fmt(_sellPrice(r)));
    var sellTyped = r.sellEdited;
    var scanned = <PharmacyScan>[];
    final batch = TextEditingController(text: l.batch ?? '');
    var expiry = l.expiry;
    var drug = r.drug;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          scrollable: true,
          title: Text(ph(ctx, 'inv_edit_line')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: ph(ctx, 'name'))),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              color: drug == null ? Colors.teal.shade50 : Colors.orange.shade50,
              child: ListTile(
                dense: true,
                leading: Icon(drug == null ? Icons.fiber_new : Icons.link, color: drug == null ? Colors.teal : Colors.orange.shade800),
                title: Text(drug == null ? ph(ctx, 'inv_match_new') : ph(ctx, 'inv_match_existing', args: {'name': drug!.name})),
                trailing: drug == null
                    ? TextButton(
                        onPressed: () async {
                          final picked = await pickDrug(ctx, includeCatalog: true);
                          if (picked != null) setD(() => drug = picked);
                        },
                        child: Text(ph(ctx, 'inv_link_drug')),
                      )
                    : TextButton(onPressed: () => setD(() => drug = null), child: Text(ph(ctx, 'inv_as_new'))),
              ),
            ),
            const SizedBox(height: 8),
            _barcodeField(
              ctx,
              code,
              onScan: () async {
                final scan = await Navigator.of(ctx).push<PharmacyScan>(MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => PharmacyScannerPage(title: name.text, onScan: (_) async => false),
                ));
                if (scan != null) {
                  setD(() {
                    _setText(code, scan.code);
                    scanned = [scan];
                    if (expiry == null && scan.expiryDate != null) expiry = scan.expiryDate;
                    if (batch.text.trim().isEmpty && scan.batchNumber != null) _setText(batch, scan.batchNumber!);
                  });
                }
              },
            ),
            const SizedBox(height: 10),
            PhCountField(controller: qty, label: ph(ctx, 'inv_packs'), decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 10),
            PhCountField(controller: bonus, label: ph(ctx, 'inv_bonus'), decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 10),
            PhCountField(controller: upp, label: ph(ctx, 'units_per_pack'), min: 1, decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _moneyField(ctx, price, ph(ctx, 'inv_buy_price'))),
              const SizedBox(width: 8),
              Expanded(child: _moneyField(ctx, total, ph(ctx, 'inv_line_total'))),
            ]),
            const SizedBox(height: 10),
            _moneyField(ctx, sell, ph(ctx, 'inv_sell_price_pack'), onChanged: (_) => sellTyped = true),
            TextField(controller: batch, decoration: InputDecoration(labelText: ph(ctx, 'batch_no'))),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), foregroundColor: expiry == null ? Colors.red : null),
              icon: const Icon(Icons.event),
              label: Text(expiry == null ? (l.expiryRaw ?? ph(ctx, 'expiry')) : '${ph(ctx, 'expiry')}: ${phDate(expiry)}'),
              onPressed: () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: expiry ?? DateTime(now.year + 1, now.month, 1),
                  firstDate: DateTime(now.year - 1),
                  lastDate: DateTime(now.year + 15),
                  initialDatePickerMode: DatePickerMode.year,
                );
                if (picked != null) setD(() => expiry = picked);
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(MaterialLocalizations.of(ctx).okButtonLabel)),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        l.name = name.text.trim().isEmpty ? l.name : name.text.trim();
        l.quantity = phParseInt(qty.text) ?? l.quantity;
        l.bonus = phParseInt(bonus.text) ?? 0;
        final newUpp = phParseInt(upp.text);
        if (newUpp != null && newUpp >= 1 && newUpp != l.unitsPerPack) {
          l.unitsPerPack = newUpp;
          r.uppEdited = true;
          _setText(r.upp, '$newUpp');
        }
        l.price = invoiceNumber(price.text) ?? l.price;
        l.total = invoiceNumber(total.text);
        final newCode = phNormalizeDigits(code.text).trim();
        if (newCode != (l.barcode ?? '')) {
          l.barcode = newCode.isEmpty ? null : newCode;
          r.barcodeEdited = true;
        }
        _setText(r.barcode, l.barcode ?? '');
        _setText(r.cost, _fmtNum(l.price));
        if (sellTyped && sell.text.trim().isNotEmpty) {
          l.sellingPrice = invoiceNumber(sell.text);
          r.sellEdited = l.sellingPrice != null;
        }
        l.batch = batch.text.trim().isEmpty ? null : batch.text.trim();
        l.expiry = expiry;
        r.drug = drug;
        if (scanned.isNotEmpty && drug == null) _applyScan(r, scanned.first);
        if (r.sellEdited) {
          _setText(r.sell, _fmtNum(l.sellingPrice!));
        } else {
          _syncSell(r);
        }
      });
    }
    for (final c in [name, code, qty, upp, bonus, price, total, sell, batch]) {
      c.dispose();
    }
  }

  static String _fmt(double v) => _fmtNum(v);

  /// A price field: decimal keypad, Arabic digits accepted, the whole number selected on tap so
  /// typing replaces it.
  Widget _moneyField(BuildContext ctx, TextEditingController c, String label, {ValueChanged<String>? onChanged, String? helper, Color? helperColor}) {
    return TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: const [PhNumberFormatter()],
      textAlign: TextAlign.center,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        helperText: helper,
        helperStyle: helperColor == null ? null : TextStyle(color: helperColor, fontWeight: FontWeight.w600),
      ),
      onTap: () => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (c.text.isNotEmpty) c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      }),
      onChanged: onChanged,
    );
  }

  /// Barcode field with a camera button (phones, tablets, browser); a USB reader types into it.
  Widget _barcodeField(BuildContext ctx, TextEditingController c, {required VoidCallback onScan, ValueChanged<String>? onChanged, String? error}) {
    return TextField(
      controller: c,
      textDirection: TextDirection.ltr,
      style: const TextStyle(fontFamily: 'monospace', letterSpacing: 1),
      decoration: InputDecoration(
        labelText: ph(ctx, 'barcode'),
        hintText: ph(ctx, 'inv_barcode_hint'),
        isDense: true,
        border: const OutlineInputBorder(),
        prefixIcon: const Icon(Icons.qr_code_2),
        errorText: error,
        errorMaxLines: 2,
        suffixIcon: phCameraAvailable
            ? IconButton(tooltip: ph(ctx, 'scan'), icon: const Icon(Icons.qr_code_scanner), onPressed: onScan)
            : null,
      ),
      onChanged: onChanged,
    );
  }

  Future<void> _save() async {
    final p = context.read<PharmacyProvider>();
    final rows = _rows.where((r) => r.include).toList();
    if (rows.isEmpty) return;
    if (rows.any((r) => !r.valid)) {
      setState(() => _showErrors = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'inv_fix_lines')), backgroundColor: Colors.red));
      return;
    }
    final no = _invoiceNo.text.trim();
    if (no.isNotEmpty && p.transactions.any((t) => t.type == TransactionType.purchase && t.invoiceNumber?.trim() == no)) {
      final again = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(ph(ctx, 'inv_duplicate', args: {'n': no})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(MaterialLocalizations.of(ctx).okButtonLabel)),
          ],
        ),
      );
      if (again != true || !mounted) return;
    }
    setState(() => _saving = true);
    SharedPreferences.getInstance().then((prefs) => prefs.setString(_marginKey, _margin.text.trim()));
    try {
      String? supplierId = _supplierChoice;
      if (supplierId == _newSupplier) {
        final s = await p.addSupplier(PharmacySupplier(id: const Uuid().v4(), name: _doc!.supplier!.trim()));
        supplierId = s.id;
        _supplierChoice = s.id;
      }
      // Two lines of the same new drug (two expiry dates) become one drug with two batches.
      final created = <String, PharmacyDrug>{};
      final drafts = <ReceiveLineDraft>[];
      for (final r in rows) {
        final l = r.line;
        var drug = r.drug;
        final isNew = drug == null;
        if (drug == null) {
          final key = normalizeDrugName(l.name);
          drug = created[key];
          if (drug == null) {
            drug = PharmacyDrug(
              id: const Uuid().v4(),
              name: l.name,
              category: 'Other',
              formCategory: invoiceFormCategory(l.form),
              barcode: l.barcode,
              quantity: 0,
              purchasePrice: l.effectiveCost,
              sellingPrice: _newSellPrice(l),
              manufacturer: l.manufacturer,
              unitsPerPack: l.unitsPerPack,
              unitPrice: r.stripEdited && l.unitsPerPack > 1 ? r.stripPrice : null,
              lowStockThreshold: 2,
              supplierId: supplierId,
            );
            await p.addDrug(drug);
            created[key] = drug;
          }
          r.drug = drug;
        } else {
          // An existing drug takes the line's barcode when it has none, or when it was typed here,
          // and the strips per pack when that was changed here.
          var changed = drug;
          final code = l.barcode?.trim();
          if (code != null && code.isNotEmpty && code != drug.barcode && ((drug.barcode ?? '').isEmpty || r.barcodeEdited)) {
            changed = changed.copyWith(barcode: code);
          }
          if (r.uppEdited && l.unitsPerPack >= 1 && l.unitsPerPack != drug.unitsPerPack) {
            changed = changed.copyWith(unitsPerPack: l.unitsPerPack);
          }
          if (r.stripEdited && r.stripPrice != null && l.unitsPerPack > 1 && r.stripPrice != drug.unitPrice) {
            changed = changed.copyWith(unitPrice: r.stripPrice);
          }
          if (!identical(changed, drug)) {
            await p.updateDrug(changed);
            drug = p.drugs.where((d) => d.id == changed.id).firstOrNull ?? changed;
            r.drug = drug;
          }
        }
        drafts.add(ReceiveLineDraft(
          drugId: drug.id,
          drugName: drug.name,
          batchNumber: l.batch,
          expiryDate: l.expiry,
          packs: l.totalPacks,
          looseUnits: 0,
          purchasePrice: l.effectiveCost,
          sellingPrice: r.sellEdited ? l.sellingPrice : (isNew ? _newSellPrice(l) : null),
        ));
      }
      await p.receive(
        drafts,
        supplierId: supplierId,
        invoiceNumber: no.isEmpty ? null : no,
        paymentMethod: supplierId == null ? 'cash' : _payment,
        date: _date,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.green.shade700,
        content: Text(ph(context, 'inv_saved', args: {'n': drafts.length, 'new': created.length})),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(phError(context, e)), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PharmacyProvider>();
    final doc = _doc;
    final included = _rows.where((r) => r.include).toList();
    final linesTotal = included.fold(0.0, (s, r) => s + r.line.lineTotal);
    final totalOff = doc?.invoiceTotal != null && (doc!.invoiceTotal! - linesTotal).abs() > 1 && included.length == _rows.length;
    final newCount = included.where((r) => r.drug == null).length;
    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'inv_title'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
        Card(
          color: Colors.indigo.shade50,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ph(context, 'inv_step1')),
              const SizedBox(height: 4),
              Text(ph(context, 'inv_step2')),
              const SizedBox(height: 4),
              Text(ph(context, 'inv_step3')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(onPressed: _copyPrompt, icon: const Icon(Icons.copy), label: Text(ph(context, 'inv_copy_prompt'))),
                OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri.parse('https://chatgpt.com/'), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(ph(context, 'inv_open_chatgpt')),
                ),
                OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri.parse('https://gemini.google.com/app'), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(ph(context, 'inv_open_gemini')),
                ),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _json,
          minLines: 3,
          maxLines: 8,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: ph(context, 'inv_paste_here'),
            border: const OutlineInputBorder(),
            suffixIcon: _json.text.isEmpty
                ? null
                : IconButton(
                    tooltip: ph(context, 'inv_clear'),
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() {
                      _json.clear();
                      _doc = null;
                      _rows = [];
                      _error = null;
                    }),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: _pasteClipboard, icon: const Icon(Icons.content_paste), label: Text(ph(context, 'inv_paste'))),
          OutlinedButton.icon(onPressed: _openFile, icon: const Icon(Icons.file_open_outlined), label: Text(ph(context, 'inv_open_file'))),
          FilledButton.icon(
            onPressed: _json.text.trim().isEmpty ? null : _read,
            icon: const Icon(Icons.auto_fix_high),
            label: Text(ph(context, 'inv_read')),
          ),
        ]),
        if (_error != null)
          Card(color: Colors.red.shade50, child: ListTile(leading: const Icon(Icons.error_outline, color: Colors.red), title: Text(_error!))),
        if (doc != null) ...[
          if (doc.warnings.isNotEmpty)
            Card(color: Colors.orange.shade50, child: ListTile(leading: const Icon(Icons.warning_amber), title: Text(ph(context, 'inv_skipped_lines', args: {'n': doc.warnings.join(', ')})))),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            initialValue: _supplierChoice,
            isExpanded: true,
            decoration: InputDecoration(labelText: ph(context, 'inv_supplier'), border: const OutlineInputBorder(), isDense: true),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(ph(context, 'no_supplier'))),
              if (doc.supplier != null)
                DropdownMenuItem<String?>(value: _newSupplier, child: Text(ph(context, 'inv_new_supplier', args: {'name': doc.supplier!}), overflow: TextOverflow.ellipsis)),
              ...p.suppliers.map((s) => DropdownMenuItem<String?>(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (v) => setState(() => _supplierChoice = v),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _invoiceNo,
                decoration: InputDecoration(labelText: ph(context, 'inv_number'), border: const OutlineInputBorder(), isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.event),
                label: Text(_date == null ? ph(context, 'inv_date') : phDate(_date)),
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(context: context, initialDate: _date ?? now, firstDate: DateTime(now.year - 2), lastDate: now.add(const Duration(days: 1)));
                  if (picked != null) setState(() => _date = picked);
                },
              ),
            ),
          ]),
          if (_supplierChoice != null) ...[
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'cash', icon: const Icon(Icons.payments_outlined), label: Text(ph(context, 'paid_on_delivery'))),
                ButtonSegment(value: 'credit', icon: const Icon(Icons.schedule), label: Text(ph(context, 'on_supplier_credit'))),
              ],
              selected: {_payment},
              onSelectionChanged: (v) => setState(() => _payment = v.first),
            ),
          ],
          const SizedBox(height: 8),
          _pricesCard(),
          const SizedBox(height: 8),
          Card(
            color: totalOff ? Colors.orange.shade50 : Colors.green.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ph(context, 'inv_summary', args: {'n': included.length, 'old': included.length - newCount, 'new': newCount}), style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('${ph(context, 'inv_lines_total')}: ${phMoney(context, linesTotal)}'),
                if (doc.invoiceTotal != null) Text('${ph(context, 'inv_invoice_total')}: ${phMoney(context, doc.invoiceTotal!)}'),
                if (totalOff) Text(ph(context, 'inv_total_differs'), style: TextStyle(color: Colors.orange.shade900)),
              ]),
            ),
          ),
          for (final r in _rows) _lineCard(r),
        ],
        const SizedBox(height: 16),
        Text(
          ph(context, 'inv_api_note', args: {'clinic': p.drugs.firstOrNull?.clinicId ?? '{clinicId}'}),
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
      ]),
      floatingActionButton: _rows.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _saving || included.isEmpty ? null : _save,
              icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
              label: Text(ph(context, 'inv_save', args: {'n': included.length})),
            ),
    );
  }

  /// Margin, "apply to all" and "scan the missing barcodes", above the lines.
  Widget _pricesCard() {
    final missing = _rows.where((r) => r.include && (r.line.barcode ?? '').isEmpty).length;
    final anyTyped = _rows.any((r) => r.sellEdited);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            SizedBox(
              width: 150,
              child: TextField(
                controller: _margin,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [PhNumberFormatter()],
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  labelText: ph(context, 'inv_margin'),
                  suffixText: '%',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(_syncAllSell),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(ph(context, 'inv_margin_help'), style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _applyMarginToAll,
              icon: const Icon(Icons.percent),
              label: Text(ph(context, 'inv_margin_all')),
            ),
            if (anyTyped)
              TextButton.icon(
                onPressed: _resetSellPrices,
                icon: const Icon(Icons.restart_alt),
                label: Text(ph(context, 'inv_prices_reset')),
              ),
            if (phCameraAvailable && missing > 0)
              FilledButton.tonalIcon(
                onPressed: _scanAllMissing,
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(ph(context, 'inv_scan_missing', args: {'n': missing})),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _lineCard(_Row r) {
    final l = r.line;
    final bad = _showErrors && r.include && !r.valid;
    final isNew = r.drug == null;
    final cost = l.effectiveCost;
    final sell = _sellPrice(r);
    final profitPct = cost > 0 ? (sell - cost) / cost * 100 : null;
    final loss = cost > 0 && sell <= cost;
    final owner = _barcodeOwner(r);
    final oldBarcode = !isNew && (r.drug!.barcode ?? '').isNotEmpty && (l.barcode ?? '').isNotEmpty && r.drug!.barcode != l.barcode
        ? r.drug!.barcode
        : null;
    final stripCost = l.unitsPerPack > 0 ? cost / l.unitsPerPack : cost;
    final strip = _stripPrice(r);
    final stripLoss = l.unitsPerPack > 1 && stripCost > 0 && strip <= stripCost;
    final stripsTotal = strip * l.unitsPerPack;
    final stripHelper = l.unitsPerPack <= 1
        ? null
        : stripLoss
            ? ph(context, 'inv_below_cost')
            : ph(context, 'inv_strip_help', args: {'n': l.unitsPerPack, 'v': phMoney(context, stripsTotal), 'c': phMoney(context, stripCost.roundToDouble())});
    final oldUpp = !isNew && r.uppEdited && r.drug!.unitsPerPack != l.unitsPerPack ? r.drug!.unitsPerPack : null;
    final oldSell = !isNew && r.sellEdited && (r.drug!.sellingPrice - sell).abs() > 0.009 ? r.drug!.sellingPrice : null;
    return Card(
      shape: bad ? RoundedRectangleBorder(side: const BorderSide(color: Colors.red, width: 2), borderRadius: BorderRadius.circular(12)) : null,
      child: Opacity(
        opacity: r.include ? 1 : 0.45,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 8, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _editRow(r),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Checkbox(value: r.include, onChanged: (v) => setState(() => r.include = v ?? true)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.name, style: const TextStyle(fontWeight: FontWeight.bold), textDirection: TextDirection.ltr),
                    const SizedBox(height: 2),
                    Row(children: [
                      Icon(isNew ? Icons.fiber_new : Icons.check_circle, size: 16, color: isNew ? Colors.teal : Colors.green),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          isNew ? ph(context, 'inv_match_new') : ph(context, 'inv_match_existing', args: {'name': r.drug!.name}),
                          style: TextStyle(fontSize: 12, color: isNew ? Colors.teal.shade800 : Colors.green.shade800),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Wrap(spacing: 10, runSpacing: 2, children: [
                      Text('${ph(context, 'inv_packs')}: ${l.quantity}${l.bonus > 0 ? ' + ${l.bonus} ${ph(context, 'inv_bonus')}' : ''}'),
                      Text('${ph(context, 'inv_line_total')}: ${phMoney(context, l.lineTotal)}'),
                    ]),
                    Text(
                      l.expiry == null ? ph(context, 'inv_no_expiry') : '${ph(context, 'expiry')}: ${phDate(l.expiry)}',
                      style: TextStyle(color: l.expiry == null ? Colors.red : null, fontSize: 13),
                    ),
                    if (l.bonus > 0) Text(ph(context, 'inv_effective_cost', args: {'v': phMoney(context, l.effectiveCost)}), style: const TextStyle(fontSize: 12)),
                    if (l.totalMismatch) Text(ph(context, 'inv_mismatch'), style: TextStyle(color: Colors.orange.shade900, fontSize: 12)),
                  ]),
                ),
                const Padding(padding: EdgeInsets.only(top: 10), child: Icon(Icons.edit, size: 18, color: Colors.grey)),
              ]),
            ),
            if (r.include) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _barcodeField(
                    context,
                    r.barcode,
                    onScan: () => _scanRow(r),
                    onChanged: (v) => _onBarcodeChanged(r, v),
                    error: owner == null ? null : ph(context, 'inv_barcode_taken', args: {'name': owner.name}),
                  ),
                  if (owner != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        icon: const Icon(Icons.link, size: 18),
                        label: Text(ph(context, 'inv_link_to', args: {'name': owner.name}), overflow: TextOverflow.ellipsis),
                        onPressed: () => setState(() {
                          r.drug = owner;
                          _syncSell(r);
                        }),
                      ),
                    )
                  else if (oldBarcode != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(ph(context, 'inv_barcode_replaces', args: {'old': oldBarcode}), style: TextStyle(fontSize: 12, color: Colors.orange.shade900)),
                    ),
                  const SizedBox(height: 10),
                  PhCountField(
                    controller: r.upp,
                    label: ph(context, 'units_per_pack'),
                    min: 1,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      helperText: oldUpp != null
                          ? ph(context, 'inv_upp_changes', args: {'old': oldUpp, 'new': l.unitsPerPack})
                          : null,
                      helperStyle: oldUpp != null ? TextStyle(color: Colors.orange.shade900) : null,
                      helperMaxLines: 2,
                    ),
                    onChanged: (v) => _onUppChanged(r, v),
                  ),
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _moneyField(context, r.cost, ph(context, 'inv_buy_price'), onChanged: (v) => _onCostChanged(r, v))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _moneyField(
                        context,
                        r.sell,
                        ph(context, 'inv_sell_price_pack'),
                        onChanged: (v) => _onSellChanged(r, v),
                        helper: profitPct == null
                            ? null
                            : loss
                                ? ph(context, 'inv_below_cost')
                                : ph(context, 'inv_profit', args: {'p': profitPct.toStringAsFixed(0)}),
                        helperColor: loss ? Colors.red : Colors.green.shade700,
                      ),
                    ),
                  ]),
                  if (oldSell != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(ph(context, 'inv_price_was', args: {'v': phMoney(context, oldSell)}), style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700)),
                    ),
                  if (l.unitsPerPack > 1) ...[
                    const SizedBox(height: 10),
                    _moneyField(
                      context,
                      r.strip,
                      ph(context, 'inv_strip_sell_price'),
                      onChanged: (v) => _onStripChanged(r, v),
                      helper: stripHelper,
                      helperColor: stripLoss ? Colors.red : Colors.blueGrey.shade700,
                    ),
                  ],
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
