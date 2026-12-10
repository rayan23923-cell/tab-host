import 'package:barcode_widget/barcode_widget.dart' as bw;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/l10n_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../utils/pdf_utils.dart';
import 'drug_picker.dart';
import 'ph_strings.dart';
import '../../utils/app_printing.dart';

/// Label sizes: common thermal label rolls, plus a sheet of A4 sticker labels.
enum LabelSize {
  s40x25(40, 25),
  s50x30(50, 30),
  s38x25(38, 25),
  s58x40(58, 40),
  a4sheet(70, 37); // 3 x 8 grid on A4 sticker paper

  final double widthMm;
  final double heightMm;
  const LabelSize(this.widthMm, this.heightMm);
}

/// Store barcodes for drugs whose boxes have none: EAN-13 in the "in-store" 2xx range, so they
/// can never clash with a manufacturer's barcode, and every scanner reads them.
String generateStoreBarcode(int sequence) {
  final body = '200${sequence.toString().padLeft(9, '0')}';
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = int.parse(body[i]);
    sum += i.isEven ? d : d * 3;
  }
  final check = (10 - sum % 10) % 10;
  return '$body$check';
}

bool isStoreBarcode(String? code) => code != null && code.length == 13 && code.startsWith('200');

/// Label printing: generates barcodes for drugs that have none, then prints labels for the
/// chosen drugs, either one each or one per pack in stock.
class LabelStudioScreen extends StatefulWidget {
  /// Drugs to start with (e.g. from a delivery just received).
  final List<PharmacyDrug>? initial;
  const LabelStudioScreen({super.key, this.initial});

  @override
  State<LabelStudioScreen> createState() => _LabelStudioScreenState();
}

enum _Filter { inStock, noBarcode, all }

