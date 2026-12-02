import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/sheet_reader.dart';
import 'ph_strings.dart';

/// Which column holds what, found from the header row. Arabic and English names both work.
const Map<String, List<String>> importColumns = {
  'name': ['name', 'drug', 'item', 'product', 'الاسم', 'اسم الدواء', 'الصنف', 'اسم الصنف', 'المادة'],
  'barcode': ['barcode', 'code', 'ean', 'الباركود', 'باركود', 'الرمز'],
  'quantity': ['quantity', 'qty', 'stock', 'الكمية', 'العدد', 'الرصيد'],
  'cost': ['cost', 'purchase', 'purchase price', 'buy', 'سعر الشراء', 'الكلفة', 'التكلفة', 'شراء'],
  'price': ['price', 'selling', 'selling price', 'sale', 'سعر البيع', 'البيع', 'السعر'],
  'expiry': ['expiry', 'expiration', 'exp', 'expiry date', 'الصلاحية', 'تاريخ الانتهاء', 'انتهاء'],
  'category': ['category', 'class', 'الفئة', 'التصنيف', 'المجموعة'],
  'form': ['form', 'dosage form', 'الشكل', 'الشكل الصيدلاني', 'النوع'],
  'generic': ['generic', 'active', 'ingredient', 'scientific', 'المادة الفعالة', 'الاسم العلمي'],
  'manufacturer': ['manufacturer', 'company', 'brand', 'الشركة', 'المصنع', 'الشركة المصنعة'],
  'batch': ['batch', 'lot', 'الدفعة', 'رقم الدفعة', 'الوجبة'],
  'units': ['units per pack', 'pack size', 'strips', 'عدد الأشرطة', 'الأشرطة', 'وحدات'],
  'strength': ['strength', 'dose', 'التركيز', 'الجرعة'],
};

/// Maps each field to its column in [header], or leaves it out.
Map<String, int> mapImportColumns(List<String> header) {
  final norm = header.map((h) => h.trim().toLowerCase()).toList();
  final out = <String, int>{};
  for (final entry in importColumns.entries) {
    // Exact name first, then a header that contains one of the words.
    var i = norm.indexWhere((h) => entry.value.contains(h));
    if (i == -1) i = norm.indexWhere((h) => h.isNotEmpty && entry.value.any((w) => w.length > 3 && h.contains(w)));
    if (i != -1 && !out.values.contains(i)) out[entry.key] = i;
  }
  return out;
}

/// One row of the sheet, read.
class ImportRow {
  final String name;
  final String? barcode;
  final int quantity;
  final double cost;
  final double price;
  final DateTime? expiry;
  final String? category;
  final String? form;
  final String? generic;
  final String? manufacturer;
  final String? batch;
  final int unitsPerPack;
  final String? strength;
  const ImportRow({
    required this.name,
    this.barcode,
    this.quantity = 0,
    this.cost = 0,
    this.price = 0,
    this.expiry,
    this.category,
    this.form,
    this.generic,
    this.manufacturer,
    this.batch,
    this.unitsPerPack = 1,
    this.strength,
  });
}

List<ImportRow> parseImportRows(List<List<String>> rows) {
  if (rows.isEmpty) return const [];
  final cols = mapImportColumns(rows.first);
  if (!cols.containsKey('name')) return const [];
  String? cell(List<String> r, String key) {
    final i = cols[key];
    if (i == null || i >= r.length) return null;
    final v = r[i].trim();
    return v.isEmpty ? null : v;
  }

  double num0(String? v) => phParseNum(v?.replaceAll(RegExp(r'[^0-9.,٠-٩٫٬\-]'), '')) ?? 0;
  final out = <ImportRow>[];
  for (final r in rows.skip(1)) {
    final name = cell(r, 'name');
    if (name == null) continue;
    final upp = num0(cell(r, 'units')).round();
    final packs = num0(cell(r, 'quantity')).round();
    out.add(ImportRow(
      name: name,
      barcode: cell(r, 'barcode')?.replaceAll(RegExp(r'\.0$'), ''),
      // The sheet counts packs; stock is kept in units.
      quantity: packs * (upp > 1 ? upp : 1),
      cost: num0(cell(r, 'cost')),
      price: num0(cell(r, 'price')),
      expiry: sheetDate(cell(r, 'expiry') ?? ''),
      category: cell(r, 'category'),
      form: cell(r, 'form'),
      generic: cell(r, 'generic'),
      manufacturer: cell(r, 'manufacturer'),
      batch: cell(r, 'batch'),
      unitsPerPack: upp > 1 ? upp : 1,
      strength: cell(r, 'strength'),
    ));
  }
  return out;
}

/// Imports a drug list from Excel (.xlsx) or CSV. Drugs already in the pharmacy (same barcode,
/// or same name) get their prices updated; new ones are added with their opening stock.
class ImportDrugsScreen extends StatefulWidget {
  const ImportDrugsScreen({super.key});

