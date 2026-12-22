import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_batch.dart';
import '../../models/pharmacy_drug.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/pharmacy_scan_parser.dart';
import 'drug_form_sheet.dart';
import 'drug_picker.dart';
import 'invoice_paste_screen.dart';
import 'pharmacy_scanner.dart';
import 'ph_strings.dart';
import 'suppliers_screen.dart';

/// Receiving a delivery: scan each box (a GS1 DataMatrix fills in expiry and batch by itself),
/// confirm quantity and prices, save. Every line becomes a batch with its own expiry date.
class ReceivingTab extends StatefulWidget {
  const ReceivingTab({super.key});

  @override
  State<ReceivingTab> createState() => _ReceivingTabState();
}

class _Line {
  final PharmacyDrug drug;
  final TextEditingController batch;
  final TextEditingController packs;
  final TextEditingController loose;
  final TextEditingController cost;
  final TextEditingController sell;
  DateTime? expiry;
  bool expiryFromCode;

  _Line(this.drug, {String? batchNumber, this.expiry, this.expiryFromCode = false})
      : batch = TextEditingController(text: batchNumber ?? ''),
        packs = TextEditingController(text: '1'),
        loose = TextEditingController(text: '0'),
        cost = TextEditingController(text: drug.purchasePrice > 0 ? _fmt(drug.purchasePrice) : ''),
        sell = TextEditingController(text: drug.sellingPrice > 0 ? _fmt(drug.sellingPrice) : '');

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  int get packCount => phParseInt(packs.text) ?? 0;
  int get looseCount => phParseInt(loose.text) ?? 0;
  double get costValue => phParseNum(cost.text) ?? 0;
  double? get sellValue => phParseNum(sell.text);
  double get lineTotal => costValue * (packCount + (drug.unitsPerPack > 1 ? looseCount / drug.unitsPerPack : 0));

  void dispose() {
    for (final c in [batch, packs, loose, cost, sell]) {
      c.dispose();
    }
  }
}