class _LabelStudioScreenState extends State<LabelStudioScreen> {
  _Filter _filter = _Filter.inStock;
  final Set<String> _selected = {};
  String _q = '';
  LabelSize _size = LabelSize.s40x25;
  bool _perPack = false;
  bool _showPrice = true;
  bool _showExpiry = true;
  bool _showStrength = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      _filter = _Filter.all;
      _selected.addAll(widget.initial!.map((d) => d.id));
      _perPack = true;
    }
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _size = LabelSize.values.firstWhere((s) => s.name == p.getString('ph_label_size'), orElse: () => LabelSize.s40x25);
      _showPrice = p.getBool('ph_label_price') ?? true;
      _showExpiry = p.getBool('ph_label_expiry') ?? true;
      _showStrength = p.getBool('ph_label_strength') ?? true;
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('ph_label_size', _size.name);
    await p.setBool('ph_label_price', _showPrice);
    await p.setBool('ph_label_expiry', _showExpiry);
    await p.setBool('ph_label_strength', _showStrength);
  }

  List<PharmacyDrug> _visible(PharmacyProvider pharmacy) {
    return pharmacy.drugs.where((d) {
      final f = switch (_filter) {
        _Filter.inStock => d.quantity > 0,
        _Filter.noBarcode => (d.barcode == null || d.barcode!.isEmpty) && d.quantity > 0,
        _Filter.all => d.quantity > 0 || _selected.contains(d.id),
      };
      return f && drugMatches(d, _q);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  int _copies(PharmacyDrug d) => _perPack ? (d.packs <= 0 ? 1 : d.packs) : 1;

  /// Gives every selected drug without a barcode a store barcode and saves it.
  Future<int> _generateMissing(PharmacyProvider pharmacy, Iterable<PharmacyDrug> drugs) async {
    final missing = drugs.where((d) => d.barcode == null || d.barcode!.trim().isEmpty).toList();
    if (missing.isEmpty) return 0;
    // Continue after the highest store barcode already in use.
    var seq = pharmacy.drugs
        .map((d) => d.barcode)
        .where(isStoreBarcode)
        .map((c) => int.tryParse(c!.substring(3, 12)) ?? 0)
        .fold<int>(0, (a, b) => a > b ? a : b);
    for (final d in missing) {
      seq++;
      await pharmacy.updateDrug(d.copyWith(barcode: generateStoreBarcode(seq)));
    }
    return missing.length;
  }

  Future<void> _print(PharmacyProvider pharmacy) async {
    final chosen = pharmacy.drugs.where((d) => _selected.contains(d.id)).toList();
    if (chosen.isEmpty) return;
    setState(() => _busy = true);
    try {
      final generated = await _generateMissing(pharmacy, chosen);
      if (generated > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'barcodes_generated', args: {'n': generated}))));
      }
      // Re-read: the drugs now carry their new barcodes.
      final fresh = pharmacy.drugs.where((d) => _selected.contains(d.id)).toList();
      await _savePrefs();
      if (!mounted) return;
      final pdf = await buildLabelsPdf(
        context,
        fresh,
        size: _size,
        copies: _copies,
        showPrice: _showPrice,
        showExpiry: _showExpiry,
        showStrength: _showStrength,
      );
      await AppPrinting.layoutPdf(name: 'labels', onLayout: (_) async => pdf.save());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final list = _visible(pharmacy);
    final missingCount = pharmacy.drugs.where((d) => d.quantity > 0 && (d.barcode == null || d.barcode!.isEmpty)).length;
    final selectedDrugs = pharmacy.drugs.where((d) => _selected.contains(d.id)).toList();
    final totalLabels = selectedDrugs.fold<int>(0, (s, d) => s + _copies(d));
    final preview = selectedDrugs.isNotEmpty ? selectedDrugs.first : (list.isNotEmpty ? list.first : null);

    return Scaffold(
      appBar: AppBar(
        title: Text(ph(context, 'set_labels')),
        actions: [
          IconButton(
            tooltip: ph(context, 'label_settings'),
            icon: const Icon(Icons.tune),
            onPressed: () => _settingsSheet(context),
          ),
        ],
      ),
      body: Column(children: [
        if (missingCount > 0)
          MaterialBanner(
            backgroundColor: Colors.amber.shade50,
            leading: const Icon(Icons.qr_code_2, color: Colors.orange),
            content: Text(ph(context, 'missing_barcodes', args: {'n': missingCount})),
            actions: [
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        final messenger = ScaffoldMessenger.of(context);
                        final n = await _generateMissing(pharmacy, pharmacy.drugs.where((d) => d.quantity > 0).toList());
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _filter = _Filter.all;
                        });
                        messenger.showSnackBar(SnackBar(content: Text(ph(this.context, 'barcodes_generated', args: {'n': n}))));
                      },
                child: Text(ph(context, 'generate_all')),
              ),
            ],
          ),
        if (preview != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Center(child: _LabelPreview(drug: preview, size: _size, showPrice: _showPrice, showExpiry: _showExpiry, showStrength: _showStrength)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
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
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            for (final f in _Filter.values)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  label: Text(ph(context, 'lf_${f.name}')),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: () => setState(() {
                final ids = list.map((d) => d.id);
                if (list.every((d) => _selected.contains(d.id))) {
                  _selected.removeAll(ids);
                } else {
                  _selected.addAll(ids);
                }
              }),
              child: Text(ph(context, 'select_all')),
            ),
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
                    final hasCode = d.barcode != null && d.barcode!.isNotEmpty;
                    return CheckboxListTile(
                      value: _selected.contains(d.id),
                      onChanged: (v) => setState(() => v == true ? _selected.add(d.id) : _selected.remove(d.id)),
                      title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Row(children: [
                        Icon(hasCode ? Icons.qr_code : Icons.qr_code_2, size: 14, color: hasCode ? Colors.grey : Colors.orange),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            hasCode ? '${d.barcode}${isStoreBarcode(d.barcode) ? ' (${ph(context, 'store_code')})' : ''}' : ph(context, 'no_barcode_yet'),
                            style: TextStyle(fontSize: 12, color: hasCode ? null : Colors.orange.shade800),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ]),
                      secondary: Text(phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName), style: const TextStyle(fontSize: 12)),
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                    );
                  },
                ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(ph(context, 'per_pack_labels'), style: const TextStyle(fontSize: 13)),
                value: _perPack,
                onChanged: (v) => setState(() => _perPack = v),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(140, 48)),
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.print),
              label: Text(ph(context, 'print_n', args: {'n': totalLabels})),
              onPressed: _busy || _selected.isEmpty ? null : () => _print(pharmacy),
            ),
          ]),
        ),
      ),
    );
  }

  void _settingsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void both(VoidCallback f) {
            setLocal(f);
            setState(() {});
          }

          return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
            Text(ph(ctx, 'label_size'), style: const TextStyle(fontWeight: FontWeight.bold)),
            Wrap(spacing: 6, children: [
              for (final s in LabelSize.values)
                ChoiceChip(
                  label: Text(s == LabelSize.a4sheet ? ph(ctx, 'a4_sheet') : '${s.widthMm.toInt()}×${s.heightMm.toInt()} mm'),
                  selected: _size == s,
                  onSelected: (_) => both(() => _size = s),
                ),
            ]),
            SwitchListTile(title: Text(ph(ctx, 'show_price')), value: _showPrice, onChanged: (v) => both(() => _showPrice = v)),
            SwitchListTile(title: Text(ph(ctx, 'show_expiry')), value: _showExpiry, onChanged: (v) => both(() => _showExpiry = v)),
            SwitchListTile(title: Text(ph(ctx, 'show_strength')), value: _showStrength, onChanged: (v) => both(() => _showStrength = v)),
          ]);
        },
      ),
    ).whenComplete(_savePrefs);
  }
}

