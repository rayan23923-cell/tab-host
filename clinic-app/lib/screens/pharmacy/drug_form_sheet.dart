import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import 'pharmacy_scanner.dart';
import '../../services/clinic_system_api_service.dart';
import 'ph_count_field.dart';
import 'ph_strings.dart';

/// Product details of a drug: names, form, pack size, prices, shelf and barcode. Stock itself is
/// never typed here; it changes only through receiving, sales, returns and recorded corrections.
/// Returns the saved drug, or null if cancelled.
Future<PharmacyDrug?> showDrugForm(BuildContext context, {PharmacyDrug? drug, String? barcode, String? name, double? price}) {
  return Navigator.of(context).push<PharmacyDrug>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => DrugFormPage(drug: drug, barcode: barcode, initialName: name, initialPrice: price)),
  );
}

class DrugFormPage extends StatefulWidget {
  final PharmacyDrug? drug;
  final String? barcode;
  final String? initialName;
  final double? initialPrice;
  const DrugFormPage({super.key, this.drug, this.barcode, this.initialName, this.initialPrice});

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
  String? _supplierId;
  bool _saving = false;
  /// The drug this form already created, when a step after creating it failed: a second press
  /// of save updates it instead of creating it again, and the duplicate checks skip it.
  PharmacyDrug? _created;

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
    _sellPack = TextEditingController(text: d == null ? (widget.initialPrice == null ? '' : _num(widget.initialPrice!)) : (d.sellingPrice == 0 ? '' : _num(d.sellingPrice)));
    _sellUnit = TextEditingController(text: d?.unitPrice == null ? '' : _num(d!.unitPrice!));
    _reorder = TextEditingController(text: '${d?.lowStockThreshold ?? 5}');
    _boxPosition = TextEditingController(text: d?.boxPosition ?? '');
    _category = d?.category;
    _form_ = d?.formCategory;
    _box = d?.box;
    _supplierId = d?.supplierId;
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
    final upp = phParseInt(_unitsPerPack.text) ?? 1;
    final base = widget.drug ?? _created;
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
      sellingPrice: phParseNum(_sellPack.text) ?? 0,
      unitPrice: phParseNum(_sellUnit.text),
      clearUnitPrice: _sellUnit.text.trim().isEmpty,
      lowStockThreshold: phParseInt(_reorder.text) ?? 5,
      boxPosition: _boxPosition.text.trim(),
      category: _category ?? 'Other',
      formCategory: _form_ ?? 'Other',
      box: _box,
      supplierId: _supplierId,
      clearSupplier: _supplierId == null,
    );
    setState(() => _saving = true);
    try {
      PharmacyDrug saved;
      if (base == null) {
        saved = await pharmacy.createDrugNow(drug);
        _created = saved;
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text(phError(context, e)),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    String? req(String? v) => (v == null || v.trim().isEmpty) ? ph(context, 'required') : null;
    String? number(String? v) => (v != null && v.trim().isNotEmpty && phParseNum(v) == null) ? ph(context, 'invalid_number') : null;
    String? sellPrice(String? v) {
      if (v == null || v.trim().isEmpty) return ph(context, 'price_required');
      final p = phParseNum(v);
      if (p == null) return ph(context, 'invalid_number');
      return p <= 0 ? ph(context, 'price_required') : null;
    }
    String? barcodeCheck(String? v) {
      final code = v?.trim() ?? '';
      if (code.isEmpty) return null;
      final other = pharmacy.drugs.where((d) => d.id != widget.drug?.id && d.id != _created?.id && d.barcode == code).firstOrNull;
      return other == null ? null : ph(context, 'barcode_taken', args: {'name': other.name});
    }
    final sameName = _name.text.trim().isEmpty
        ? null
        : pharmacy.drugs.where((d) => d.id != widget.drug?.id && d.id != _created?.id && d.name.trim().toLowerCase() == _name.text.trim().toLowerCase()).firstOrNull;
    final purchase = widget.drug?.purchasePrice ?? 0;
    final sell = phParseNum(_sellPack.text) ?? 0;
    final cats = {...pharmacy.drugCategories, if (_category != null) _category!}.toList();
    final forms = {...pharmacy.formCategories, if (_form_ != null) _form_!}.toList();
    final boxes = {...pharmacy.boxes, if (_box != null && _box!.isNotEmpty) _box!}.toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.drug == null ? ph(context, 'create_new_drug') : ph(context, 'edit_drug')),
        actions: [
          // White like the AppBar's title: the default primary colour vanished on the blue bar.
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save),
            label: Text(ph(context, 'save')),
          ),
        ],
      ),
      // A full-width save button under the form too, always in reach.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save),
            label: Text(ph(context, 'save')),
          ),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: InputDecoration(
                labelText: ph(context, 'name'),
                helperText: sameName == null ? null : ph(context, 'name_exists_warn', args: {'name': sameName.name}),
                helperStyle: TextStyle(color: Colors.orange.shade800),
              ),
              validator: req,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
            ),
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
                  items: forms.map((f) => DropdownMenuItem(value: f, child: Text(phCat(context, f), overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => _form_ = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: cats.contains(_category) ? _category : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: ph(context, 'category')),
                  items: cats.map((c) => DropdownMenuItem(value: c, child: Text(phCat(context, c), overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() => _category = v),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _barcode,
              validator: barcodeCheck,
              autovalidateMode: AutovalidateMode.onUserInteraction,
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
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: pharmacy.suppliers.any((s) => s.id == _supplierId) ? _supplierId : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: ph(context, 'inv_supplier')),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(ph(context, 'no_supplier'))),
                ...pharmacy.suppliers.map((s) => DropdownMenuItem<String?>(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))),
              ],
              onChanged: (v) => setState(() => _supplierId = v),
            ),
            const Divider(height: 32),
            // Full width: the − / + buttons need room, and the label must stay readable.
            PhCountField(
              controller: _unitsPerPack,
              label: ph(context, 'units_per_pack'),
              min: 1,
              validator: (v) => (phParseInt(v) ?? 0) < 1 ? '≥ 1' : null,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _unitName, decoration: InputDecoration(labelText: ph(context, 'unit_name'))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _sellPack,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [PhNumberFormatter()],
                  decoration: InputDecoration(
                    labelText: ph(context, 'selling_price_pack'),
                    helperText: purchase > 0 && sell > 0
                        ? ph(context, 'margin_now', args: {'pct': ((sell - purchase) / purchase * 100).toStringAsFixed(0), 'amount': phMoney(context, sell - purchase)})
                        : null,
                  ),
                  validator: sellPrice,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if ((phParseInt(_unitsPerPack.text) ?? 1) > 1) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sellUnit,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: const [PhNumberFormatter()],
                    decoration: InputDecoration(
                      labelText: ph(context, 'unit_price'),
                      hintText: () {
                        final p = phParseNum(_sellPack.text) ?? 0;
                        final u = phParseInt(_unitsPerPack.text) ?? 1;
                        return u > 0 && p > 0 ? (p / u).toStringAsFixed(2) : null;
                      }(),
                    ),
                    validator: number,
                  ),
                ),
              ],
            ]),
            if (purchase > 0) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${ph(context, 'purchase_price_hint', args: {'amount': phMoney(context, purchase)})} · ${ph(context, 'markup')}:', style: const TextStyle(fontSize: 12)),
                for (final pct in [10, 15, 20, 25, 30])
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('+$pct%'),
                    onPressed: () => setState(() => _sellPack.text = _num((purchase * (100 + pct) / 100).roundToDouble())),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            PhCountField(
              controller: _reorder,
              label: ph(context, 'reorder_level'),
            ),
            const SizedBox(height: 12),
            Row(children: [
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
