import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/pharmacy_drug.dart';
import '../models/prescription.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/pharmacy_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../widgets/health_beauty_loading.dart';
import 'pharmacy/accounts_screens.dart';
import 'pharmacy/customers_screen.dart';
import 'pharmacy/import_drugs_screen.dart';
import 'pharmacy/invoice_paste_screen.dart';
import 'pharmacy/insights_screen.dart';
import 'pharmacy/price_tools_screen.dart';
import 'pharmacy/stock_count_screen.dart';
import 'pharmacy/drug_detail_screen.dart';
import 'pharmacy/drug_form_sheet.dart';
import 'pharmacy/drug_picker.dart';
import 'pharmacy/pharmacy_access.dart';
import 'pharmacy/pharmacy_home_tab.dart';
import 'pharmacy/pharmacy_reports_tab.dart';
import 'pharmacy/pharmacy_scanner.dart';
import 'pharmacy/pharmacy_settings_screen.dart';
import 'pharmacy/ph_strings.dart';
import 'pharmacy/pos_tab.dart';
import 'pharmacy/price_check_screen.dart';
import 'pharmacy/receiving_tab.dart';
import 'pharmacy/returns_screen.dart';

/// Resolves a `PharmacyDrug.imagePath` (a clinic-system URL once uploaded, or a local path for
/// an image that hasn't synced yet) into an `ImageProvider`, or null if there's nothing to show.
ImageProvider? drugImageProvider(String? path) {
  if (path == null) return null;
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return NetworkImage(api.absoluteFileUrl(path), headers: api.fileAuthHeaders);
  }
  final file = File(path);
  return file.existsSync() ? FileImage(file) : null;
}

/// The pharmacy portal: Home, Sales, Inventory, Receiving and Reports, with price check,
/// returns, customer debts and settings one tap away.
class PharmacyScreen extends StatefulWidget {
  /// The tab to open on ('home', 'sales', 'inventory', 'receiving', 'reports'), if allowed.
  final String? initialTab;
  const PharmacyScreen({super.key, this.initialTab});

