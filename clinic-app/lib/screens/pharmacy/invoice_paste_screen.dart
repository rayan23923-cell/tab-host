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
import 'drug_picker.dart';
import 'ph_strings.dart';

/// Receiving a supplier's invoice from JSON: copy the ready instructions into a free AI chat with
/// a photo of the invoice, paste its reply here, check the lines, save. Drugs are matched by
/// barcode, then name; missing ones are added; the supplier is found or added.
class InvoicePasteScreen extends StatefulWidget {
  const InvoicePasteScreen({super.key});

  @override
  State<InvoicePasteScreen> createState() => _InvoicePasteScreenState();
}

/// One invoice line and what it will be received as.
class _Row {
  final InvoiceLine line;
  /// The existing drug it goes to; null means a new drug.
  PharmacyDrug? drug;
  bool include = true;
  _Row(this.line, this.drug);

  bool get valid => line.expiry != null && line.totalPacks > 0;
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
      setState(() {
        _doc = doc;
        _rows = doc.items.map((l) => _Row(l, _match(p.drugs, l))).toList();
        _supplierChoice = supplier?.id ?? (doc.supplier != null ? _newSupplier : null);
        _invoiceNo.text = doc.invoiceNumber ?? '';
        _date = doc.invoiceDate;
        _payment = doc.paymentMethod;
        _error = null;
        _showErrors = false;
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

  double _newSellPrice(InvoiceLine l) => l.sellingPrice ?? (l.price * (1 + _marginPct / 100)).roundToDouble();

  Future<void> _editRow(_Row r) async {
    final l = r.line;
    final name = TextEditingController(text: l.name);
    final qty = TextEditingController(text: '${l.quantity}');
    final bonus = TextEditingController(text: '${l.bonus}');
    final price = TextEditingController(text: _fmt(l.price));
    final total = TextEditingController(text: l.total == null ? '' : _fmt(l.total!));
    final sell = TextEditingController(text: l.sellingPrice == null ? '' : _fmt(l.sellingPrice!));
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
            Row(children: [
              Expanded(child: TextField(controller: qty, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ph(ctx, 'inv_packs')))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: bonus, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ph(ctx, 'inv_bonus')))),
            ]),
            Row(children: [
              Expanded(child: TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: ph(ctx, 'inv_price')))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: total, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: ph(ctx, 'inv_line_total')))),
            ]),
            TextField(controller: sell, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: ph(ctx, 'inv_sell_price'))),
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
        l.price = invoiceNumber(price.text) ?? l.price;
        l.total = invoiceNumber(total.text);
        l.sellingPrice = invoiceNumber(sell.text);
        l.batch = batch.text.trim().isEmpty ? null : batch.text.trim();
        l.expiry = expiry;
        r.drug = drug;
      });
    }
    for (final c in [name, qty, bonus, price, total, sell, batch]) {
      c.dispose();
    }
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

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
              lowStockThreshold: 2,
              supplierId: supplierId,
            );
            await p.addDrug(drug);
            created[key] = drug;
          }
          r.drug = drug;
        }
        drafts.add(ReceiveLineDraft(
          drugId: drug.id,
          drugName: drug.name,
          batchNumber: l.batch,
          expiryDate: l.expiry,
          packs: l.totalPacks,
          looseUnits: 0,
          purchasePrice: l.effectiveCost,
          sellingPrice: l.sellingPrice ?? (isNew ? _newSellPrice(l) : null),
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
          if (_rows.any((r) => r.drug == null)) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _margin,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: ph(context, 'inv_margin'),
                helperText: ph(context, 'inv_margin_help'),
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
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

  Widget _lineCard(_Row r) {
    final l = r.line;
    final bad = _showErrors && r.include && !r.valid;
    final isNew = r.drug == null;
    return Card(
      shape: bad ? RoundedRectangleBorder(side: const BorderSide(color: Colors.red, width: 2), borderRadius: BorderRadius.circular(12)) : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _editRow(r),
        child: Opacity(
          opacity: r.include ? 1 : 0.45,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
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
                    Text('${ph(context, 'inv_price')}: ${phMoney(context, l.price)}'),
                    Text('${ph(context, 'inv_line_total')}: ${phMoney(context, l.lineTotal)}'),
                  ]),
                  Text(
                    l.expiry == null ? ph(context, 'inv_no_expiry') : '${ph(context, 'expiry')}: ${phDate(l.expiry)}',
                    style: TextStyle(color: l.expiry == null ? Colors.red : null, fontSize: 13),
                  ),
                  if (l.bonus > 0) Text(ph(context, 'inv_effective_cost', args: {'v': phMoney(context, l.effectiveCost)}), style: const TextStyle(fontSize: 12)),
                  if (isNew && r.include) Text('${ph(context, 'selling_price_pack')}: ${phMoney(context, _newSellPrice(l))}', style: const TextStyle(fontSize: 12)),
                  if (l.totalMismatch) Text(ph(context, 'inv_mismatch'), style: TextStyle(color: Colors.orange.shade900, fontSize: 12)),
                ]),
              ),
              const Icon(Icons.edit, size: 18, color: Colors.grey),
            ]),
          ),
        ),
      ),
    );
  }
}
