import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_drug.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_form_sheet.dart';
import 'ph_strings.dart';

/// The kinds a seller can pick for an item that is not in the catalog.
const adHocItemTypes = ['drug', 'supplies', 'cosmetics', 'baby', 'other'];

IconData adHocTypeIcon(String? type) => switch (type) {
      'drug' => Icons.medication,
      'supplies' => Icons.medical_services,
      'cosmetics' => Icons.spa,
      'baby' => Icons.child_care,
      _ => Icons.inventory_2,
    };

/// What the seller chose in the sheet: a line for an item not in the catalog, or a stocked drug
/// the typed name turned out to match.
class AdHocChoice {
  final TransactionItem? item;
  final PharmacyDrug? stocked;
  const AdHocChoice.item(TransactionItem this.item) : stocked = null;
  const AdHocChoice.stocked(PharmacyDrug this.stocked) : item = null;
}

/// Asks for the name, type, price and quantity of an item that is not in the catalog.
/// [existing] edits a line already in the cart (same id).
Future<AdHocChoice?> showAdHocItemSheet(BuildContext context, {String? name, String? barcode, TransactionItem? existing}) {
  return showModalBottomSheet<AdHocChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AdHocItemSheet(name: name, barcode: barcode, existing: existing),
  );
}

class _AdHocItemSheet extends StatefulWidget {
  final String? name;
  final String? barcode;
  final TransactionItem? existing;
  const _AdHocItemSheet({this.name, this.barcode, this.existing});

  @override
  State<_AdHocItemSheet> createState() => _AdHocItemSheetState();
}

class _AdHocItemSheetState extends State<_AdHocItemSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _price;
  late final TextEditingController _qty;
  late final TextEditingController _cost;
  late String _type;
  String? _barcode;

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.drugName ?? widget.name ?? '');
    _price = TextEditingController(text: e == null ? '' : _num(e.pricePerUnit));
    _qty = TextEditingController(text: '${e?.quantity ?? 1}');
    _cost = TextEditingController(text: e?.unitCost == null ? '' : _num(e!.unitCost!));
    _type = e?.itemType ?? 'drug';
    _barcode = e?.barcode ?? widget.barcode;
    if (e == null) {
      // A barcode or name sold before brings back its last price, type and cost.
      final prev = context.read<PharmacyProvider>().findAdHocSold(name: widget.name, barcode: widget.barcode);
      if (prev != null) _fill(prev);
    }
  }

  void _fill(AdHocSoldItem prev) {
    if (_name.text.trim().isEmpty) _name.text = prev.name;
    _price.text = _num(prev.lastPrice);
    _type = prev.itemType;
    if (prev.lastCost != null && _cost.text.isEmpty) _cost.text = _num(prev.lastCost!);
  }

  @override
  void dispose() {
    for (final c in [_name, _price, _qty, _cost]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final price = phParseNum(_price.text) ?? 0;
    if (price == 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(ph(ctx, 'adhoc_zero_price')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final qty = phParseInt(_qty.text) ?? 1;
    final cost = phParseNum(_cost.text);
    final id = widget.existing?.drugId ?? '${TransactionItem.adHocPrefix}${const Uuid().v4()}';
    Navigator.pop(
      context,
      AdHocChoice.item(TransactionItem(
        drugId: id,
        drugName: _name.text.trim(),
        quantity: qty,
        pricePerUnit: price,
        subtotal: price * qty,
        itemType: _type,
        unitCost: cost,
        barcode: _barcode?.trim().isEmpty == true ? null : _barcode?.trim(),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final typed = _name.text.trim().toLowerCase();
    final stocked = typed.length < 3 ? null : pharmacy.drugs.where((d) => d.name.trim().toLowerCase() == typed).firstOrNull;
    final prev = widget.existing != null || typed.isEmpty ? null : pharmacy.findAdHocSold(name: typed);
    final showPrev = prev != null && _num(prev.lastPrice) != _price.text.trim();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.add_shopping_cart, color: Colors.deepPurple),
              const SizedBox(width: 8),
              Expanded(child: Text(ph(context, 'adhoc_title'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ]),
            if (_barcode != null && _barcode!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('${ph(context, 'barcode')}: $_barcode', style: TextStyle(color: Colors.grey.shade700)),
              ),
            TextFormField(
              controller: _name,
              autofocus: widget.existing == null && (widget.name ?? '').isEmpty,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: ph(context, 'adhoc_name'), border: const OutlineInputBorder(), prefixIcon: Icon(adHocTypeIcon(_type))),
              validator: (v) => (v == null || v.trim().isEmpty) ? ph(context, 'required') : null,
              onChanged: (_) => setState(() {}),
            ),
            if (stocked != null)
              Card(
                color: Colors.amber.shade50,
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.info_outline, color: Colors.orange),
                  title: Text(ph(context, 'adhoc_in_catalog', args: {'name': stocked.name})),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(context, AdHocChoice.stocked(stocked)),
                    child: Text(ph(context, 'adhoc_use_catalog')),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(ph(context, 'adhoc_type'), style: TextStyle(color: Colors.grey.shade700)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final t in adHocItemTypes)
                ChoiceChip(
                  avatar: Icon(adHocTypeIcon(t), size: 18),
                  label: Text(ph(context, 'adhoc_type_$t')),
                  selected: _type == t,
                  onSelected: (_) => setState(() => _type = t),
                ),
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 3,
                child: TextFormField(
                  controller: _price,
                  autofocus: widget.existing == null && (widget.name ?? '').isNotEmpty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [PhNumberFormatter()],
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(labelText: ph(context, 'adhoc_price'), border: const OutlineInputBorder()),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return ph(context, 'price_required');
                    final p = phParseNum(v);
                    return p == null || p < 0 ? ph(context, 'invalid_number') : null;
                  },
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextFormField(
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [PhNumberFormatter(decimal: false)],
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(labelText: ph(context, 'adhoc_qty'), border: const OutlineInputBorder()),
                  validator: (v) => (phParseInt(v ?? '') ?? 0) <= 0 ? ph(context, 'invalid_number') : null,
                ),
              ),
            ]),
            if (showPrev)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.history, size: 18),
                  label: Text('${ph(context, 'adhoc_last_price', args: {'price': phMoney(context, prev.lastPrice)})} · ${ph(context, 'adhoc_use_price')}'),
                  onPressed: () => setState(() => _fill(prev)),
                ),
              ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [PhNumberFormatter()],
              decoration: InputDecoration(labelText: ph(context, 'adhoc_cost'), border: const OutlineInputBorder(), isDense: true),
              validator: (v) => (v != null && v.trim().isNotEmpty && phParseNum(v) == null) ? ph(context, 'invalid_number') : null,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Colors.deepPurple),
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(widget.existing == null ? ph(context, 'adhoc_add_to_cart') : ph(context, 'save')),
              onPressed: _submit,
            ),
          ]),
        ),
      ),
    );
  }
}