  @override
  State<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyScreenState extends State<PharmacyScreen> with TickerProviderStateMixin {
  TabController? _tabController;
  List<String> _tabIds = const [];

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  void _goTo(String id) {
    final i = _tabIds.indexOf(id);
    if (i != -1) _tabController?.animateTo(i);
  }

  void _open(String what) {
    if (!canOpenPharmacyPage(context.read<PermissionProvider>(), what)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'access_denied'))));
      return;
    }
    final Widget page = switch (what) {
      'price' => const PriceCheckScreen(scanOnOpen: true),
      'returns' => const ReturnsScreen(),
      'customers' => const CustomersScreen(),
      'reorder' => const InsightsScreen(),
      'insights' => const InsightsScreen(initialTab: 1),
      'shift' => const ShiftScreen(),
      'supplier_accounts' => const SupplierAccountsScreen(),
      'stock_count' => const StockCountScreen(),
      'price_tools' => const PriceToolsScreen(),
      'import_drugs' => const ImportDrugsScreen(),
      'invoice_json' => const InvoicePasteScreen(),
      _ => const PharmacySettingsScreen(),
    };
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final pharmacy = context.watch<PharmacyProvider>();
    context.watch<L10nProvider>(); // rebuild on language change

    if (pharmacy.isLoading && pharmacy.drugs.isEmpty) {
      return const HealthBeautyLoading();
    }

    bool any(List<String> perms) => perms.any(permissions.canAccess);

    final allTabs = <({String id, String title, IconData icon, bool allowed, Widget widget})>[
      (
        id: 'home',
        title: ph(context, 'tab_home'),
        icon: Icons.space_dashboard,
        allowed: any(['pharmacy_tabs_alerts', 'pharmacy_tabs_inventory']),
        widget: PharmacyHomeTab(onGoTo: _goTo, onOpen: _open),
      ),
      (id: 'sales', title: ph(context, 'tab_sales'), icon: Icons.point_of_sale, allowed: any(['pharmacy_tabs_sales', 'pharmacy_tabs_pending']), widget: const PosTab()),
      (id: 'inventory', title: ph(context, 'tab_inventory'), icon: Icons.inventory_2, allowed: any(['pharmacy_tabs_inventory']), widget: const InventoryTab()),
      (
        id: 'receiving',
        title: ph(context, 'tab_receiving'),
        icon: Icons.local_shipping,
        allowed: permissions.canModifyData && any(['pharmacy_tabs_smart_add', 'pharmacy_tabs_inventory']),
        widget: const ReceivingTab(),
      ),
      (id: 'reports', title: ph(context, 'tab_reports'), icon: Icons.bar_chart, allowed: any(['pharmacy_tabs_history']), widget: const PharmacyReportsTab()),
    ];

    final availableTabs = permissions.canAccess('pharmacy') ? allTabs.where((t) => t.allowed).toList() : <({String id, String title, IconData icon, bool allowed, Widget widget})>[];

    if (availableTabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(ph(context, 'pharmacy'))),
        body: Center(child: Text(ph(context, 'access_denied'))),
      );
    }

    final ids = availableTabs.map((t) => t.id).toList();
    if (_tabController == null || _tabController!.length != ids.length) {
      _tabController?.dispose();
      final start = _tabController == null && widget.initialTab != null ? ids.indexOf(widget.initialTab!) : -1;
      _tabController = TabController(length: ids.length, vsync: this, initialIndex: start < 0 ? 0 : start);
    }
    _tabIds = ids;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 0,
        backgroundColor: Colors.teal.shade800,
        foregroundColor: Colors.white,
        elevation: 2,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Row(
            children: [
              // The app bar is collapsed to just the tabs, which also hid the usual back arrow.
              // If the pharmacy was opened directly (a browser refresh on its address), there is
              // nothing to go back to, so return to the home screen instead.
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const BackButtonIcon(),
                color: Colors.white,
                onPressed: () {
                  final nav = Navigator.of(context);
                  if (nav.canPop()) {
                    nav.pop();
                  } else {
                    nav.pushReplacementNamed('/');
                  }
                },
              ),
              Expanded(
                child: TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  indicatorColor: Colors.amberAccent,
                  indicatorWeight: 3,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.normal, fontSize: 12),
                  tabs: availableTabs
                      .map((t) => Tab(
                            height: 46,
                            child: Row(children: [
                              Icon(t.icon, size: 18),
                              const SizedBox(width: 6),
                              Text(t.title),
                              if (t.id == 'sales' && pharmacy.pendingPrescriptions.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                CircleAvatar(
                                  radius: 9,
                                  backgroundColor: Colors.amberAccent,
                                  child: Text('${pharmacy.pendingPrescriptions.length}', style: const TextStyle(fontSize: 10, color: Colors.black)),
                                ),
                              ],
                            ]),
                          ))
                      .toList(),
                ),
              ),
              if (pharmacy.pendingSyncCount > 0)
                IconButton(
                  tooltip: '${ph(context, 'pending_sync')}: ${pharmacy.pendingSyncCount}',
                  icon: Badge(label: Text('${pharmacy.pendingSyncCount}'), child: const Icon(Icons.cloud_upload, color: Colors.white)),
                  onPressed: () => sendPendingNow(context),
                ),
              IconButton(
                tooltip: ph(context, 'price_check'),
                icon: const Icon(Icons.price_check, color: Colors.white),
                onPressed: () => _open('price'),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: _open,
                itemBuilder: (ctx) => [
                  for (final item in [
                  PopupMenuItem(value: 'returns', child: ListTile(leading: const Icon(Icons.undo), title: Text(ph(ctx, 'returns')))),
                  PopupMenuItem(value: 'customers', child: ListTile(leading: const Icon(Icons.account_balance_wallet), title: Text(ph(ctx, 'customers')))),
                  PopupMenuItem(value: 'supplier_accounts', child: ListTile(leading: const Icon(Icons.store), title: Text(ph(ctx, 'supplier_accounts')))),
                  PopupMenuItem(value: 'shift', child: ListTile(leading: const Icon(Icons.point_of_sale_outlined), title: Text(ph(ctx, 'shift')))),
                  PopupMenuItem(value: 'reorder', child: ListTile(leading: const Icon(Icons.playlist_add_check), title: Text(ph(ctx, 'reorder')))),
                  PopupMenuItem(value: 'insights', child: ListTile(leading: const Icon(Icons.insights), title: Text(ph(ctx, 'insights')))),
                  PopupMenuItem(value: 'stock_count', child: ListTile(leading: const Icon(Icons.fact_check), title: Text(ph(ctx, 'stock_count')))),
                  PopupMenuItem(value: 'price_tools', child: ListTile(leading: const Icon(Icons.price_change), title: Text(ph(ctx, 'price_tools')))),
                  PopupMenuItem(value: 'invoice_json', child: ListTile(leading: const Icon(Icons.data_object), title: Text(ph(ctx, 'inv_title')))),
                  PopupMenuItem(value: 'import_drugs', child: ListTile(leading: const Icon(Icons.upload_file), title: Text(ph(ctx, 'import_drugs')))),
                  PopupMenuItem(value: 'settings', child: ListTile(leading: const Icon(Icons.settings), title: Text(ph(ctx, 'settings')))),
                  ])
                    if (canOpenPharmacyPage(permissions, item.value!)) item,
                ],
              ),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: availableTabs.map((t) => t.widget).toList(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- inventory

class InventoryTab extends StatefulWidget {
  const InventoryTab({super.key});

  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

enum _InvFilter { inStock, low, expiring, out, all }

enum _InvSort { name, expiry, stock, shelf }

class _InventoryTabState extends State<InventoryTab> with AutomaticKeepAliveClientMixin {
  String? _drugCategory;
  String? _formCategory;
  String _q = '';
  _InvFilter _filter = _InvFilter.inStock;
  _InvSort _sort = _InvSort.name;
  final _search = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Adds a drug and shows it. A new drug has no stock yet, so the default "in stock" view would
  /// hide it, which looked as if nothing was saved: switch to "all" and search for it.
  Future<void> _addDrug({String? barcode}) async {
    final created = await showDrugForm(context, barcode: barcode);
    if (created == null || !mounted) return;
    setState(() {
      if (!_matchesFilter(created)) _filter = _InvFilter.all;
      _drugCategory = null;
      _formCategory = null;
      _search.text = created.name;
      _q = created.name;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: Colors.green.shade700,
      content: Text(ph(context, created.quantity > 0 ? 'saved' : 'drug_saved_no_stock')),
    ));
  }

  bool _matchesFilter(PharmacyDrug d) {
    final days = d.expirationDate?.difference(DateTime.now()).inDays;
    return switch (_filter) {
      _InvFilter.inStock => d.quantity > 0,
      _InvFilter.low => d.quantity > 0 && d.isLowStock,
      _InvFilter.expiring => d.quantity > 0 && days != null && days <= 90,
      _InvFilter.out => d.quantity <= 0 && d.purchasePrice > 0,
      _InvFilter.all => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final pharmacy = context.watch<PharmacyProvider>();
    final canEdit = context.watch<PermissionProvider>().canModifyData;

    final drugs = pharmacy.drugs
        .where((d) =>
            (_drugCategory == null || d.category == _drugCategory) &&
            (_formCategory == null || d.formCategory == _formCategory) &&
            _matchesFilter(d) &&
            drugMatches(d, _q))
        .toList();
    int byName(PharmacyDrug a, PharmacyDrug b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
    drugs.sort(switch (_sort) {
      _InvSort.name => byName,
      _InvSort.expiry => (a, b) {
          final x = a.expirationDate, y = b.expirationDate;
          if (x == null && y == null) return byName(a, b);
          if (x == null) return 1;
          if (y == null) return -1;
          return x.compareTo(y);
        },
      _InvSort.stock => (a, b) => a.packs.compareTo(b.packs),
      _InvSort.shelf => (a, b) {
          final c = (a.box ?? '~').compareTo(b.box ?? '~');
          return c != 0 ? c : byName(a, b);
        },
    });
    final stockValue = drugs.where((d) => d.quantity > 0).fold<double>(0, (s, d) => s + d.purchasePrice * d.quantity / (d.unitsPerPack <= 0 ? 1 : d.unitsPerPack));

    return Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              heroTag: 'inv_add',
              icon: const Icon(Icons.add),
              label: Text(ph(context, 'create_new_drug')),
              onPressed: () => _addDrug(),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: ph(context, 'search_drugs'),
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: Colors.grey.shade100,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              suffixIcon: _q.isNotEmpty
                  ? IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() {
                        _search.clear();
                        _q = '';
                      }))
                  : (phCameraAvailable
                      ? IconButton(
                          icon: const Icon(Icons.qr_code_scanner, color: Colors.teal),
                          onPressed: () async {
                            final scan = await scanOnce(context);
                            if (scan == null || !context.mounted) return;
                            final drug = await pharmacy.findDrugByCodes(scan.lookupCodes);
                            if (!context.mounted) return;
                            if (drug != null) {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drug.id)));
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(ph(context, 'unknown_barcode', args: {'code': scan.code})),
                                action: canEdit ? SnackBarAction(label: ph(context, 'create_new_drug'), onPressed: () => _addDrug(barcode: scan.code)) : null,
                              ));
                            }
                          },
                        )
                      : null),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              for (final f in _InvFilter.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(ph(context, 'inv_${f.name}'), style: const TextStyle(fontSize: 12)),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Expanded(child: _dropdown(context, ph(context, 'category'), _drugCategory, pharmacy.drugCategories, (v) => setState(() => _drugCategory = v))),
            const SizedBox(width: 8),
            Expanded(child: _dropdown(context, ph(context, 'form'), _formCategory, pharmacy.formCategories, (v) => setState(() => _formCategory = v))),
            PopupMenuButton<_InvSort>(
              tooltip: ph(context, 'sort_by'),
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (ctx) => [for (final s in _InvSort.values) PopupMenuItem(value: s, child: Text(ph(ctx, 'sort_${s.name}')))],
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Row(children: [
            Text(ph(context, 'drugs_count', args: {'n': drugs.length}), style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
            const Spacer(),
            Text('${ph(context, 'stock_value')}: ${phMoney(context, stockValue)}', style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ]),
        ),
        Expanded(
          child: drugs.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey.shade300),
                    const SizedBox(height: 12),
                    Text(ph(context, 'no_drugs'), style: TextStyle(color: Colors.grey.shade600)),
                  ]),
                )
              : RefreshIndicator(
                  onRefresh: pharmacy.syncDrugsRemote,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 88),
                    itemCount: drugs.length,
                    itemBuilder: (context, i) => _drugCard(context, pharmacy, drugs[i], canEdit),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _dropdown(BuildContext context, String label, String? value, List<String> items, ValueChanged<String?> onChanged) {
    return DropdownButtonFormField<String?>(
      initialValue: items.contains(value) ? value : null,
      isExpanded: true,
      isDense: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(ph(context, 'all'))),
        for (final i in items) DropdownMenuItem<String?>(value: i, child: Text(phCat(context, i), overflow: TextOverflow.ellipsis)),
      ],
      onChanged: onChanged,
    );
  }

  Widget _drugCard(BuildContext context, PharmacyProvider pharmacy, PharmacyDrug drug, bool canEdit) {
    final days = drug.expirationDate?.difference(DateTime.now()).inDays;
    final image = drugImageProvider(drug.imagePath);
    final out = drug.quantity <= 0;
    final stockColor = out ? Colors.red : (drug.isLowStock ? Colors.deepOrange : Colors.green.shade700);
    final details = [drug.genericName, drug.strength, phCat(context, drug.formCategory)].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final location = [drug.box, drug.boxPosition].whereType<String>().where((s) => s.isNotEmpty).join(' / ');

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drug.id))),
        onLongPress: canEdit ? () => _actions(context, pharmacy, drug) : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: Colors.teal.shade50,
              backgroundImage: image,
              child: image == null ? Icon(_formIcon(drug.formCategory), color: Colors.teal) : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(drug.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                if (details.isNotEmpty) Text(details, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                const SizedBox(height: 4),
                Wrap(spacing: 10, runSpacing: 2, children: [
                  _tag(Icons.inventory_2, out ? ph(context, 'out_of_stock') : phStockText(context, drug.quantity, drug.unitsPerPack, unitName: drug.unitName), stockColor),
                  if (drug.expirationDate != null && !out) _tag(Icons.event, DateFormat('MM/yyyy').format(drug.expirationDate!), expiryColor(days)),
                  if (location.isNotEmpty) _tag(Icons.place, location, Colors.blueGrey),
                ]),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(phMoney(context, drug.sellingPrice), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal.shade800, fontSize: 15)),
              if (drug.soldByUnit)
                Text('${phMoney(context, drug.effectiveUnitPrice)} / ${drug.unitName?.isNotEmpty == true ? drug.unitName : ph(context, 'unit')}',
                    style: TextStyle(fontSize: 11, color: Colors.teal.shade700)),
              if (canEdit)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_horiz, size: 20),
                  onPressed: () => _actions(context, pharmacy, drug),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _tag(IconData icon, String text, Color color) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 3),
        Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
      ]);

  void _actions(BuildContext context, PharmacyProvider pharmacy, PharmacyDrug drug) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(drug.name, style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(
            leading: const Icon(Icons.edit),
            title: Text(ph(ctx, 'edit_drug')),
            onTap: () {
              Navigator.pop(ctx);
              showDrugForm(context, drug: drug);
            },
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(ph(ctx, 'details')),
            onTap: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drug.id)));
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: Text(ph(ctx, 'delete'), style: const TextStyle(color: Colors.red)),
            onTap: () async {
              Navigator.pop(ctx);
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  content: Text(ph(d, 'confirm_delete_drug', args: {'name': drug.name})),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ph(d, 'cancel'))),
                    FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(d, true), child: Text(ph(d, 'delete'))),
                  ],
                ),
              );
              if (ok == true) pharmacy.deleteDrug(drug.id);
            },
          ),
        ]),
      ),
    );
  }

  IconData _formIcon(String type) => switch (type) {
        'Tablet' => Icons.adjust,
        'Capsule' => Icons.medication,
        'Syrup' || 'Suspension' => Icons.local_drink,
        'Injection' => Icons.vaccines,
        'Cream' || 'Ointment' => Icons.opacity,
        'Drops' => Icons.water_drop,
        _ => Icons.medication_liquid,
      };
}

