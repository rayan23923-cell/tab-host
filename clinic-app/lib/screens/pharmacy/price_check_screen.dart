import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_detail_screen.dart';
import 'drug_picker.dart';
import 'pharmacy_scanner.dart';
import 'ph_strings.dart';

/// "كشف السعر": scan a box or type a name to see its price, stock, expiry, shelf and
/// in-stock alternatives with the same active ingredient. Works offline from this device's list.
class PriceCheckScreen extends StatefulWidget {
  /// Adds the drug to the current sale; null hides the button.
  final void Function(PharmacyDrug drug)? onAddToSale;
  final bool scanOnOpen;
  const PriceCheckScreen({super.key, this.onAddToSale, this.scanOnOpen = false});

  @override
  State<PriceCheckScreen> createState() => _PriceCheckScreenState();
}

class _PriceCheckScreenState extends State<PriceCheckScreen> {
  final _search = TextEditingController();
  PharmacyDrug? _drug;
  String? _unknown;
  String _q = '';

  @override
  void initState() {
    super.initState();
    if (widget.scanOnOpen && phCameraAvailable) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && phAutoOpenCamera(context)) _scan();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final scan = await scanOnce(context);
    if (scan == null || !mounted) return;
    await _lookup(scan.lookupCodes, scan.code);
  }

  Future<void> _lookup(List<String> codes, String shown) async {
    final drug = await context.read<PharmacyProvider>().findDrugByCodes(codes);
    if (!mounted) return;
    setState(() {
      _drug = drug;
      _unknown = drug == null ? shown : null;
      _q = '';
      _search.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    // Keep showing the latest numbers for the chosen drug.
    final drug = _drug == null ? null : pharmacy.drugs.where((d) => d.id == _drug!.id).firstOrNull ?? _drug;
    final results = _q.trim().isEmpty
        ? const <PharmacyDrug>[]
        : (pharmacy.drugs.where((d) => drugMatches(d, _q)).toList()
          ..sort((a, b) => (b.quantity > 0 ? 1 : 0) - (a.quantity > 0 ? 1 : 0)));

    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'price_check'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: ph(context, 'pos_search_hint'),
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                ),
                onChanged: (v) => setState(() => _q = v),
                // A USB / Bluetooth barcode reader types the code and presses Enter.
                onSubmitted: (v) {
                  final t = v.trim();
                  if (t.isNotEmpty) _lookup([t, if (t.length == 13) '0$t', if (t.length == 14 && t.startsWith('0')) t.substring(1)], t);
                },
              ),
            ),
            if (phCameraAvailable) ...[
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.teal, minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.qr_code_scanner),
                tooltip: ph(context, 'scan'),
                onPressed: _scan,
              ),
            ],
          ]),
        ),
        Expanded(
          child: results.isNotEmpty
              ? ListView.builder(
                  itemCount: results.length.clamp(0, 100),
                  itemBuilder: (context, i) {
                    final d = results[i];
                    return ListTile(
                      title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName)),
                      trailing: Text(phMoney(context, d.sellingPrice), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal)),
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        setState(() {
                          _drug = d;
                          _unknown = null;
                          _q = '';
                          _search.clear();
                        });
                      },
                    );
                  },
                )
              : drug != null
                  ? _Result(drug: drug, onAddToSale: widget.onAddToSale, onScanNext: phCameraAvailable ? _scan : null)
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(_unknown != null ? Icons.help_outline : Icons.price_check, size: 72, color: _unknown != null ? Colors.orange : Colors.teal.shade200),
                          const SizedBox(height: 12),
                          Text(
                            _unknown != null ? ph(context, 'unknown_barcode', args: {'code': _unknown!}) : ph(context, 'price_check_hint'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey.shade700, fontSize: 16),
                          ),
                          if (phCameraAvailable) ...[
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(minimumSize: const Size(200, 52)),
                              icon: const Icon(Icons.qr_code_scanner),
                              label: Text(ph(context, 'scan')),
                              onPressed: _scan,
                            ),
                          ],
                        ]),
                      ),
                    ),
        ),
      ]),
    );
  }
}

