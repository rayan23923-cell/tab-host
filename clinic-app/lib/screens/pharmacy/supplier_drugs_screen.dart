import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_batch.dart';
import '../../models/pharmacy_drug.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_detail_screen.dart';
import 'drug_form_sheet.dart';
import 'drug_picker.dart';
import 'ph_strings.dart';

Future<void> openSupplierDrugs(BuildContext context, {required String supplierId, required String name}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => SupplierDrugsScreen(supplierId: supplierId, name: name)));

void _snack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
    content: Text(text),
  ));
}

/// The drugs of one supplier: those linked to it, and those ever received from it. Each can be
/// edited from here: prices in a small sheet, everything else in the drug's own form.
class SupplierDrugsScreen extends StatefulWidget {
  final String supplierId;
  final String name;
  const SupplierDrugsScreen({super.key, required this.supplierId, required this.name});

  @override
  State<SupplierDrugsScreen> createState() => _SupplierDrugsScreenState();
}

class _SupplierDrugsScreenState extends State<SupplierDrugsScreen> {
  /// Batches received from this supplier (sold out ones included), by drug.
  Map<String, List<PharmacyBatch>> _batches = const {};
  String _q = '';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(syncDrugs: true));
  }

  /// [syncDrugs] also pulls the drugs, so an edit starts from the server's current stock.
  Future<void> _load({bool syncDrugs = false}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    final pharmacy = context.read<PharmacyProvider>();
    try {
      if (syncDrugs) await pharmacy.syncDrugsRemote();
      final all = await pharmacy.fetchBatches(null, includeEmpty: true);
      final mine = <String, List<PharmacyBatch>>{};
      for (final b in all.where((b) => b.supplierId == widget.supplierId)) {
        (mine[b.drugId] ??= []).add(b);
      }
      _batches = mine;
    } catch (_) {
      // Server away: the linked drugs on this device are still listed.
    }
    if (mounted) setState(() => _loading = false);
  }

  /// The newest batch from this supplier that still has stock.
  PharmacyBatch? _latestInStock(String drugId) {
    final list = (_batches[drugId] ?? const <PharmacyBatch>[]).where((b) => b.quantity > 0).toList()
      ..sort((a, b) => (b.receivedAt ?? DateTime(2000)).compareTo(a.receivedAt ?? DateTime(2000)));
    return list.firstOrNull;
  }

  Future<void> _editPrices(PharmacyDrug drug) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PriceSheet(drug: drug, batch: _latestInStock(drug.id)),
    );
    if (saved != true || !mounted) return;
    _snack(context, ph(context, 'saved'));
    await _load();
  }

  Future<bool> _ask(String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  Future<void> _save(PharmacyDrug drug) async {
    try {
      await context.read<PharmacyProvider>().saveDrugOnServer(drug);
      if (mounted) _snack(context, ph(context, 'saved'));
    } catch (e) {
      if (mounted) _snack(context, phError(context, e), error: true);
    }
  }

  Future<void> _add() async {
    final drug = await pickDrug(context, includeCatalog: true, allowCreate: true);
    if (drug == null || !mounted || drug.supplierId == widget.supplierId) return;
    final from = context.read<PharmacyProvider>().suppliers.where((s) => s.id == drug.supplierId).firstOrNull;
    if (from != null && !await _ask(ph(context, 'move_drug_q', args: {'name': drug.name, 'from': from.name, 'to': widget.name}), ph(context, 'move'))) return;
    if (mounted) await _save(drug.copyWith(supplierId: widget.supplierId));
  }

  Future<void> _unlink(PharmacyDrug drug) async {
    if (await _ask(ph(context, 'unlink_drug_q', args: {'name': drug.name}), ph(context, 'unlink_drug')) && mounted) {
      await _save(drug.copyWith(clearSupplier: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    final all = pharmacy.drugs.where((d) => d.supplierId == widget.supplierId || _batches.containsKey(d.id)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final shown = all.where((d) => drugMatches(d, phNormalizeDigits(_q))).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(ph(context, 'supplier_drugs_of', args: {'name': widget.name})),
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: ph(context, 'refresh_list'), onPressed: _loading ? null : () => _load(syncDrugs: true))],
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(icon: const Icon(Icons.add), label: Text(ph(context, 'add_drug_to_supplier')), onPressed: _add)
          : null,
      body: Column(children: [
        SizedBox(height: 3, child: _loading ? const LinearProgressIndicator() : null),
        if (all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 4),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: ph(context, 'search_drugs'),
                prefixIcon: const Icon(Icons.search),
                suffixText: ph(context, 'drugs_count', args: {'n': shown.length}),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: _loading
                      ? null
                      : Padding(padding: const EdgeInsets.all(32), child: Text(ph(context, all.isEmpty ? 'supplier_no_drugs' : 'no_drugs'), textAlign: TextAlign.center)),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => _card(shown[i], canEdit),
                ),
        ),
      ]),
    );
  }

  Widget _card(PharmacyDrug d, bool canEdit) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final details = [d.genericName, d.strength].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    Widget price(String label, String value, {Color? color}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: muted),
            Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
          ]),
        );
    final profit = d.sellingPrice - d.purchasePrice;
    final hasBoth = d.purchasePrice > 0 && d.sellingPrice > 0;
    return Card(
      key: ValueKey(d.id),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canEdit ? () => _editPrices(d) : null,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  if (details.isNotEmpty) Text(details, style: muted),
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'unlink') return _unlink(d);
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: d.id)));
                  _load();
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(value: 'batches', child: Text(ph(ctx, 'batches_expiry'))),
                  // A drug received from this supplier stays listed whatever it is linked to.
                  if (canEdit && d.supplierId == widget.supplierId && !_batches.containsKey(d.id)) PopupMenuItem(value: 'unlink', child: Text(ph(ctx, 'unlink_drug'))),
                ],
              ),
            ]),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              price(ph(context, 'cost'), phMoney(context, d.purchasePrice)),
              price(ph(context, 'pack_price'), phMoney(context, d.sellingPrice), color: scheme.primary),
              price(ph(context, 'stock'), phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName), color: d.isOutOfStock ? scheme.error : null),
            ]),
            if (hasBoth)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  ph(context, 'margin_now', args: {'pct': (profit / d.purchasePrice * 100).toStringAsFixed(0), 'amount': phMoney(context, profit)}),
                  style: TextStyle(fontSize: 12, color: profit < 0 ? scheme.error : Colors.green.shade700),
                ),
              ),
            if (canEdit) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 4, children: [
                FilledButton.tonalIcon(
                  style: _compact,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: Text(ph(context, 'edit_prices')),
                  onPressed: () => _editPrices(d),
                ),
                OutlinedButton.icon(
                  style: _compact,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(ph(context, 'edit_drug')),
                  onPressed: () async {
                    await showDrugForm(context, drug: d);
                    _load();
                  },
                ),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  static const _compact = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 40)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold)),
  );
}