// ---------------------------------------------------------------------------- prescriptions

/// Prescriptions doctors sent to the pharmacy, waiting to be dispensed.
class PendingRequestsTab extends StatelessWidget {
  /// Called after a prescription is sent to the sales cart.
  final VoidCallback? onSentToPos;
  const PendingRequestsTab({super.key, this.onSentToPos});

  @override
  Widget build(BuildContext context) {
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    final pharmacy = context.watch<PharmacyProvider>();
    final pending = pharmacy.pendingPrescriptions;

    if (pending.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.mark_email_read_outlined, size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 12),
          Text(ph(context, 'no_pending_rx'), style: TextStyle(color: Colors.grey.shade600)),
        ]),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: pending.length,
      itemBuilder: (context, index) {
        final p = pending[index];
        return Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(p.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${p.drugs.map((d) => d.name).join('، ')}\n${DateFormat('yyyy-MM-dd HH:mm').format(p.date)}'),
            isThreeLine: true,
            trailing: FilledButton(
              onPressed: canEdit ? () => _process(context, pharmacy, p) : null,
              child: Text(ph(context, 'dispense')),
            ),
          ),
        );
      },
    );
  }

  void _process(BuildContext context, PharmacyProvider pharmacy, Prescription p) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.patientName),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ...p.drugs.map((d) => ListTile(dense: true, title: Text(d.name), subtitle: Text(d.instructions))),
            if (p.notes.isNotEmpty) ...[
              const Divider(),
              Text('${ph(ctx, 'notes')}: ${p.notes}', style: const TextStyle(fontSize: 12)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.point_of_sale),
            onPressed: () {
              pharmacy.startProcessingPrescription(p);
              Navigator.pop(ctx);
              onSentToPos?.call();
            },
            label: Text(ph(ctx, 'send_to_sale')),
          ),
        ],
      ),
    );
  }
}