class _ReceivingTabState extends State<ReceivingTab> with AutomaticKeepAliveClientMixin {
  final List<_Line> _lines = [];
  final TextEditingController _invoice = TextEditingController();
  String? _supplierId;
  /// 'cash' (paid on delivery) or 'credit' (owed to the supplier, "آجل").
  String _payment = 'cash';
  bool _saving = false;
  final Set<int> _invalid = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // The supplier list comes from the server (the web version keeps no copy between visits).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PharmacyProvider>().refreshLists().catchError((_) => <void>[]);
    });
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _invoice.dispose();
    super.dispose();
  }

  void _addLine(PharmacyDrug drug, {String? batchNumber, DateTime? expiry, bool fromCode = false}) {
    // Same drug and same batch scanned again: one more pack on that line.
    final existing = _lines.where((l) =>
        l.drug.id == drug.id &&
        (batchNumber == null || l.batch.text.trim() == batchNumber) &&
        (expiry == null || l.expiry == expiry)).firstOrNull;
    setState(() {
      if (existing != null) {
        existing.packs.text = '${existing.packCount + 1}';
      } else {
        _lines.insert(0, _Line(drug, batchNumber: batchNumber, expiry: expiry, expiryFromCode: fromCode));
      }
    });
  }

  /// Returns true when the scan was handled and scanning can go on.
  Future<bool> _onScan(PharmacyScan scan) async {
    final pharmacy = context.read<PharmacyProvider>();
    final drug = await pharmacy.findDrugByCodes(scan.lookupCodes);
    if (drug == null) {
      // Unknown code: leave the camera so the user can say what it is.
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleUnknown(scan));
      return false;
    }
    _addLine(drug, batchNumber: scan.batchNumber, expiry: scan.expiryDate, fromCode: scan.expiryDate != null);
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(ph(context, 'scanned_added', args: {'name': drug.name})), duration: const Duration(seconds: 1)));
    }
    return true;
  }

  Future<void> _openScanner() async {
    final scan = await Navigator.of(context).push<PharmacyScan>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => PharmacyScannerPage(onScan: _onScan, title: ph(context, 'receive_title'))),
    );
    // A scan that closed the camera was an unknown code; _onScan already queued its handling.
    if (scan == null) return;
  }

  Future<void> _handleUnknown(PharmacyScan scan) async {
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.help_outline, color: Colors.orange),
            title: Text(ph(ctx, 'unknown_barcode', args: {'code': scan.code})),
          ),
          ListTile(leading: const Icon(Icons.add_box), title: Text(ph(ctx, 'create_new_drug')), onTap: () => Navigator.pop(ctx, 'new')),
          ListTile(leading: const Icon(Icons.link), title: Text(ph(ctx, 'link_to_existing')), onTap: () => Navigator.pop(ctx, 'link')),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    PharmacyDrug? drug;
    if (choice == 'new') {
      drug = await showDrugForm(context, barcode: scan.code);
    } else {
      drug = await pickDrug(context, includeCatalog: true);
      if (drug != null) {
        try {
          await context.read<PharmacyProvider>().addBarcode(drug.id, scan.code);
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        }
      }
    }
    if (drug != null) _addLine(drug, batchNumber: scan.batchNumber, expiry: scan.expiryDate, fromCode: scan.expiryDate != null);
  }

  Future<void> _pickExpiry(_Line line) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: line.expiry ?? DateTime(now.year + 1, now.month, 1),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (picked != null) setState(() => line..expiry = picked..expiryFromCode = false);
  }

  Future<void> _readExpiryWithCamera(_Line line) async {
    final photo = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 1800);
    if (photo == null) return;
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(InputImage.fromFilePath(photo.path));
      final date = PharmacyScanParser.findExpiryInText(result.text);
      if (!mounted) return;
      if (date == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'expiry_not_found'))));
        await _pickExpiry(line);
      } else {
        setState(() => line..expiry = date..expiryFromCode = false);
      }
    } finally {
      recognizer.close();
      try {
        File(photo.path).deleteSync();
      } catch (_) {}
    }
  }

  bool _validate() {
    _invalid.clear();
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      if (l.expiry == null || (l.packCount <= 0 && l.looseCount <= 0)) _invalid.add(i);
    }
    setState(() {});
    return _invalid.isEmpty;
  }

  Future<void> _save() async {
    if (_lines.isEmpty || !_validate()) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'expiry_required'))));
      return;
    }
    final pharmacy = context.read<PharmacyProvider>();
    final before = pharmacy.pendingSyncCount;
    setState(() => _saving = true);
    try {
      await pharmacy.receive(
        _lines
            .map((l) => ReceiveLineDraft(
                  drugId: l.drug.id,
                  drugName: l.drug.name,
                  batchNumber: l.batch.text.trim().isEmpty ? null : l.batch.text.trim(),
                  expiryDate: l.expiry,
                  packs: l.packCount,
                  looseUnits: l.drug.unitsPerPack > 1 ? l.looseCount : 0,
                  purchasePrice: l.costValue,
                  sellingPrice: l.sellValue,
                ))
            .toList(),
        supplierId: _supplierId,
        invoiceNumber: _invoice.text.trim().isEmpty ? null : _invoice.text.trim(),
        paymentMethod: _supplierId == null ? 'cash' : _payment,
      );
      if (!mounted) return;
      final queued = pharmacy.pendingSyncCount > before;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ph(context, queued ? 'receipt_queued' : 'receipt_saved')),
        backgroundColor: queued ? Colors.orange.shade800 : Colors.green.shade700,
      ));
      setState(() {
        for (final l in _lines) {
          l.dispose();
        }
        _lines.clear();
        _invoice.clear();
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(phError(context, e)), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Enter the pack's cost in dollars; it is converted at the pharmacy's exchange rate.
  Future<void> _costInUsd(_Line l) async {
    final rate = context.read<PharmacyProvider>().usdRate;
    if (rate == null) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(ph(ctx, 'price_in_usd')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [PhNumberFormatter()],
          decoration: InputDecoration(prefixText: '\$ ', helperText: ph(ctx, 'usd_rate_now', args: {'rate': phMoney(ctx, rate)}), border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'ok'))),
        ],
      ),
    );
    final usd = phParseNum(ctrl.text);
    if (ok != true || usd == null) return;
    setState(() => l.cost.text = _Line._fmt((usd * rate).roundToDouble()));
  }

  /// Edits the chosen supplier, or adds one and chooses it.
  Future<void> _addOrEditSupplier() async {
    final id = _supplierId;
    final saved = id == null ? await editSupplier(context) : await editSupplierById(context, id);
    if (saved != null && mounted) setState(() => _supplierId = saved.id);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final pharmacy = context.watch<PharmacyProvider>();
    final total = _lines.fold<double>(0, (s, l) => s + l.lineTotal);
    final canOcr = !kIsWeb && (Platform.isAndroid || Platform.isIOS);

    return Scaffold(
      body: Column(
        children: [
          Material(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      // Rebuilt when a supplier is picked from outside (just added).
                      key: ValueKey(_supplierId),
                      initialValue: _supplierId,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: ph(context, 'supplier'), isDense: true, border: const OutlineInputBorder()),
                      items: [
                        DropdownMenuItem<String?>(value: null, child: Text(ph(context, 'no_supplier'))),
                        ...pharmacy.suppliers.map((s) => DropdownMenuItem<String?>(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))),
                      ],
                      onChanged: (v) => setState(() {
                        _supplierId = v;
                        if (v == null) _payment = 'cash';
                      }),
                    ),
                  ),
                  if (canEditSuppliers(context.watch<PermissionProvider>()))
                    IconButton(
                      icon: Icon(_supplierId == null ? Icons.add_business_outlined : Icons.edit_outlined),
                      tooltip: ph(context, _supplierId == null ? 'add_supplier' : 'edit_supplier'),
                      onPressed: _addOrEditSupplier,
                    )
                  else
                    const SizedBox(width: 8),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _invoice,
                      decoration: InputDecoration(labelText: ph(context, 'invoice'), isDense: true, border: const OutlineInputBorder()),
                    ),
                  ),
                ]),
                if (_supplierId != null) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'cash', icon: const Icon(Icons.payments_outlined), label: Text(ph(context, 'paid_on_delivery'))),
                        ButtonSegment(value: 'credit', icon: const Icon(Icons.schedule), label: Text(ph(context, 'on_supplier_credit'))),
                      ],
                      selected: {_payment},
                      onSelectionChanged: (v) => setState(() => _payment = v.first),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: Colors.teal.shade700),
                      onPressed: _openScanner,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(ph(context, 'scan_box')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () async {
                      final drug = await pickDrug(context, includeCatalog: true, allowCreate: true);
                      if (drug != null) _addLine(drug);
                    },
                    icon: const Icon(Icons.search),
                    label: Text(ph(context, 'search_catalog')),
                  ),
                ]),
                const SizedBox(height: 8),
                // Manual entry, in plain sight: a drug with no barcode, or when the camera is not handy.
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () async {
                    final drug = await showDrugForm(context);
                    if (drug != null) _addLine(drug);
                  },
                  icon: const Icon(Icons.add_circle_outline),
                  label: Text(ph(context, 'create_new_drug')),
                ),
                const SizedBox(height: 8),
                // A whole supplier invoice at once: JSON read off its photo by a free AI chat.
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: Colors.indigo),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InvoicePasteScreen())),
                  icon: const Icon(Icons.data_object),
                  label: Text(ph(context, 'inv_short')),
                ),
              ]),
            ),
          ),
          Expanded(
            child: _lines.isEmpty
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.local_shipping_outlined, size: 72, color: Colors.grey.shade300),
                      const SizedBox(height: 12),
                      Text(ph(context, 'empty_receipt'), style: TextStyle(color: Colors.grey.shade600)),
                      const SizedBox(height: 4),
                      Text(ph(context, 'scan_hint'), style: TextStyle(color: Colors.grey.shade500, fontSize: 12), textAlign: TextAlign.center),
                    ]),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
                    itemCount: _lines.length,
                    itemBuilder: (context, i) => _lineCard(context, i, canOcr),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: _lines.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black12)]),
                child: Row(children: [
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${ph(context, 'lines')}: ${_lines.length}', style: const TextStyle(fontSize: 12)),
                      Text('${ph(context, 'total_cost')}: ${phMoney(context, total)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ]),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: Colors.green.shade700),
                    onPressed: _saving ? null : _save,
                    icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                    label: Text(ph(context, 'save_receipt')),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _lineCard(BuildContext context, int i, bool canOcr) {
    final l = _lines[i];
    final drug = l.drug;
    final invalid = _invalid.contains(i);
    final expiryPast = l.expiry != null && l.expiry!.isBefore(DateTime.now());
    final belowCost = l.sellValue != null && l.sellValue! > 0 && l.costValue > l.sellValue!;
    InputDecoration deco(String label) => InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder());

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: invalid ? Colors.red : Colors.transparent, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(drug.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                Text(
                  [drug.strength, drug.formCategory, if (drug.unitsPerPack > 1) '${drug.unitsPerPack} × ${drug.unitName?.isNotEmpty == true ? drug.unitName : ph(context, 'units')}']
                      .whereType<String>()
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ]),
            ),
            IconButton(
              tooltip: ph(context, 'remove'),
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: () => setState(() {
                _lines.removeAt(i).dispose();
                _invalid.clear();
              }),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: l.batch, decoration: deco(ph(context, 'batch_no')))),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: () => _pickExpiry(l),
                child: InputDecorator(
                  decoration: deco(ph(context, 'expiry')).copyWith(
                    errorText: invalid && l.expiry == null ? ph(context, 'expiry_required') : (expiryPast ? ph(context, 'expiry_past') : null),
                    helperText: l.expiryFromCode ? ph(context, 'expiry_from_code') : null,
                    suffixIcon: canOcr
                        ? IconButton(
                            tooltip: ph(context, 'read_expiry_camera'),
                            icon: const Icon(Icons.document_scanner_outlined),
                            onPressed: () => _readExpiryWithCamera(l),
                          )
                        : const Icon(Icons.event),
                  ),
                  child: Text(phDate(l.expiry)),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: l.packs,
                keyboardType: TextInputType.number,
                inputFormatters: const [PhNumberFormatter(decimal: false)],
                decoration: deco(ph(context, 'packs_qty')).copyWith(
                  errorText: invalid && l.packCount <= 0 && l.looseCount <= 0 ? ph(context, 'qty_required') : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (drug.unitsPerPack > 1) ...[
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: l.loose,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [PhNumberFormatter(decimal: false)],
                  decoration: deco(ph(context, 'loose_units')),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: l.cost,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [PhNumberFormatter()],
                decoration: deco(ph(context, 'purchase_price_pack')).copyWith(
                  suffixIcon: context.read<PharmacyProvider>().usdRate == null
                      ? null
                      : IconButton(
                          tooltip: ph(context, 'price_in_usd'),
                          icon: const Icon(Icons.attach_money, size: 20),
                          onPressed: () => _costInUsd(l),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: l.sell,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [PhNumberFormatter()],
                decoration: deco(ph(context, 'selling_price_pack')).copyWith(errorText: belowCost ? ph(context, 'sell_below_cost') : null),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
