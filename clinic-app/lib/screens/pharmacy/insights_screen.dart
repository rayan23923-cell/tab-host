import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/pharmacy_accounts.dart';
import '../../models/pharmacy_drug.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/pharmacy_insights.dart';
import 'ph_strings.dart';
import 'whatsapp.dart';

/// Reorder list and item analytics, worked out on the device from its sales, so they work
/// without the server too.
class InsightsScreen extends StatefulWidget {
  /// 0 reorder, 1 best sellers, 2 most profitable, 3 not selling.
  final int initialTab;
  const InsightsScreen({super.key, this.initialTab = 0});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _days = 30;
  int _cover = 14;
  String? _supplierId;
  /// Packs the user changed by hand, by drug id.
  final Map<String, int> _edited = {};
  final Set<String> _removed = {};

  @override
  void initState() {
    super.initState();
    final p = context.read<PharmacyProvider>();
    p.refreshTransactions();
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    return DefaultTabController(
      length: 4,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(ph(context, 'insights')),
          bottom: TabBar(labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: Colors.white, dividerColor: Colors.transparent, isScrollable: true, tabs: [
            Tab(icon: const Icon(Icons.playlist_add_check), text: ph(context, 'reorder')),
            Tab(icon: const Icon(Icons.trending_up), text: ph(context, 'top_sellers')),
            Tab(icon: const Icon(Icons.savings_outlined), text: ph(context, 'top_profit')),
            Tab(icon: const Icon(Icons.hourglass_bottom), text: ph(context, 'dead_stock')),
          ]),
        ),
        body: TabBarView(children: [
          _reorder(context, pharmacy),
          _ranked(context, pharmacy, byProfit: false),
          _ranked(context, pharmacy, byProfit: true),
          _dead(context, pharmacy),
        ]),
      ),
    );
  }

  Widget _periodChips() => Wrap(spacing: 6, children: [
        for (final d in const [7, 30, 60, 90])
          ChoiceChip(label: Text(ph(context, 'period_days', args: {'n': d})), selected: _days == d, onSelected: (_) => setState(() => _days = d)),
      ]);

  // ------------------------------------------------------------------ reorder

  Widget _reorder(BuildContext context, PharmacyProvider pharmacy) {
    final all = suggestReorder(pharmacy.drugs, pharmacy.transactions, coverDays: _cover);
    final lines = all.where((l) => !_removed.contains(l.drug.id) && (_supplierId == null || l.drug.supplierId == _supplierId)).toList();
    int packs(ReorderLine l) => _edited[l.drug.id] ?? l.packs;
    final cost = lines.fold<double>(0, (s, l) => s + packs(l) * l.drug.purchasePrice);
    final supplier = pharmacy.suppliers.where((s) => s.id == _supplierId).firstOrNull;

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: _supplierId,
                isExpanded: true,
                decoration: InputDecoration(labelText: ph(context, 'supplier'), isDense: true, border: const OutlineInputBorder()),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(ph(context, 'all_suppliers'))),
                  ...pharmacy.suppliers.map((s) => DropdownMenuItem<String?>(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))),
                ],
                onChanged: (v) => setState(() => _supplierId = v),
              ),
            ),
            const SizedBox(width: 8),
            Text('${ph(context, 'cover_days')} '),
            DropdownButton<int>(
              value: _cover,
              items: [for (final d in const [7, 14, 30, 60]) DropdownMenuItem(value: d, child: Text('$d ${ph(context, 'days')}'))],
              onChanged: (v) => setState(() => _cover = v ?? 14),
            ),
          ]),
          const SizedBox(height: 4),
          Text(ph(context, 'reorder_hint', args: {'n': _cover}), style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        ]),
      ),
      Expanded(
        child: lines.isEmpty
            ? Center(child: Text(ph(context, 'reorder_empty')))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                itemCount: lines.length,
                itemBuilder: (context, i) {
                  final l = lines[i];
                  final d = l.drug;
                  final n = packs(l);
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: d.quantity <= 0 ? Colors.red.shade50 : Colors.orange.shade50,
                        child: Icon(d.quantity <= 0 ? Icons.remove_shopping_cart : Icons.trending_down, color: d.quantity <= 0 ? Colors.red : Colors.orange.shade800),
                      ),
                      title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text([
                        ph(context, 'in_stock', args: {'n': phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName)}),
                        if (l.dailyRate > 0) ph(context, 'sold_units', args: {'n': (l.dailyRate * 30).round()}),
                      ].join(' · ')),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => setState(() => n <= 1 ? _removed.add(d.id) : _edited[d.id] = n - 1)),
                        Text('$n', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => setState(() => _edited[d.id] = n + 1)),
                      ]),
                    ),
                  );
                },
              ),
      ),
      if (lines.isNotEmpty)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(children: [
              Expanded(child: Text('${ph(context, 'est_cost')}: ${phMoney(context, cost)}', style: const TextStyle(fontWeight: FontWeight.bold))),
              IconButton(
                tooltip: ph(context, 'share_order'),
                icon: const Icon(Icons.share),
                onPressed: () => SharePlus.instance.share(ShareParams(text: _orderText(context, lines, packs, supplier?.name))),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                icon: const Icon(Icons.chat),
                label: Text(ph(context, 'send_whatsapp')),
                onPressed: () => supplier?.contactNumber != null
                    ? openWhatsApp(context, _orderText(context, lines, packs, supplier!.name), phone: supplier.contactNumber)
                    : sendOnWhatsAppAsking(context, _orderText(context, lines, packs, supplier?.name)),
              ),
            ]),
          ),
        ),
    ]);
  }

  String _orderText(BuildContext context, List<ReorderLine> lines, int Function(ReorderLine) packs, String? supplierName) {
    final b = StringBuffer();
    b.writeln('*${ph(context, 'order_title', args: {'name': supplierName ?? ''}).trim()}*');
    var i = 1;
    for (final l in lines) {
      final strength = l.drug.strength?.isNotEmpty == true ? ' ${l.drug.strength}' : '';
      b.writeln('${i++}. ${l.drug.name}$strength × ${packs(l)} ${ph(context, 'packs')}');
    }
    return b.toString().trim();
  }

  // ------------------------------------------------------------------ rankings

  Widget _ranked(BuildContext context, PharmacyProvider pharmacy, {required bool byProfit}) {
    final stats = itemStats(pharmacy.transactions, pharmacy.drugs, from: DateTime.now().subtract(Duration(days: _days))).values.where((s) => s.units > 0).toList()
      ..sort((a, b) => byProfit ? b.profit.compareTo(a.profit) : b.units.compareTo(a.units));
    final drugs = {for (final d in pharmacy.drugs) d.id: d};
    final totalRevenue = stats.fold<double>(0, (s, x) => s + x.revenue);
    final totalProfit = stats.fold<double>(0, (s, x) => s + x.profit);
    return ListView(padding: const EdgeInsets.all(12), children: [
      _periodChips(),
      Card(
        color: Colors.teal.shade50,
        child: ListTile(
          title: Text('${ph(context, 'revenue')}: ${phMoney(context, totalRevenue)}'),
          subtitle: Text('${ph(context, 'profit')}: ${phMoney(context, totalProfit)}'),
        ),
      ),
      if (stats.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(ph(context, 'nothing_here')))),
      for (final (i, s) in stats.take(100).indexed) _statTile(context, i + 1, s, drugs[s.drugId], byProfit),
    ]);
  }

  Widget _statTile(BuildContext context, int rank, ItemStats s, PharmacyDrug? d, bool byProfit) {
    final margin = s.revenue > 0 ? (s.profit / s.revenue * 100).round() : 0;
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text('$rank')),
        title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text([
          ph(context, 'sold_units', args: {'n': d == null ? '${s.units}' : phStockText(context, s.units, d.unitsPerPack, unitName: d.unitName)}),
          '${ph(context, 'revenue')}: ${phMoney(context, s.revenue)}',
        ].join(' · ')),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(phMoney(context, s.profit), style: TextStyle(fontWeight: FontWeight.bold, color: s.profit >= 0 ? Colors.green.shade800 : Colors.red)),
          Text('$margin%', style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------------ dead stock

  Widget _dead(BuildContext context, PharmacyProvider pharmacy) {
    final cutoff = DateTime.now().subtract(Duration(days: _days));
    final last = lastSaleDates(pharmacy.transactions);
    final dead = pharmacy.drugs.where((d) => d.quantity > 0 && (last[d.id] == null || last[d.id]!.isBefore(cutoff))).toList();
    double value(PharmacyDrug d) => d.purchasePrice * d.quantity / (d.unitsPerPack <= 0 ? 1 : d.unitsPerPack);
    dead.sort((a, b) => value(b).compareTo(value(a)));
    final total = dead.fold<double>(0, (s, d) => s + value(d));
    return ListView(padding: const EdgeInsets.all(12), children: [
      _periodChips(),
      Card(
        color: Colors.brown.shade50,
        child: ListTile(
          leading: Icon(Icons.hourglass_bottom, color: Colors.brown.shade700),
          title: Text('${ph(context, 'dead_value')}: ${phMoney(context, total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(ph(context, 'dead_hint', args: {'n': _days})),
        ),
      ),
      if (dead.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(ph(context, 'all_good')))),
      for (final d in dead.take(200))
        Card(
          child: ListTile(
            title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text([
              phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName),
              last[d.id] == null ? ph(context, 'never_sold') : ph(context, 'last_sold', args: {'d': phDate(last[d.id])}),
              if (d.expirationDate != null) phDate(d.expirationDate),
            ].join(' · ')),
            trailing: Text(phMoney(context, value(d)), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.brown.shade800)),
          ),
        ),
    ]);
  }
}