class _LabelPreview extends StatelessWidget {
  final PharmacyDrug drug;
  final LabelSize size;
  final bool showPrice, showExpiry, showStrength;
  const _LabelPreview({required this.drug, required this.size, required this.showPrice, required this.showExpiry, required this.showStrength});

  @override
  Widget build(BuildContext context) {
    const scale = 4.0; // px per mm on screen
    final code = drug.barcode?.isNotEmpty == true ? drug.barcode! : generateStoreBarcode(0);
    return Container(
      width: size.widthMm * scale,
      height: size.heightMm * scale,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.grey.shade400), borderRadius: BorderRadius.circular(6)),
      child: Column(children: [
        Text(
          [drug.name, if (showStrength && drug.strength?.isNotEmpty == true) drug.strength].join(' '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black),
        ),
        Expanded(child: bw.BarcodeWidget(barcode: _barcodeFor(code), data: code, drawText: true, style: const TextStyle(fontSize: 8, color: Colors.black))),
        Row(children: [
          if (showPrice) Text(phMoney(context, drug.sellingPrice), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10, color: Colors.black)),
          const Spacer(),
          if (showExpiry && drug.expirationDate != null) Text('EXP ${DateFormat('MM/yy').format(drug.expirationDate!)}', style: const TextStyle(fontSize: 9, color: Colors.black)),
        ]),
      ]),
    );
  }
}

bw.Barcode _barcodeFor(String code) =>
    RegExp(r'^\d{13}$').hasMatch(code) && bw.Barcode.ean13().isValid(code) ? bw.Barcode.ean13() : bw.Barcode.code128();

/// Builds the label PDF: one label per page on a thermal roll, or a 3 x 8 grid on A4.
Future<pw.Document> buildLabelsPdf(
  BuildContext context,
  List<PharmacyDrug> drugs, {
  required LabelSize size,
  required int Function(PharmacyDrug) copies,
  bool showPrice = true,
  bool showExpiry = true,
  bool showStrength = true,
}) async {
  final theme = await PdfUtils.getPdfTheme();
  if (!context.mounted) return pw.Document();
  final symbol = context.read<L10nProvider>().currencySymbol;
  final money = NumberFormat('#,##0.##');
  final doc = pw.Document(theme: theme);

  pw.Widget label(PharmacyDrug d) {
    final code = d.barcode?.isNotEmpty == true ? d.barcode! : d.id.substring(0, d.id.length.clamp(0, 12));
    final isEan = RegExp(r'^\d{13}$').hasMatch(code) && bw.Barcode.ean13().isValid(code);
    final title = [d.name, if (showStrength && d.strength?.isNotEmpty == true) d.strength].join(' ');
    return pw.Container(
      width: size.widthMm * PdfPageFormat.mm,
      height: size.heightMm * PdfPageFormat.mm,
      padding: const pw.EdgeInsets.all(2 * PdfPageFormat.mm),
      child: pw.Column(children: [
        pw.Text(title, maxLines: 1, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 7), textDirection: _dir(title)),
        pw.SizedBox(height: 1),
        pw.Expanded(
          child: pw.BarcodeWidget(
            barcode: isEan ? pw.Barcode.ean13() : pw.Barcode.code128(),
            data: code,
            drawText: true,
            textStyle: const pw.TextStyle(fontSize: 6),
          ),
        ),
        pw.SizedBox(height: 1),
        pw.Row(children: [
          if (showPrice) pw.Text('${money.format(d.sellingPrice)} $symbol', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 7), textDirection: pw.TextDirection.rtl),
          pw.Spacer(),
          if (showExpiry && d.expirationDate != null) pw.Text('EXP ${DateFormat('MM/yy').format(d.expirationDate!)}', style: const pw.TextStyle(fontSize: 6)),
        ]),
      ]),
    );
  }

  final labels = <pw.Widget>[for (final d in drugs) for (var i = 0; i < copies(d); i++) label(d)];

  if (size == LabelSize.a4sheet) {
    const perPage = 24;
    for (var start = 0; start < labels.length; start += perPage) {
      final page = labels.sublist(start, (start + perPage).clamp(0, labels.length));
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 0, marginRight: 0, marginTop: 0, marginBottom: 0),
        build: (_) => pw.Wrap(children: page),
      ));
    }
  } else {
    final format = PdfPageFormat(size.widthMm * PdfPageFormat.mm, size.heightMm * PdfPageFormat.mm, marginAll: 0);
    for (final l in labels) {
      doc.addPage(pw.Page(pageFormat: format, build: (_) => l));
    }
  }
  return doc;
}

pw.TextDirection _dir(String s) => RegExp(r'[؀-ۿ]').hasMatch(s) ? pw.TextDirection.rtl : pw.TextDirection.ltr;