class _Result extends StatelessWidget {
  final PharmacyDrug drug;
  final void Function(PharmacyDrug)? onAddToSale;
  final VoidCallback? onScanNext;
  const _Result({required this.drug, this.onAddToSale, this.onScanNext});

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final days = drug.expirationDate?.difference(DateTime.now()).inDays;
    final generic = drug.genericName?.trim().toLowerCase();
    final alternatives = generic == null || generic.isEmpty
        ? const <PharmacyDrug>[]
        : (pharmacy.drugs.where((d) => d.id != drug.id && d.quantity > 0 && d.genericName?.trim().toLowerCase() == generic).toList()
          ..sort((a, b) => a.sellingPrice.compareTo(b.sellingPrice)));
    final unit = drug.unitName?.isNotEmpty == true ? drug.unitName! : ph(context, 'unit');
    final location = [drug.box, drug.boxPosition].whereType<String>().where((s) => s.isNotEmpty).join(' / ');

    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: Colors.teal.shade700,
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(drug.name, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              if ([drug.genericName, drug.strength, phCat(context, drug.formCategory)].whereType<String>().where((s) => s.isNotEmpty).isNotEmpty)
                Text([drug.genericName, drug.strength, phCat(context, drug.formCategory)].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                    style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(phMoney(context, drug.sellingPrice), style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
                const SizedBox(width: 6),
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(ph(context, 'per_pack'), style: const TextStyle(color: Colors.white70))),
              ]),
              if (drug.soldByUnit)
                Text('${phMoney(context, drug.effectiveUnitPrice)} ${ph(context, 'per_unit', args: {'unit': unit})}',
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
            ]),
          ),
          _info(context, Icons.inventory_2, ph(context, 'stock'),
              drug.quantity > 0 ? phStockText(context, drug.quantity, drug.unitsPerPack, unitName: drug.unitName) : ph(context, 'out_of_stock'),
              color: drug.quantity <= 0 ? Colors.red : (drug.isLowStock ? Colors.deepOrange : Colors.green.shade700)),
          _info(context, Icons.event, ph(context, 'nearest_expiry'),
              drug.expirationDate == null ? '-' : '${phDate(drug.expirationDate)}${days == null ? '' : '  (${days < 0 ? ph(context, 'expired_ago', args: {'n': -days}) : ph(context, 'days_left', args: {'n': days})})'}',
              color: days == null ? null : expiryColor(days)),
          if (location.isNotEmpty) _info(context, Icons.place, ph(context, 'location'), location),
          if (drug.manufacturer?.isNotEmpty == true) _info(context, Icons.factory, ph(context, 'manufacturer'), drug.manufacturer!),
          if (drug.barcode?.isNotEmpty == true) _info(context, Icons.qr_code, ph(context, 'barcode'), drug.barcode!),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (onAddToSale != null && drug.quantity > 0)
                FilledButton.icon(
                  icon: const Icon(Icons.add_shopping_cart),
                  label: Text(ph(context, 'add_to_sale')),
                  onPressed: () {
                    onAddToSale!(drug);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 1), content: Text(ph(context, 'scanned_added', args: {'name': drug.name}))));
                  },
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.info_outline),
                label: Text(ph(context, 'details')),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drug.id))),
              ),
              if (onScanNext != null) OutlinedButton.icon(icon: const Icon(Icons.qr_code_scanner), label: Text(ph(context, 'scan_next')), onPressed: onScanNext),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Text(ph(context, 'alternatives'), style: const TextStyle(fontWeight: FontWeight.bold)),
      if (alternatives.isEmpty)
        Padding(padding: const EdgeInsets.all(12), child: Text(ph(context, 'no_alternatives'), style: TextStyle(color: Colors.grey.shade600)))
      else
        for (final a in alternatives)
          Card(
            child: ListTile(
              title: Text(a.name),
              subtitle: Text([a.manufacturer, phStockText(context, a.quantity, a.unitsPerPack, unitName: a.unitName)].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
              trailing: Text(phMoney(context, a.sellingPrice), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal)),
              onTap: onAddToSale == null ? null : () => onAddToSale!(a),
            ),
          ),
    ]);
  }

  Widget _info(BuildContext context, IconData icon, String label, String value, {Color? color}) => ListTile(
        dense: true,
        leading: Icon(icon, color: color ?? Colors.teal),
        title: Text(label, style: TextStyle(color: Colors.grey.shade700)),
        trailing: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.55),
          child: Text(value, textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 15)),
        ),
      );
}