/// After a sale with items not in the catalog: offers to add each to stock, prefilled.
Future<void> suggestAddingAdHocItems(BuildContext context, List<TransactionItem> items) async {
  final pending = [...items.where((i) => i.isAdHoc)];
  if (pending.isEmpty) return;
  final pharmacy = context.read<PharmacyProvider>();
  pending.removeWhere((i) => pharmacy.drugs.any((d) => d.name.trim().toLowerCase() == i.drugName.trim().toLowerCase()));
  if (pending.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            leading: const Icon(Icons.playlist_add, color: Colors.deepPurple),
            title: Text(ph(ctx, 'adhoc_suggest_title'), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(ph(ctx, 'adhoc_suggest_body')),
          ),
          const Divider(height: 1),
          for (final i in pending)
            ListTile(
              leading: Icon(adHocTypeIcon(i.itemType)),
              title: Text(i.drugName),
              subtitle: Text(phMoney(ctx, i.pricePerUnit)),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final saved = await addAdHocToCatalog(ctx, name: i.drugName, price: i.pricePerUnit, barcode: i.barcode);
                  if (saved != null) {
                    setSheet(() => pending.remove(i));
                    if (pending.isEmpty && ctx.mounted) Navigator.pop(ctx);
                  }
                },
                child: Text(ph(ctx, 'adhoc_add_to_catalog')),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'adhoc_later'))),
          ),
        ]),
      ),
    ),
  );
}

/// Opens the drug form prefilled from an item sold outside the catalog.
Future<PharmacyDrug?> addAdHocToCatalog(BuildContext context, {required String name, required double price, String? barcode}) async {
  final messenger = ScaffoldMessenger.of(context);
  final added = ph(context, 'adhoc_added', args: {'name': name});
  final saved = await showDrugForm(context, name: name, price: price, barcode: barcode);
  if (saved != null) messenger.showSnackBar(SnackBar(backgroundColor: Colors.green.shade700, content: Text(added)));
  return saved;
}

/// Items sold that are not in the catalog, most sold first, each with "Add to stock".
class AdHocItemsScreen extends StatelessWidget {
  const AdHocItemsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = context.watch<PharmacyProvider>().adHocSoldItems;
    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'adhoc_report_title'))),
      body: items.isEmpty
          ? Center(child: Text(ph(context, 'adhoc_none')))
          : ListView.separated(
              itemCount: items.length + 1,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(ph(context, 'adhoc_report_hint'), style: TextStyle(color: Colors.grey.shade700)),
                  );
                }
                final it = items[i - 1];
                return ListTile(
                  leading: CircleAvatar(backgroundColor: Colors.deepPurple.shade50, child: Icon(adHocTypeIcon(it.itemType), color: Colors.deepPurple)),
                  title: Text(it.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text([
                    ph(context, 'adhoc_times', args: {'n': it.timesSold}),
                    '${ph(context, 'adhoc_qty')}: ${it.quantity}',
                    phMoney(context, it.total),
                    phDate(it.lastSold),
                  ].join('  ·  ')),
                  isThreeLine: true,
                  trailing: FilledButton.tonal(
                    onPressed: () => addAdHocToCatalog(context, name: it.name, price: it.lastPrice, barcode: it.barcode),
                    child: Text(ph(context, 'adhoc_add_to_catalog')),
                  ),
                );
              },
            ),
    );
  }
}
