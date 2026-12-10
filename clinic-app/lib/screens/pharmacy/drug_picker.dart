import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_form_sheet.dart';
import 'ph_strings.dart';

bool drugMatches(PharmacyDrug d, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return d.name.toLowerCase().contains(q) ||
      (d.genericName?.toLowerCase().contains(q) ?? false) ||
      (d.barcode?.contains(q) ?? false) ||
      (d.code?.toLowerCase().contains(q) ?? false) ||
      (d.strength?.toLowerCase().contains(q) ?? false);
}

/// Search sheet for choosing a drug. [includeCatalog] also lists drugs with no stock (the
/// national catalog); [allowCreate] offers adding a new drug when nothing fits.
Future<PharmacyDrug?> pickDrug(BuildContext context, {bool includeCatalog = false, bool allowCreate = false}) {
  return showModalBottomSheet<PharmacyDrug>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DrugPicker(includeCatalog: includeCatalog, allowCreate: allowCreate),
  );
}

class _DrugPicker extends StatefulWidget {
  final bool includeCatalog;
  final bool allowCreate;
  const _DrugPicker({required this.includeCatalog, required this.allowCreate});

  @override
  State<_DrugPicker> createState() => _DrugPickerState();
}

class _DrugPickerState extends State<_DrugPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final list = pharmacy.drugs
        .where((d) => (widget.includeCatalog || d.quantity > 0) && drugMatches(d, _q))
        .toList()
      ..sort((a, b) {
        // Stocked drugs first, then by name.
        final s = (b.quantity > 0 ? 1 : 0) - (a.quantity > 0 ? 1 : 0);
        return s != 0 ? s : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final shown = list.take(200).toList();

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(
              hintText: ph(context, 'search_drugs'),
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        if (widget.allowCreate)
          ListTile(
            leading: const Icon(Icons.add_box, color: Colors.teal),
            title: Text(ph(context, 'create_new_drug')),
            subtitle: _q.isEmpty ? null : Text(_q),
            onTap: () async {
              final created = await showDrugForm(context, name: _q.trim().isEmpty ? null : _q.trim());
              if (created != null && context.mounted) Navigator.pop(context, created);
            },
          ),
        const Divider(height: 1),
        Expanded(
          child: shown.isEmpty
              ? Center(child: Text(ph(context, 'no_drugs')))
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final d = shown[i];
                    return ListTile(
                      dense: true,
                      title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text([d.genericName, d.strength, d.formCategory].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
                      trailing: Text(
                        d.quantity > 0 ? phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName) : '0',
                        style: TextStyle(color: d.quantity > 0 ? Colors.green.shade700 : Colors.grey),
                      ),
                      onTap: () => Navigator.pop(context, d),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