  @override
  State<ImportDrugsScreen> createState() => _ImportDrugsScreenState();
}

class _ImportDrugsScreenState extends State<ImportDrugsScreen> {
  String? _fileName;
  List<ImportRow> _rows = const [];
  Map<String, int> _cols = const {};
  bool _updatePrices = true;
  int _done = 0;
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'csv'], withData: true);
    final f = res?.files.firstOrNull;
    if (f == null) return;
    try {
      final Uint8List bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final rows = readSheet(bytes, f.name);
      setState(() {
        _fileName = f.name;
        _cols = rows.isEmpty ? const {} : mapImportColumns(rows.first);
        _rows = parseImportRows(rows);
        _error = _rows.isEmpty ? ph(context, 'import_no_rows') : null;
        _done = 0;
      });
    } catch (e) {
      setState(() => _error = '${ph(context, 'import_bad_file')}: $e');
    }
  }

  PharmacyDrug? _match(PharmacyProvider p, ImportRow r) {
    if (r.barcode != null) {
      final byCode = p.drugs.where((d) => d.barcode == r.barcode).firstOrNull;
      if (byCode != null) return byCode;
    }
    final n = r.name.trim().toLowerCase();
    return p.drugs.where((d) => d.name.trim().toLowerCase() == n).firstOrNull;
  }

  Future<void> _import(PharmacyProvider p) async {
    setState(() {
      _busy = true;
      _done = 0;
    });
    const uuid = Uuid();
    var added = 0, updated = 0;
    for (final r in _rows) {
      final existing = _match(p, r);
      try {
        if (existing == null) {
          await p.addDrug(PharmacyDrug(
            id: uuid.v4(),
            name: r.name,
            category: r.category ?? 'Other',
            formCategory: r.form ?? 'Other',
            barcode: r.barcode,
            quantity: r.quantity,
            purchasePrice: r.cost,
            sellingPrice: r.price,
            expirationDate: r.expiry,
            batchNumber: r.batch,
            genericName: r.generic,
            manufacturer: r.manufacturer,
            unitsPerPack: r.unitsPerPack,
            strength: r.strength,
            lowStockThreshold: 2,
          ));
          added++;
        } else if (_updatePrices && (r.price > 0 || r.cost > 0)) {
          await p.updateDrug(existing.copyWith(
            sellingPrice: r.price > 0 ? r.price : existing.sellingPrice,
            purchasePrice: r.cost > 0 ? r.cost : existing.purchasePrice,
            genericName: existing.genericName ?? r.generic,
          ));
          updated++;
        }
      } catch (_) {}
      if (mounted) setState(() => _done++);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: Colors.green.shade700,
      content: Text(ph(context, 'import_done', args: {'added': added, 'updated': updated})),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PharmacyProvider>();
    final newCount = _rows.where((r) => _match(p, r) == null).length;
    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'import_drugs'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          color: Colors.teal.shade50,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(ph(context, 'import_help')),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: const Icon(Icons.upload_file),
          label: Text(_fileName ?? ph(context, 'import_pick')),
          onPressed: _busy ? null : _pick,
        ),
        if (_error != null) Card(color: Colors.red.shade50, child: ListTile(leading: const Icon(Icons.error_outline, color: Colors.red), title: Text(_error!))),
        if (_rows.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final k in importColumns.keys)
              Chip(
                avatar: Icon(_cols.containsKey(k) ? Icons.check_circle : Icons.remove_circle_outline, size: 18, color: _cols.containsKey(k) ? Colors.green : Colors.grey),
                label: Text(ph(context, 'imp_$k')),
              ),
          ]),
          ListTile(
            title: Text(ph(context, 'import_summary', args: {'n': _rows.length, 'new': newCount, 'old': _rows.length - newCount})),
          ),
          SwitchListTile(title: Text(ph(context, 'import_update_prices')), value: _updatePrices, onChanged: (v) => setState(() => _updatePrices = v)),
          for (final r in _rows.take(10))
            ListTile(
              dense: true,
              leading: Icon(_match(p, r) == null ? Icons.fiber_new : Icons.sync, color: _match(p, r) == null ? Colors.teal : Colors.orange),
              title: Text(r.name),
              subtitle: Text([
                if (r.barcode != null) r.barcode!,
                if (r.quantity > 0) '${ph(context, 'quantity')}: ${r.quantity ~/ r.unitsPerPack}',
                if (r.expiry != null) phDate(r.expiry),
              ].join(' · ')),
              trailing: Text(phMoney(context, r.price)),
            ),
          const SizedBox(height: 8),
          if (_busy) LinearProgressIndicator(value: _rows.isEmpty ? null : _done / _rows.length),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            icon: const Icon(Icons.download_done),
            label: Text(_busy ? '$_done / ${_rows.length}' : ph(context, 'import_run')),
            onPressed: _busy ? null : () => _import(p),
          ),
        ],
      ]),
    );
  }
}
