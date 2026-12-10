import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_picker.dart';
import 'ph_strings.dart';

/// Browses the drugs in stock, filtered by category, form and shelf box, and adds them to the
/// sale with a tap. The sheet stays open so several items can be added in one go.
Future<void> showStockBrowser(BuildContext context, {required void Function(PharmacyDrug) onAdd}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _StockBrowser(onAdd: onAdd),
  );
}

/// The in-stock drugs that match [query] and the chosen filters, by name.
List<PharmacyDrug> stockBrowserList(
  Iterable<PharmacyDrug> drugs, {
  String query = '',
  String? category,
  String? form,
  String? box,
}) =>
    drugs
        .where((d) =>
            d.quantity > 0 &&
            (category == null || d.category == category) &&
            (form == null || d.formCategory == form) &&
            (box == null || d.box == box) &&
            drugMatches(d, query))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

class _StockBrowser extends StatefulWidget {
  final void Function(PharmacyDrug) onAdd;
  const _StockBrowser({required this.onAdd});

  @override
  State<_StockBrowser> createState() => _StockBrowserState();
}

class _StockBrowserState extends State<_StockBrowser> {
  String _q = '';
  String? _category;
  String? _form;
  String? _box;
  final Map<String, int> _added = {};

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final stocked = pharmacy.drugs.where((d) => d.quantity > 0).toList();
    final cats = stocked.map((d) => d.category).toSet().toList()..sort();
    final forms = stocked.map((d) => d.formCategory).toSet().toList()..sort();
    final boxes = stocked.map((d) => d.box).whereType<String>().where((b) => b.isNotEmpty).toSet().toList()..sort();
    final list = stockBrowserList(stocked, query: _q, category: _category, form: _form, box: _box);
    final addedCount = _added.values.fold<int>(0, (a, b) => a + b);

    Widget filter(String label, String? value, List<String> options, String Function(String) text, ValueChanged<String?> onChanged) {
      if (options.length < 2) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: PopupMenuButton<String>(
          onSelected: (v) => onChanged(v.isEmpty ? null : v),
          itemBuilder: (_) => [
            PopupMenuItem(value: '', child: Text(ph(context, 'all'))),
            for (final o in options) PopupMenuItem(value: o, child: Text(text(o))),
          ],
          child: Chip(
            avatar: Icon(Icons.filter_list, size: 18, color: value == null ? Colors.grey : Colors.teal),
            label: Text(value == null ? label : '$label: ${text(value)}'),
            backgroundColor: value == null ? null : Colors.teal.shade50,
            onDeleted: value == null ? null : () => onChanged(null),
          ),
        ),
      );
    }

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.9,
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.inventory_2, color: Colors.teal),
          title: Text(ph(context, 'pick_from_stock'), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(ph(context, 'pick_from_stock_hint', args: {'n': list.length})),
          trailing: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(addedCount == 0 ? ph(context, 'sb_close') : '${ph(context, 'sb_done')} ($addedCount)'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            decoration: InputDecoration(
              hintText: ph(context, 'search_drugs'),
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            filter(ph(context, 'category'), _category, cats, (c) => phCat(context, c), (v) => setState(() => _category = v)),
            filter(ph(context, 'form'), _form, forms, (f) => phCat(context, f), (v) => setState(() => _form = v)),
            filter(ph(context, 'sb_box'), _box, boxes, (b) => b, (v) => setState(() => _box = v)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: list.isEmpty
              ? Center(child: Text(ph(context, 'no_drugs')))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final d = list[i];
                    final n = _added[d.id] ?? 0;
                    return ListTile(
                      title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text([
                        phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName),
                        if ((d.strength ?? '').isNotEmpty) d.strength!,
                        if ((d.box ?? '').isNotEmpty) d.box!,
                      ].join(' · ')),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(phMoney(context, d.sellingPrice), style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(width: 4),
                        n == 0
                            ? const Icon(Icons.add_circle, color: Colors.teal, size: 30)
                            : Badge(
                                label: Text('$n'),
                                backgroundColor: Colors.teal,
                                child: const Icon(Icons.check_circle, color: Colors.teal, size: 30),
                              ),
                      ]),
                      onTap: () {
                        widget.onAdd(d);
                        setState(() => _added[d.id] = n + 1);
                      },
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
