import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_batch.dart';
import '../../models/pharmacy_drug.dart';
import '../../models/pharmacy_transaction.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'drug_detail_screen.dart';
import 'pharmacy_access.dart';
import 'ph_strings.dart';

/// The pharmacy's front page: today's numbers and everything that needs attention (expired and
/// expiring batches, low and empty stock, waiting prescriptions, unsent offline work).
class PharmacyHomeTab extends StatefulWidget {
  /// Switches the portal to another tab ('sales', 'inventory', 'receiving', 'reports').
  final void Function(String tabId)? onGoTo;
  /// Opens a screen ('price', 'returns', 'customers', 'reorder', 'insights', 'shift', 'supplier_accounts', 'settings').
  final void Function(String screen)? onOpen;
  const PharmacyHomeTab({super.key, this.onGoTo, this.onOpen});

  @override
  State<PharmacyHomeTab> createState() => _PharmacyHomeTabState();
}

class _PharmacyHomeTabState extends State<PharmacyHomeTab> with AutomaticKeepAliveClientMixin {
  List<ExpiringBatch>? _expiring;
  PharmacySalesSummary? _today;
  bool _offline = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pharmacy = context.read<PharmacyProvider>();
    final now = DateTime.now();
    try {
      final results = await Future.wait([
        pharmacy.fetchExpiring(days: 90),
        pharmacy.fetchSummary(from: DateTime(now.year, now.month, now.day)),
      ]);
      if (!mounted) return;
      setState(() {
        _expiring = results[0] as List<ExpiringBatch>;
        _today = results[1] as PharmacySalesSummary;
        _offline = false;
      });
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    }
    pharmacy.refreshPendingPrescriptions();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final pharmacy = context.watch<PharmacyProvider>();
    final now = DateTime.now();

    // Today's figures: from the server, or from this device's own sales when offline.
    final localToday = pharmacy.transactions.where((t) =>
        t.type == TransactionType.sale && t.date.year == now.year && t.date.month == now.month && t.date.day == now.day);
    final salesToday = _today?.netSales ?? localToday.fold<double>(0, (s, t) => s + t.totalAmount);
    final countToday = _today?.salesCount ?? localToday.length;

    final stocked = pharmacy.drugs.where((d) => d.quantity > 0).toList();
    final low = stocked.where((d) => d.isLowStock).toList()..sort((a, b) => a.packs.compareTo(b.packs));
    // Drugs that were bought before (have a cost) but have run out.
    final out = pharmacy.drugs.where((d) => d.quantity <= 0 && d.purchasePrice > 0).toList();
    final stockValue = stocked.fold<double>(0, (s, d) => s + d.purchasePrice * d.quantity / (d.unitsPerPack <= 0 ? 1 : d.unitsPerPack));

    final expiring = _expiring ?? const <ExpiringBatch>[];
    final expired = expiring.where((e) => e.batch.isExpired).toList();
    final soon = expiring.where((e) => !e.batch.isExpired).toList();

