import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_batch.dart';
import '../../models/pharmacy_drug.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_form_sheet.dart';
import 'pharmacy_scanner.dart';
import 'ph_strings.dart';

Color expiryColor(int? days) {
  if (days == null) return Colors.grey;
  if (days < 0) return Colors.red.shade700;
  if (days <= 30) return Colors.red;
  if (days <= 90) return Colors.orange.shade800;
  return Colors.green.shade700;
}

String movementLabel(BuildContext context, String type) => ph(context, 'mv_$type');

/// One drug: its batches (each with expiry, quantity and cost), stock movements and barcodes.
class DrugDetailScreen extends StatefulWidget {
  final String drugId;
  const DrugDetailScreen({super.key, required this.drugId});

  @override
  State<DrugDetailScreen> createState() => _DrugDetailScreenState();
}

class _DrugDetailScreenState extends State<DrugDetailScreen> {
  List<PharmacyBatch>? _batches;
  List<StockMovement>? _movements;
  List<String>? _barcodes;
  String? _error;
  bool _showEmpty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pharmacy = context.read<PharmacyProvider>();
    try {
      final results = await Future.wait([
        pharmacy.fetchBatches(widget.drugId, includeEmpty: _showEmpty),
        pharmacy.fetchMovements(drugId: widget.drugId, limit: 100),
        pharmacy.fetchBarcodes(widget.drugId),
      ]);
      if (!mounted) return;
      setState(() {
        _batches = results[0] as List<PharmacyBatch>;
        _movements = results[1] as List<StockMovement>;
        _barcodes = results[2] as List<String>;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _adjust(PharmacyDrug drug, PharmacyBatch batch, String type) async {
    final qty = TextEditingController(text: type == 'dispose' ? '0' : '${batch.quantity}');
    final reason = TextEditingController(text: type == 'dispose' ? (batch.isExpired ? ph(context, 'reason_expired') : '') : ph(context, 'reason_count'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(ph(ctx, type == 'dispose' ? 'dispose' : 'adjust_count')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${ph(ctx, 'batch_no')}: ${batch.batchNumber ?? '-'} · ${ph(ctx, 'expiry')}: ${phDate(batch.expiryDate)}'),
          Text('${ph(ctx, 'stock')}: ${phStockText(ctx, batch.quantity, drug.unitsPerPack, unitName: drug.unitName)} (${batch.quantity})'),
          const SizedBox(height: 12),
          TextField(
            controller: qty,
            keyboardType: TextInputType.number,
            inputFormatters: const [PhNumberFormatter(decimal: false)],
            decoration: InputDecoration(labelText: ph(ctx, type == 'dispose' ? 'dispose_qty' : 'new_qty_units'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(controller: reason, decoration: InputDecoration(labelText: ph(ctx, 'reason'), border: const OutlineInputBorder())),
          if (type == 'dispose')
            Wrap(spacing: 6, children: [
              for (final r in ['reason_expired', 'reason_damaged'])
                ActionChip(label: Text(ph(ctx, r)), onPressed: () => reason.text = ph(ctx, r)),
            ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final newQty = phParseInt(qty.text);
    if (newQty == null || reason.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'reason_required'))));
      return;
    }
    try {
      await context.read<PharmacyProvider>().adjustBatch(batch, type: type, newQuantity: newQty, reason: reason.text.trim());
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    }
  }

  Future<void> _editBatch(PharmacyBatch batch) async {
    final number = TextEditingController(text: batch.batchNumber ?? '');
    final cost = TextEditingController(text: batch.purchasePrice.toString());
    DateTime? expiry = batch.expiryDate;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(scrollable: true, 
          title: Text(ph(ctx, 'edit_batch')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: number, decoration: InputDecoration(labelText: ph(ctx, 'batch_no'))),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(ph(ctx, 'expiry')),
              subtitle: Text(phDate(expiry)),
              trailing: const Icon(Icons.event),
              onTap: () async {
                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: expiry ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(DateTime.now().year + 15),
                  initialDatePickerMode: DatePickerMode.year,
                );
                if (picked != null) setLocal(() => expiry = picked);
              },
            ),
            TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: ph(ctx, 'purchase_price_pack'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<PharmacyProvider>().updateBatch(batch,
          batchNumber: number.text.trim(), expiryDate: expiry, purchasePrice: phParseNum(cost.text));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    }
  }

  Future<void> _addBarcode() async {
    final scan = await scanOnce(context);
    if (scan == null || !mounted) return;
    try {
      await context.read<PharmacyProvider>().addBarcode(widget.drugId, scan.code);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    final drug = pharmacy.drugs.where((d) => d.id == widget.drugId).firstOrNull;
    if (drug == null) return Scaffold(appBar: AppBar(), body: Center(child: Text(ph(context, 'no_drugs'))));

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(drug.name),
          actions: [
            if (canEdit)
              IconButton(
                tooltip: ph(context, 'edit_drug'),
                icon: const Icon(Icons.edit),
                onPressed: () async {
                  await showDrugForm(context, drug: drug);
                  _load();
                },
              ),
          ],
          bottom: TabBar(labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: Colors.white, dividerColor: Colors.transparent, tabs: [
            Tab(text: ph(context, 'batches')),
            Tab(text: ph(context, 'movements')),
            Tab(text: ph(context, 'barcodes')),
          ]),
        ),
        body: Column(children: [
          _summary(context, drug),
          if (_error != null)
            MaterialBanner(
              content: Text(ph(context, 'needs_server')),
              leading: const Icon(Icons.cloud_off),
              actions: [TextButton(onPressed: _load, child: const Icon(Icons.refresh))],
            ),
          Expanded(
            child: TabBarView(children: [
              _batchesView(context, drug, canEdit),
              _movementsView(context, drug),
              _barcodesView(context, drug, canEdit),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _summary(BuildContext context, PharmacyDrug drug) {
    Widget cell(String label, String value, {Color? color}) => Expanded(
          child: Column(children: [
            Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color), textAlign: TextAlign.center),
          ]),
        );
    final days = drug.expirationDate?.difference(DateTime.now()).inDays;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      color: Colors.teal.withValues(alpha: 0.06),
      child: Row(children: [
        cell(ph(context, 'stock'), phStockText(context, drug.quantity, drug.unitsPerPack, unitName: drug.unitName),
            color: drug.isLowStock ? Colors.red : null),
        cell(ph(context, 'nearest_expiry'), phDate(drug.expirationDate), color: expiryColor(days)),
        cell(ph(context, 'pack_price'), phMoney(context, drug.sellingPrice)),
        if (drug.soldByUnit) cell(ph(context, 'unit_price'), phMoney(context, drug.effectiveUnitPrice)),
      ]),
    );
  }

  Widget _batchesView(BuildContext context, PharmacyDrug drug, bool canEdit) {
    final batches = _batches;
    if (batches == null) return _error != null ? const SizedBox() : const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          SwitchListTile(
            dense: true,
            title: Text(ph(context, 'show_empty')),
            value: _showEmpty,
            onChanged: (v) {
              setState(() => _showEmpty = v);
              _load();
            },
          ),
          if (batches.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(ph(context, 'no_batches')))),
          ...batches.map((b) {
            final days = b.daysToExpiry;
            final color = expiryColor(days);
            return Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: color.withValues(alpha: 0.12),
                  child: Icon(b.isExpired ? Icons.block : Icons.inventory_2, color: color),
                ),
                title: Text('${ph(context, 'expiry')}: ${phDate(b.expiryDate)}', style: TextStyle(color: color, fontWeight: FontWeight.bold)),
                subtitle: Text([
                  '${ph(context, 'batch_no')}: ${b.batchNumber ?? '-'}',
                  '${ph(context, 'cost')}: ${phMoney(context, b.purchasePrice)}',
                  if (b.receivedAt != null) '${ph(context, 'received')}: ${phDate(b.receivedAt)}',
                  if (b.invoiceNumber != null) '${ph(context, 'invoice')}: ${b.invoiceNumber}',
                  if (days != null) days < 0 ? ph(context, 'expired_ago', args: {'n': -days}) : ph(context, 'days_left', args: {'n': days}),
                ].join('\n')),
                isThreeLine: true,
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(phStockText(context, b.quantity, drug.unitsPerPack, unitName: drug.unitName), style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (canEdit)
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      onSelected: (v) => v == 'edit' ? _editBatch(b) : _adjust(drug, b, v),
                      itemBuilder: (ctx) => [
                        PopupMenuItem(value: 'adjust', child: Text(ph(ctx, 'adjust_count'))),
                        PopupMenuItem(value: 'dispose', child: Text(ph(ctx, 'dispose'), style: const TextStyle(color: Colors.red))),
                        PopupMenuItem(value: 'edit', child: Text(ph(ctx, 'edit_batch'))),
                      ],
                    ),
                ]),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _movementsView(BuildContext context, PharmacyDrug drug) {
    final movements = _movements;
    if (movements == null) return _error != null ? const SizedBox() : const Center(child: CircularProgressIndicator());
    if (movements.isEmpty) return Center(child: Text(ph(context, 'nothing_here')));
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    return ListView.separated(
      itemCount: movements.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final m = movements[i];
        final inbound = m.quantityDelta > 0;
        return ListTile(
          dense: true,
          leading: Icon(inbound ? Icons.south_west : Icons.north_east, color: inbound ? Colors.green : Colors.red),
          title: Text('${movementLabel(context, m.type)}  ${inbound ? '+' : ''}${m.quantityDelta}'),
          subtitle: Text([fmt.format(m.createdAt), if (m.userName != null) m.userName!, if (m.reason != null) m.reason!].join(' · ')),
        );
      },
    );
  }

  Widget _barcodesView(BuildContext context, PharmacyDrug drug, bool canEdit) {
    final codes = _barcodes;
    if (codes == null) return _error != null ? const SizedBox() : const Center(child: CircularProgressIndicator());
    return ListView(children: [
      ...codes.map((c) => ListTile(
            leading: const Icon(Icons.qr_code),
            title: Text(c),
            trailing: canEdit
                ? IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await context.read<PharmacyProvider>().removeBarcode(drug.id, c);
                      _load();
                    },
                  )
                : null,
          )),
      if (canEdit)
        ListTile(
          leading: const Icon(Icons.add, color: Colors.teal),
          title: Text(ph(context, 'add_barcode')),
          subtitle: Text(ph(context, 'scan_to_add')),
          onTap: _addBarcode,
        ),
    ]);
  }
}
