import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_transaction.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/clinic_system_api_service.dart';
import 'ph_strings.dart';

/// Returns ("المرتجعات"): find the sale by invoice number, customer or drug, then return all or
/// part of it. Returned stock goes back into the batch it was sold from.
class ReturnsScreen extends StatefulWidget {
  const ReturnsScreen({super.key});

  @override
  State<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends State<ReturnsScreen> {
  String _q = '';

  @override
  void initState() {
    super.initState();
    context.read<PharmacyProvider>().refreshTransactions();
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final q = _q.trim().toLowerCase().replaceAll('#', '');
    final refunds = pharmacy.transactions.where((t) => t.type == TransactionType.refund).map((t) => t.referenceId).toSet();
    final sales = pharmacy.transactions
        .where((t) => t.type == TransactionType.sale)
        .where((t) =>
            q.isEmpty ||
            t.invoiceNumber == q ||
            (t.customerName?.toLowerCase().contains(q) ?? false) ||
            t.items.any((i) => i.drugName.toLowerCase().contains(q)))
        .take(200)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'returns'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(
              hintText: ph(context, 'returns_hint'),
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: pharmacy.refreshTransactions,
            child: sales.isEmpty
                ? ListView(children: [Padding(padding: const EdgeInsets.all(48), child: Center(child: Text(ph(context, 'no_sales'))))])
                : ListView.builder(
                    itemCount: sales.length,
                    itemBuilder: (context, i) {
                      final t = sales[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: Colors.teal.shade50,
                            child: Text(t.invoiceNumber ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.teal)),
                          ),
                          title: Text(t.items.map((e) => e.drugName).join('، '), maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text([
                            DateFormat('yyyy-MM-dd HH:mm').format(t.date.toLocal()),
                            t.customerName ?? ph(context, 'walk_in'),
                            if (t.paymentMethod != null) ph(context, 'pay_${t.paymentMethod}'),
                          ].join(' · ')),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(phMoney(context, t.totalAmount), style: const TextStyle(fontWeight: FontWeight.bold)),
                            if (refunds.contains(t.id)) Text(ph(context, 'returned_badge'), style: TextStyle(fontSize: 11, color: Colors.orange.shade800)),
                            if (!t.synced) Text(ph(context, 'not_synced'), style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ]),
                          onTap: () => startReturn(context, t),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

/// Opens the return sheet for [sale]. Returns true when a return was recorded.
Future<bool> startReturn(BuildContext context, PharmacyTransaction sale) async {
  if (!sale.synced) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'unsynced_sale'))));
    return false;
  }
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ReturnSheet(sale: sale),
  );
  return done == true;
}

class _ReturnSheet extends StatefulWidget {
  final PharmacyTransaction sale;
  const _ReturnSheet({required this.sale});

  @override
  State<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<_ReturnSheet> {
  late final Map<String, TransactionItem> _sold;
  final Map<String, int> _returned = {};
  final Map<String, int> _qty = {};
  String? _reason;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final pharmacy = context.read<PharmacyProvider>();
    _sold = {};
    for (final i in widget.sale.items) {
      final prev = _sold[i.drugId];
      _sold[i.drugId] = prev == null
          ? i
          : TransactionItem(drugId: i.drugId, drugName: i.drugName, quantity: prev.quantity + i.quantity, pricePerUnit: i.pricePerUnit, subtotal: prev.subtotal + i.subtotal);
    }
    for (final r in pharmacy.transactions.where((t) => t.type == TransactionType.refund && t.referenceId == widget.sale.id)) {
      for (final i in r.items) {
        _returned[i.drugId] = (_returned[i.drugId] ?? 0) + i.quantity;
      }
    }
    for (final id in _sold.keys) {
      _qty[id] = 0;
    }
  }

  int _max(String id) => (_sold[id]!.quantity - (_returned[id] ?? 0)).clamp(0, 1 << 30);

  double get _refund {
    final sale = widget.sale;
    final gross = sale.totalAmount + sale.discount;
    final ratio = gross > 0 && sale.discount > 0 ? sale.totalAmount / gross : 1.0;
    return _qty.entries.fold<double>(0, (s, e) {
      final item = _sold[e.key]!;
      final unit = item.quantity > 0 ? item.subtotal / item.quantity : item.pricePerUnit;
      return s + e.value * unit * ratio;
    });
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      await context.read<PharmacyProvider>().returnSale(widget.sale.id, _qty, reason: _reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.green.shade700, content: Text(ph(context, 'return_done'))));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final offline = e is! ClinicSystemApiException || e.statusCode == null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.red.shade700,
        content: Text(offline ? ph(context, 'needs_server') : (e).message),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final sale = widget.sale;
    final anything = _qty.values.any((v) => v > 0);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(ph(context, 'return_title'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          Text([
            if (sale.invoiceNumber != null) ph(context, 'sale_number', args: {'n': sale.invoiceNumber!}),
            DateFormat('yyyy-MM-dd HH:mm').format(sale.date.toLocal()),
            sale.customerName ?? ph(context, 'walk_in'),
            phMoney(context, sale.totalAmount),
          ].join(' · '), style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              icon: const Icon(Icons.select_all),
              label: Text(ph(context, 'return_all')),
              onPressed: () => setState(() {
                for (final id in _sold.keys) {
                  _qty[id] = _max(id);
                }
              }),
            ),
          ),
          for (final item in _sold.values)
            Builder(builder: (context) {
              final drug = pharmacy.drugs.where((d) => d.id == item.drugId).firstOrNull;
              final upp = drug?.unitsPerPack ?? 1;
              final max = _max(item.drugId);
              final q = _qty[item.drugId]!;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.drugName, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      '${ph(context, 'qty')}: ${phStockText(context, item.quantity, upp, unitName: drug?.unitName)}'
                      '${(_returned[item.drugId] ?? 0) > 0 ? ' · ${ph(context, 'already_returned')}: ${phStockText(context, _returned[item.drugId]!, upp, unitName: drug?.unitName)}' : ''}',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                    Row(children: [
                      Text(ph(context, 'return_qty')),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: q > 0 ? () => setState(() => _qty[item.drugId] = (q - (upp > 1 && q >= upp && q % upp == 0 ? upp : 1)).clamp(0, max)) : null,
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 70),
                        child: Text(q == 0 ? '0' : phStockText(context, q, upp, unitName: drug?.unitName), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: q < max ? () => setState(() => _qty[item.drugId] = (q + (upp > 1 && max - q >= upp && q % upp == 0 ? upp : 1)).clamp(0, max)) : null,
                      ),
                    ]),
                  ]),
                ),
              );
            }),
          const SizedBox(height: 8),
          Text(ph(context, 'reason')),
          Wrap(spacing: 6, children: [
            for (final r in ['reason_customer', 'reason_wrong_item', 'reason_damaged', 'reason_expired'])
              ChoiceChip(
                label: Text(ph(context, r)),
                selected: _reason == ph(context, r),
                onSelected: (v) => setState(() => _reason = v ? ph(context, r) : null),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Text(ph(context, 'refund_amount'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const Spacer(),
            Text(phMoney(context, _refund), style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.orange.shade900)),
          ]),
          if (sale.paymentMethod == 'credit')
            Text(ph(context, 'refund_to_account'), style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.orange.shade800),
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.undo),
              label: Text(anything ? ph(context, 'confirm_return') : ph(context, 'nothing_to_return')),
              onPressed: _busy || !anything ? null : _confirm,
            ),
          ),
        ]),
      ),
    );
  }
}