    return RefreshIndicator(
      onRefresh: () async {
        await pharmacy.syncDrugsRemote();
        await _load();
      },
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_offline)
            Card(
              color: Colors.orange.shade50,
              child: ListTile(leading: const Icon(Icons.cloud_off, color: Colors.orange), title: Text(ph(context, 'offline_note'))),
            ),
          if (pharmacy.pendingSyncCount > 0)
            Card(
              color: Colors.amber.shade50,
              child: ListTile(
                leading: const Icon(Icons.sync_problem, color: Colors.amber),
                title: Text('${ph(context, 'pending_sync')}: ${pharmacy.pendingSyncCount}'),
                subtitle: pharmacy.lastSyncError == null ? null : Text(phSyncError(context, pharmacy.lastSyncError!)),
                trailing: TextButton(onPressed: () => sendPendingNow(context), child: Text(ph(context, 'sync_now'))),
              ),
            ),
          _quickActions(context),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth > 600;
            final tiles = [
              _stat(context, ph(context, 'today_sales'), phMoney(context, salesToday), Icons.point_of_sale, Colors.teal),
              _stat(context, ph(context, 'today_profit'), _today == null ? '-' : phMoney(context, _today!.grossProfit), Icons.trending_up, Colors.green),
              _stat(context, ph(context, 'today_count'), '$countToday', Icons.receipt_long, Colors.indigo),
              _stat(context, ph(context, 'stock_value'), phMoney(context, stockValue), Icons.inventory, Colors.brown),
            ];
            return GridView.count(
              crossAxisCount: wide ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: wide ? 2.2 : 1.9,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: tiles,
            );
          }),
          const SizedBox(height: 8),
          if (pharmacy.pendingPrescriptions.isNotEmpty)
            Card(
              color: Colors.blue.shade50,
              child: ListTile(
                leading: const Icon(Icons.assignment, color: Colors.blue),
                title: Text('${ph(context, 'pending_rx')}: ${pharmacy.pendingPrescriptions.length}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onGoTo?.call('sales'),
              ),
            ),
          _section(
            context,
            title: ph(context, 'expired_title'),
            color: Colors.red.shade700,
            icon: Icons.block,
            loading: _expiring == null && !_offline,
            children: expired.map((e) => _batchTile(context, e)).toList(),
          ),
          _section(
            context,
            title: ph(context, 'expiring_title'),
            color: Colors.orange.shade800,
            icon: Icons.hourglass_bottom,
            loading: _expiring == null && !_offline,
            children: soon.map((e) => _batchTile(context, e)).toList(),
          ),
          _section(
            context,
            title: ph(context, 'low_stock_title'),
            color: Colors.deepOrange,
            icon: Icons.trending_down,
            children: low.map((d) => _drugTile(context, d)).toList(),
          ),
          _section(
            context,
            title: ph(context, 'out_of_stock_title'),
            color: Colors.grey.shade700,
            icon: Icons.remove_shopping_cart,
            children: out.map((d) => _drugTile(context, d)).toList(),
          ),
        ],
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    final perms = context.watch<PermissionProvider>();
    bool can(String page) => canOpenPharmacyPage(perms, page);
    final actions = <(IconData, String, Color, VoidCallback)>[
      (Icons.point_of_sale, ph(context, 'qa_sell'), Colors.teal, () => widget.onGoTo?.call('sales')),
      (Icons.price_check, ph(context, 'price_check'), Colors.indigo, () => widget.onOpen?.call('price')),
      (Icons.local_shipping, ph(context, 'qa_receive'), Colors.brown, () => widget.onGoTo?.call('receiving')),
      if (can('returns')) (Icons.undo, ph(context, 'returns'), Colors.orange.shade800, () => widget.onOpen?.call('returns')),
      if (can('customers')) (Icons.account_balance_wallet, ph(context, 'customers_short'), Colors.deepPurple, () => widget.onOpen?.call('customers')),
      (Icons.inventory_2, ph(context, 'qa_inventory'), Colors.blueGrey, () => widget.onGoTo?.call('inventory')),
      if (can('reorder')) (Icons.playlist_add_check, ph(context, 'reorder'), Colors.red.shade700, () => widget.onOpen?.call('reorder')),
      if (can('shift')) (Icons.point_of_sale_outlined, ph(context, 'shift'), Colors.green.shade800, () => widget.onOpen?.call('shift')),
      if (can('supplier_accounts')) (Icons.store, ph(context, 'supplier_accounts'), Colors.indigo, () => widget.onOpen?.call('supplier_accounts')),
    ];
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 600 ? 6 : 3;
      return GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.25,
        children: [
          for (final (icon, label, color, onTap) in actions)
            Material(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CircleAvatar(radius: 20, backgroundColor: color, child: Icon(icon, color: Colors.white, size: 22)),
                  const SizedBox(height: 6),
                  Text(label, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
                ]),
              ),
            ),
        ],
      );
    });
  }

  Widget _stat(BuildContext context, String label, String value, IconData icon, Color color) {
    return Card(
      elevation: 0,
      color: color.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 6),
            Expanded(child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade700), overflow: TextOverflow.ellipsis)),
          ]),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
          ),
        ]),
      ),
    );
  }

  Widget _section(BuildContext context,
      {required String title, required Color color, required IconData icon, required List<Widget> children, bool loading = false}) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ExpansionTile(
        initiallyExpanded: children.isNotEmpty && children.length <= 5,
        leading: Icon(icon, color: color),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        trailing: loading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : CircleAvatar(
                radius: 14,
                backgroundColor: children.isEmpty ? Colors.green.shade100 : color.withValues(alpha: 0.15),
                child: Text('${children.length}', style: TextStyle(fontSize: 12, color: children.isEmpty ? Colors.green.shade800 : color)),
              ),
        children: children.isEmpty ? [ListTile(dense: true, title: Text(ph(context, 'all_good')))] : children.take(50).toList(),
      ),
    );
  }

  Widget _batchTile(BuildContext context, ExpiringBatch e) {
    final days = e.batch.daysToExpiry ?? 0;
    final drug = context.read<PharmacyProvider>().drugs.where((d) => d.id == e.batch.drugId).firstOrNull;
    return ListTile(
      dense: true,
      title: Text(e.drugName),
      subtitle: Text('${ph(context, 'batch_no')}: ${e.batch.batchNumber ?? '-'} · ${phDate(e.batch.expiryDate)}'),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(days < 0 ? ph(context, 'expired_ago', args: {'n': -days}) : ph(context, 'days_left', args: {'n': days}),
            style: TextStyle(color: expiryColor(days), fontWeight: FontWeight.bold, fontSize: 12)),
        Text(phStockText(context, e.batch.quantity, drug?.unitsPerPack ?? 1, unitName: drug?.unitName), style: const TextStyle(fontSize: 12)),
      ]),
      onTap: () => _open(context, e.batch.drugId),
    );
  }

  Widget _drugTile(BuildContext context, PharmacyDrug d) => ListTile(
        dense: true,
        title: Text(d.name),
        subtitle: Text([d.strength, d.formCategory].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
        trailing: Text(phStockText(context, d.quantity, d.unitsPerPack, unitName: d.unitName),
            style: TextStyle(color: d.quantity <= 0 ? Colors.red : Colors.deepOrange, fontWeight: FontWeight.bold)),
        onTap: () => _open(context, d.id),
      );

  void _open(BuildContext context, String drugId) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drugId))).then((_) => _load());
  }
}

/// "Send now": sends the queued operations and says what happened, instead of nothing.
Future<void> sendPendingNow(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final pharmacy = context.read<PharmacyProvider>();
  final error = await pharmacy.flushOutbox();
  if (!context.mounted) return;
  final left = pharmacy.pendingSyncCount;
  messenger.showSnackBar(SnackBar(
    backgroundColor: error == null && left == 0 ? Colors.green.shade700 : Colors.orange.shade800,
    content: Text(error != null
        ? phSyncError(context, error)
        : left == 0
            ? ph(context, 'sync_done')
            : '${ph(context, 'pending_sync')}: $left'),
  ));
}
