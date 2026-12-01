import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/pharmacy_batch.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_detail_screen.dart';
import 'ph_strings.dart';

/// Sales and profit for a period, the expiry report and the list of sales, deliveries and returns
/// (with returns started from here). Each list exports to CSV, which Excel opens.
class PharmacyReportsTab extends StatefulWidget {
  const PharmacyReportsTab({super.key});

  @override
  State<PharmacyReportsTab> createState() => _PharmacyReportsTabState();
}

class _PharmacyReportsTabState extends State<PharmacyReportsTab> with AutomaticKeepAliveClientMixin {
  String _period = 'today';
  PharmacySalesSummary? _summary;
  List<ExpiringBatch>? _expiring;
  int _expiryDays = 90;
  bool _offline = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  DateTime? get _from {
    final now = DateTime.now();
    switch (_period) {
      case 'today':
        return DateTime(now.year, now.month, now.day);
      case 'week':
        return DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6));
      case 'month':
        return DateTime(now.year, now.month, 1);
      default:
        return null;
    }
  }

  Future<void> _load() async {
    final pharmacy = context.read<PharmacyProvider>();
    try {
      final r = await Future.wait([
        pharmacy.fetchSummary(from: _from),
        pharmacy.fetchExpiring(days: _expiryDays),
        pharmacy.refreshTransactions(),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = r[0] as PharmacySalesSummary;
        _expiring = r[1] as List<ExpiringBatch>;
        _offline = false;
      });
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    }
  }

  Future<void> _exportCsv(String name, List<List<Object?>> rows) async {
    String cell(Object? v) {
      final s = v?.toString() ?? '';
      return s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
    }

    // BOM so Excel reads Arabic correctly.
    final csv = '﻿${rows.map((r) => r.map(cell).join(',')).join('\n')}';
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name-${DateFormat('yyyyMMdd-HHmm').format(DateTime.now())}.csv');
    await file.writeAsString(csv);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: name));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final pharmacy = context.watch<PharmacyProvider>();
    final from = _from;
    final txs = pharmacy.transactions.where((t) => from == null || !t.date.isBefore(from)).toList();

    return DefaultTabController(
      length: 3,
      child: Column(children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            labelColor: Colors.teal.shade800,
            tabs: [
              Tab(text: ph(context, 'net_sales')),
              Tab(text: ph(context, 'transactions')),
              Tab(text: ph(context, 'expiry_report')),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            for (final p in ['today', 'week', 'month', 'all'])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(ph(context, 'period_$p')),
                  selected: _period == p,
                  onSelected: (_) {
                    setState(() => _period = p);
                    _load();
                  },
                ),
              ),
          ]),
        ),
        if (_offline)
          ListTile(dense: true, leading: const Icon(Icons.cloud_off, color: Colors.orange), title: Text(ph(context, 'offline_note'))),
        Expanded(
          child: TabBarView(children: [
            _summaryView(context),
            _transactionsView(context, txs),
            _expiryView(context),
          ]),
        ),
      ]),
    );
  }

  Widget _summaryView(BuildContext context) {
    final s = _summary;
    if (s == null) return _offline ? Center(child: Text(ph(context, 'needs_server'))) : const Center(child: CircularProgressIndicator());
    Widget row(String label, double value, {Color? color, bool bold = false}) => ListTile(
          dense: true,
          title: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
          trailing: Text(phMoney(context, value), style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: bold ? 16 : 14)),
        );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(8), children: [
        Card(
          child: Column(children: [
            row('${ph(context, 'sales_total')} (${s.salesCount})', s.salesTotal),
            row(ph(context, 'discounts'), s.discountTotal, color: Colors.grey),
            row('${ph(context, 'returns_total')} (${s.returnsCount})', -s.returnsTotal, color: Colors.red),
            const Divider(),
            row(ph(context, 'net_sales'), s.netSales, bold: true),
            row(ph(context, 'cost_of_sales'), -s.costTotal, color: Colors.red),
            const Divider(),
            row(ph(context, 'gross_profit'), s.grossProfit, color: s.grossProfit >= 0 ? Colors.green.shade700 : Colors.red, bold: true),
          ]),
        ),
        Card(
          child: Column(children: [
            row(ph(context, 'purchases'), s.purchasesTotal),
            row(ph(context, 'written_off'), s.disposedCost, color: Colors.red),
          ]),
        ),
      ]),
    );
  }

  String _typeLabel(BuildContext context, TransactionType t) => switch (t) {
        TransactionType.sale => ph(context, 'tx_sale'),
        TransactionType.purchase => ph(context, 'tx_purchase'),
        TransactionType.refund => ph(context, 'tx_return'),
      };

  Widget _transactionsView(BuildContext context, List<PharmacyTransaction> txs) {
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    return Column(children: [
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton.icon(
          icon: const Icon(Icons.download),
          label: Text(ph(context, 'export_csv')),
          onPressed: txs.isEmpty
              ? null
              : () => _exportCsv('pharmacy-transactions', [
                    ['date', 'type', 'customer', 'items', 'discount', 'total', 'cost', 'payment', 'by'],
                    ...txs.map((t) => [
                          fmt.format(t.date.toLocal()),
                          t.type.wireName,
                          t.customerName,
                          t.items.map((i) => '${i.drugName} x${i.quantity}').join(' | '),
                          t.discount,
                          t.totalAmount,
                          t.costAmount,
                          t.paymentMethod,
                          t.handledBy,
                        ]),
                  ]),
        ),
      ),
      Expanded(
        child: txs.isEmpty
            ? Center(child: Text(ph(context, 'nothing_here')))
            : ListView.builder(
                itemCount: txs.length,
                itemBuilder: (context, i) {
                  final t = txs[i];
                  final color = switch (t.type) {
                    TransactionType.sale => Colors.green.shade700,
                    TransactionType.purchase => Colors.blue.shade700,
                    TransactionType.refund => Colors.red.shade700,
                  };
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: ExpansionTile(
                      leading: Icon(
                        t.type == TransactionType.purchase ? Icons.local_shipping : (t.type == TransactionType.refund ? Icons.undo : Icons.shopping_bag),
                        color: color,
                      ),
                      title: Text('${_typeLabel(context, t.type)} · ${phMoney(context, t.totalAmount)}', style: TextStyle(color: color, fontWeight: FontWeight.bold)),
                      subtitle: Text([
                        fmt.format(t.date.toLocal()),
                        if (t.customerName != null && t.customerName!.isNotEmpty) t.customerName!,
                        if (t.invoiceNumber != null) '#${t.invoiceNumber}',
                        if (!t.synced) ph(context, 'not_synced'),
                      ].join(' · ')),
                      children: [
                        ...t.items.map((it) => ListTile(
                              dense: true,
                              title: Text(it.drugName),
                              trailing: Text('×${it.quantity}${it.subtotal > 0 ? '  ${phMoney(context, it.subtotal)}' : ''}'),
                            )),
                        if (t.discount > 0) ListTile(dense: true, title: Text(ph(context, 'discount')), trailing: Text('-${phMoney(context, t.discount)}')),
                        if (t.type == TransactionType.sale && t.synced && canEdit)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton.icon(
                              icon: const Icon(Icons.undo, color: Colors.red),
                              label: Text(ph(context, 'return_sale'), style: const TextStyle(color: Colors.red)),
                              onPressed: () => _startReturn(context, t),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    ]);
  }

  Future<void> _startReturn(BuildContext context, PharmacyTransaction sale) async {
    final pharmacy = context.read<PharmacyProvider>();
    // Units already returned from this sale, per drug.
    final returned = <String, int>{};
    for (final r in pharmacy.transactions.where((t) => t.type == TransactionType.refund && t.referenceId == sale.id)) {
      for (final i in r.items) {
        returned[i.drugId] = (returned[i.drugId] ?? 0) + i.quantity;
      }
    }
    final sold = <String, TransactionItem>{};
    for (final i in sale.items) {
      final prev = sold[i.drugId];
      sold[i.drugId] = prev == null
          ? i
          : TransactionItem(drugId: i.drugId, drugName: i.drugName, quantity: prev.quantity + i.quantity, pricePerUnit: i.pricePerUnit, subtotal: prev.subtotal + i.subtotal);
    }
    final qty = {for (final id in sold.keys) id: 0};
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ph(ctx, 'return_title')),
          content: SizedBox(
            width: 420,
            child: ListView(shrinkWrap: true, children: [
              ...sold.values.map((item) {
                final max = item.quantity - (returned[item.drugId] ?? 0);
                return ListTile(
                  title: Text(item.drugName),
                  subtitle: Text(ph(ctx, 'returnable', args: {'n': max})),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: qty[item.drugId]! > 0 ? () => setLocal(() => qty[item.drugId] = qty[item.drugId]! - 1) : null,
                    ),
                    Text('${qty[item.drugId]}'),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: qty[item.drugId]! < max ? () => setLocal(() => qty[item.drugId] = qty[item.drugId]! + 1) : null,
                    ),
                  ]),
                );
              }),
              TextField(controller: reason, decoration: InputDecoration(labelText: ph(ctx, 'reason'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
            FilledButton(
              onPressed: qty.values.any((v) => v > 0) ? () => Navigator.pop(ctx, true) : null,
              child: Text(ph(ctx, 'return_sale')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await pharmacy.returnSale(sale.id, qty, reason: reason.text.trim().isEmpty ? null : reason.text.trim());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'return_done')), backgroundColor: Colors.green.shade700));
      }
      _load();
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    }
  }

  Widget _expiryView(BuildContext context) {
    final list = _expiring;
    final pharmacy = context.watch<PharmacyProvider>();
    return Column(children: [
      Row(children: [
        const SizedBox(width: 8),
        for (final d in [30, 60, 90, 180])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: ChoiceChip(
              label: Text(ph(context, 'within_days', args: {'n': d})),
              selected: _expiryDays == d,
              onSelected: (_) {
                setState(() => _expiryDays = d);
                _load();
              },
            ),
          ),
        const Spacer(),
        IconButton(
          tooltip: ph(context, 'export_csv'),
          icon: const Icon(Icons.download),
          onPressed: list == null || list.isEmpty
              ? null
              : () => _exportCsv('pharmacy-expiry', [
                    ['drug', 'batch', 'expiry', 'quantity_units', 'cost_per_pack'],
                    ...list.map((e) => [e.drugName, e.batch.batchNumber, phDate(e.batch.expiryDate), e.batch.quantity, e.batch.purchasePrice]),
                  ]),
        ),
      ]),
      Expanded(
        child: list == null
            ? (_offline ? Center(child: Text(ph(context, 'needs_server'))) : const Center(child: CircularProgressIndicator()))
            : list.isEmpty
                ? Center(child: Text(ph(context, 'all_good')))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final e = list[i];
                      final days = e.batch.daysToExpiry ?? 0;
                      final drug = pharmacy.drugs.where((d) => d.id == e.batch.drugId).firstOrNull;
                      return ListTile(
                        leading: Icon(e.batch.isExpired ? Icons.block : Icons.hourglass_bottom, color: expiryColor(days)),
                        title: Text(e.drugName),
                        subtitle: Text('${ph(context, 'batch_no')}: ${e.batch.batchNumber ?? '-'} · ${phDate(e.batch.expiryDate)}'),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(days < 0 ? ph(context, 'expired_ago', args: {'n': -days}) : ph(context, 'days_left', args: {'n': days}),
                              style: TextStyle(color: expiryColor(days), fontWeight: FontWeight.bold, fontSize: 12)),
                          Text(phStockText(context, e.batch.quantity, drug?.unitsPerPack ?? 1, unitName: drug?.unitName), style: const TextStyle(fontSize: 12)),
                        ]),
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: e.batch.drugId)))
                            .then((_) => _load()),
                      );
                    },
                  ),
      ),
    ]);
  }
}
