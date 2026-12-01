import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import 'pharmacy_scanner.dart';
import 'ph_strings.dart';

/// Product details of a drug: names, form, pack size, prices, shelf and barcode. Stock itself is
/// never typed here; it changes only through receiving, sales, returns and recorded corrections.
/// Returns the saved drug, or null if cancelled.
Future<PharmacyDrug?> showDrugForm(BuildContext context, {PharmacyDrug? drug, String? barcode, String? name}) {
  return Navigator.of(context).push<PharmacyDrug>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => DrugFormPage(drug: drug, barcode: barcode, initialName: name)),
  );
}

class DrugFormPage extends StatefulWidget {
  final PharmacyDrug? drug;
  final String? barcode;
  final String? initialName;
  const DrugFormPage({super.key, this.drug, this.barcode, this.initialName});

  @override
  State<DrugFormPage> createState() => _DrugFormPageState();
}

class _DrugFormPageState extends State<DrugFormPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _generic;
  late final TextEditingController _strength;
  late final TextEditingController _barcode;
  late final TextEditingController _manufacturer;
  late final TextEditingController _unitsPerPack;
  late final TextEditingController _unitName;
  late final TextEditingController _sellPack;
  late final TextEditingController _sellUnit;
  late final TextEditingController _reorder;
  late final TextEditingController _boxPosition;
  String? _category;
  String? _form_;
  String? _box;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.drug;
    _name = TextEditingController(text: d?.name ?? widget.initialName ?? '');
    _generic = TextEditingController(text: d?.genericName ?? '');
    _strength = TextEditingController(text: d?.strength ?? '');
    _barcode = TextEditingController(text: d?.barcode ?? widget.barcode ?? '');
    _manufacturer = TextEditingController(text: d?.manufacturer ?? '');
    _unitsPerPack = TextEditingController(text: '${d?.unitsPerPack ?? 1}');
    _unitName = TextEditingController(text: d?.unitName ?? '');
    _sellPack = TextEditingController(text: d == null || d.sellingPrice == 0 ? '' : _num(d.sellingPrice));
    _sellUnit = TextEditingController(text: d?.unitPrice == null ? '' : _num(d!.unitPrice!));
    _reorder = TextEditingController(text: '${d?.lowStockThreshold ?? 5}');
    _boxPosition = TextEditingController(text: d?.boxPosition ?? '');
    _category = d?.category;
    _form_ = d?.formCategory;
    _box = d?.box;
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in [_name, _generic, _strength, _barcode, _manufacturer, _unitsPerPack, _unitName, _sellPack, _sellUnit, _reorder, _boxPosition]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final pharmacy = context.read<PharmacyProvider>();
    final upp = int.tryParse(_unitsPerPack.text.trim()) ?? 1;
    final base = widget.drug;
    final drug = (base ??
            PharmacyDrug(id: const Uuid().v4(), name: '', category: 'Other', formCategory: 'Other'))
        .copyWith(
      name: _name.text.trim(),
      genericName: _generic.text.trim(),
      strength: _strength.text.trim(),
      barcode: _barcode.text.trim(),
      manufacturer: _manufacturer.text.trim(),
      unitsPerPack: upp < 1 ? 1 : upp,
      unitName: _unitName.text.trim(),
      sellingPrice: double.tryParse(_sellPack.text.trim()) ?? 0,
      unitPrice: double.tryParse(_sellUnit.text.trim()),
      clearUnitPrice: _sellUnit.text.trim().isEmpty,
      lowStockThreshold: int.tryParse(_reorder.text.trim()) ?? 5,
      boxPosition: _boxPosition.text.trim(),
      category: _category ?? 'Other',
      formCategory: _form_ ?? 'Other',
      box: _box,
    );
    setState(() => _saving = true);
    try {
      PharmacyDrug saved;
      if (base == null) {
        saved = await pharmacy.createDrugNow(drug);
      } else {
        await pharmacy.updateDrug(drug);
        saved = drug;
      }
      final code = _barcode.text.trim();
      if (code.isNotEmpty && code != base?.barcode) {
        try {
          await pharmacy.addBarcode(saved.id, code);
        } catch (_) {
          // Offline or already linked: the drug's own barcode field still finds it locally.
        }
      }
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    String? req(String? v) => (v == null || v.trim().isEmpty) ? ph(context, 'required') : null;
    String? number(String? v) => (v != null && v.trim().isNotEmpty && double.tryParse(v.trim()) == null) ? '0.00' : null;
    final cats = {...pharmacy.drugCategories, if (_category != null) _category!}.toList();
    final forms = {...pharmacy.formCategories, if (_form_ != null) _form_!}.toList();
    final boxes = {...pharmacy.boxes, if (_box != null && _box!.isNotEmpty) _box!}.toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.drug == null ? ph(context, 'create_new_drug') : ph(context, 'edit_drug')),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(ph(context, 'save')),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(controller: _name, decoration: InputDecoration(labelText: ph(context, 'name')), validator: req, textInputAction: TextInputAction.next),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _generic, decoration: InputDecoration(labelText: ph(context, 'generic_name')))),
              const SizedBox(width: 12),
              SizedBox(width: 120, child: TextFormField(controller: _strength, decoration: InputDecoration(labelText: ph(context, 'strength')))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: forms.contains(_form_) ? _form_ : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: ph(context, 'form')),
                  items: forms.map((f) => DropdownMenuItem(value: f, child: Text(f, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => _form_ = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: cats.contains(_category) ? _category : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: ph(context, 'category')),
                  items: cats.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => _category = v),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _barcode,
              decoration: InputDecoration(
                labelText: ph(context, 'barcode'),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () async {
                    final scan = await scanOnce(context);
                    if (scan != null) setState(() => _barcode.text = scan.code);
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _manufacturer, decoration: InputDecoration(labelText: ph(context, 'manufacturer'))),
            const Divider(height: 32),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _unitsPerPack,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: ph(context, 'units_per_pack')),
                  validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? '≥ 1' : null,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(controller: _unitName, decoration: InputDecoration(labelText: ph(context, 'unit_name')))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _sellPack,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: ph(context, 'selling_price_pack')),
                  validator: number,
                ),
              ),
              if ((int.tryParse(_unitsPerPack.text) ?? 1) > 1) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sellUnit,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: ph(context, 'unit_price'),
                      hintText: () {
                        final p = double.tryParse(_sellPack.text) ?? 0;
                        final u = int.tryParse(_unitsPerPack.text) ?? 1;
                        return u > 0 && p > 0 ? (p / u).toStringAsFixed(2) : null;
                      }(),
                    ),
                    validator: number,
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _reorder,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: ph(context, 'reorder_level')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: boxes.contains(_box) ? _box : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: ph(context, 'box_location')),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('-')),
                    ...boxes.map((b) => DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setState(() => _box = v),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(width: 80, child: TextFormField(controller: _boxPosition, decoration: const InputDecoration(labelText: '#'))),
            ]),
          ],
        ),
      ),
    );
  }
}