/// Purchase and selling prices of one drug, with the profit as they are typed.
class _PriceSheet extends StatefulWidget {
  final PharmacyDrug drug;

  /// The delivery whose cost is corrected together with the drug's purchase price.
  final PharmacyBatch? batch;
  const _PriceSheet({required this.drug, this.batch});

  @override
  State<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<_PriceSheet> {
  static String _num(double v) => v == 0 ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');

  double get _oldCost => widget.batch?.purchasePrice ?? widget.drug.purchasePrice;

  late final _buy = TextEditingController(text: _num(_oldCost));
  late final _sell = TextEditingController(text: _num(widget.drug.sellingPrice));
  late final _unit = TextEditingController(text: _num(widget.drug.unitPrice ?? 0));
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_buy, _sell, _unit]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final sell = phParseNum(_sell.text) ?? 0;
    if (sell <= 0) return setState(() => _error = ph(context, 'price_required'));
    setState(() {
      _busy = true;
      _error = null;
    });
    final pharmacy = context.read<PharmacyProvider>();
    final buy = phParseNum(_buy.text) ?? 0;
    final unit = phParseNum(_unit.text);
    // Start from the drug as it is now: its stock may have changed while the sheet was open.
    final now = pharmacy.drugs.where((d) => d.id == widget.drug.id).firstOrNull ?? widget.drug;
    try {
      await pharmacy.saveDrugOnServer(now.copyWith(
        purchasePrice: buy,
        sellingPrice: sell,
        unitPrice: unit,
        clearUnitPrice: unit == null || unit <= 0,
      ));
      final b = widget.batch;
      if (b != null && buy != b.purchasePrice) {
        await pharmacy.updateBatch(b, batchNumber: b.batchNumber, expiryDate: b.expiryDate, purchasePrice: buy);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = phError(context, e);
        });
      }
    }
  }

  Widget _field(TextEditingController c, String key, {String? helper, String? hint, bool autofocus = false}) => TextField(
        controller: c,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: const [PhNumberFormatter()],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: ph(context, key), helperText: helper, helperMaxLines: 3, hintText: hint, border: const OutlineInputBorder()),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buy = phParseNum(_buy.text) ?? 0;
    final sell = phParseNum(_sell.text) ?? 0;
    final upp = widget.drug.unitsPerPack;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 20, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.drug.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 18),
          _field(_buy, 'purchase_price_pack', helper: widget.batch == null ? null : ph(context, 'purchase_edit_note')),
          const SizedBox(height: 14),
          _field(_sell, 'selling_price_pack'),
          if (buy > 0) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final pct in [10, 15, 20, 25, 30])
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text('+$pct%'),
                  onPressed: () => setState(() => _sell.text = _num(((phParseNum(_buy.text) ?? 0) * (100 + pct) / 100).roundToDouble())),
                ),
            ]),
          ],
          if (upp > 1) ...[
            const SizedBox(height: 14),
            _field(_unit, 'unit_price', hint: sell > 0 ? (sell / upp).toStringAsFixed(0) : null),
          ],
          if (buy > 0 && sell > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                sell < buy
                    ? ph(context, 'below_cost')
                    : ph(context, 'margin_now', args: {'pct': ((sell - buy) / buy * 100).toStringAsFixed(0), 'amount': phMoney(context, sell - buy)}),
                style: TextStyle(fontWeight: FontWeight.bold, color: sell < buy ? scheme.error : Colors.green.shade700),
              ),
            ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: scheme.error))),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
              label: Text(ph(context, 'save_changes')),
              onPressed: _busy ? null : _save,
            ),
          ),
        ]),
      ),
    );
  }
}
