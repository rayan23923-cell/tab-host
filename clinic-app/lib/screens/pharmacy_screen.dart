import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../providers/pharmacy_provider.dart';
import 'pharmacy/drug_detail_screen.dart';
import 'pharmacy/drug_form_sheet.dart';
import 'pharmacy/drug_picker.dart';
import 'pharmacy/pharmacy_home_tab.dart';
import 'pharmacy/pharmacy_reports_tab.dart';
import 'pharmacy/pharmacy_scanner.dart';
import 'pharmacy/pharmacy_settings_screen.dart';
import 'pharmacy/ph_strings.dart';
import 'pharmacy/receiving_tab.dart';
import '../services/pharmacy_scan_parser.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/pharmacy_drug.dart';
import '../models/pharmacy_supplier.dart';
import '../models/pharmacy_transaction.dart';
import '../models/prescription.dart';
import '../models/cost.dart';
import '../services/clinic_system_api_service.dart';
import '../providers/cost_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'printer_screen.dart';
import '../utils/pdf_utils.dart';
import '../widgets/health_beauty_loading.dart';

/// Resolves a `PharmacyDrug.imagePath` — a clinic-system URL once uploaded, or still a local
/// device path for a drug whose image hasn't synced yet — into an `ImageProvider`, or null if
/// there's nothing to show. Mirrors `_patientFileImage` in patient_details_screen.dart.
ImageProvider? _drugImageProvider(String? path) {
  if (path == null) return null;
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return NetworkImage(api.absoluteFileUrl(path), headers: api.fileAuthHeaders);
  }
  final file = File(path);
  return file.existsSync() ? FileImage(file) : null;
}

/// Same resolution as [_drugImageProvider], as a full `Image` widget for spots that use
/// `Image.file` directly rather than a `DecorationImage`/`backgroundImage`.
Widget? _drugImageWidget(String? path, {double? width, double? height, BoxFit? fit}) {
  final provider = _drugImageProvider(path);
  if (provider == null) return null;
  return Image(image: provider, width: width, height: height, fit: fit);
}

class PharmacyScreen extends StatefulWidget {
  const PharmacyScreen({super.key});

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

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final l10n = context.watch<L10nProvider>();
    final pharmacy = context.watch<PharmacyProvider>();

    if (pharmacy.isLoading && pharmacy.drugs.isEmpty) {
      return const HealthBeautyLoading();
    }

    bool any(List<String> perms) => perms.any(permissions.canAccess);

    // Five tabs. The old per-list tabs (categories, forms, boxes, suppliers, labels) live under
    // the settings button; pending prescriptions open from the sales tab; alerts are on Home.
    final allTabs = <({String id, String title, IconData icon, bool allowed, Widget widget})>[
      (
        id: 'home',
        title: ph(context, 'tab_home'),
        icon: Icons.space_dashboard,
        allowed: any(['pharmacy_tabs_alerts', 'pharmacy_tabs_inventory']),
        widget: PharmacyHomeTab(onOpenSales: () => _goTo('sales')),
      ),
      (id: 'sales', title: ph(context, 'tab_sales'), icon: Icons.point_of_sale, allowed: any(['pharmacy_tabs_sales', 'pharmacy_tabs_pending']), widget: const SalesTab()),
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
        appBar: AppBar(title: Text(l10n.translate('pharmacy_management'))),
        body: Center(child: Text(l10n.translate('access_denied'))),
      );
    }

    final ids = availableTabs.map((t) => t.id).toList();
    if (_tabController == null || _tabController!.length != ids.length) {
      _tabController?.dispose();
      _tabController = TabController(length: ids.length, vsync: this);
    }
    _tabIds = ids;

    final hasSettings = any(['pharmacy_tabs_drug_cats', 'pharmacy_tabs_form_cats', 'pharmacy_tabs_boxes', 'pharmacy_tabs_suppliers', 'pharmacy_tabs_label']);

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
                              const SizedBox(width: 8),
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
                Tooltip(
                  message: '${ph(context, 'pending_sync')}: ${pharmacy.pendingSyncCount}',
                  child: IconButton(
                    icon: Badge(label: Text('${pharmacy.pendingSyncCount}'), child: const Icon(Icons.cloud_upload, color: Colors.white)),
                    onPressed: () => pharmacy.flushOutbox(),
                  ),
                ),
              if (hasSettings)
                IconButton(
                  tooltip: ph(context, 'settings'),
                  icon: const Icon(Icons.settings, color: Colors.white),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PharmacySettingsScreen())),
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

class InventoryTab extends StatefulWidget {
  const InventoryTab({super.key});

  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends State<InventoryTab> with AutomaticKeepAliveClientMixin {
  String _selectedDrugCategory = 'All';
  String _selectedFormCategory = 'All';
  String _searchQuery = '';
  bool _inStockOnly = true;
  final TextEditingController _searchController = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required for AutomaticKeepAliveClientMixin
    final pharmacy = context.watch<PharmacyProvider>();
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();

    // Filter drugs based on category and search query
    var filteredDrugs = pharmacy.drugs.where((d) {
      final matchesDrugCat = _selectedDrugCategory == 'All' || d.category == _selectedDrugCategory;
      final matchesFormCat = _selectedFormCategory == 'All' || d.formCategory == _selectedFormCategory;
      final matchesSearch = drugMatches(d, _searchQuery);
      final matchesStock = !_inStockOnly || d.quantity > 0;
      return matchesDrugCat && matchesFormCat && matchesSearch && matchesStock;
    }).toList();

    // Sort by box (master list order) then by name
    filteredDrugs.sort((a, b) {
      final boxA = a.box ?? '';
      final boxB = b.box ?? '';

      if (boxA.isEmpty && boxB.isEmpty) return a.name.compareTo(b.name);
      if (boxA.isEmpty) return 1;
      if (boxB.isEmpty) return -1;

      final indexA = pharmacy.boxes.indexOf(boxA);
      final indexB = pharmacy.boxes.indexOf(boxB);

      if (indexA != -1 && indexB != -1) {
        if (indexA != indexB) return indexA.compareTo(indexB);
      } else {
        if (boxA != boxB) return boxA.compareTo(boxB);
      }

      return a.name.compareTo(b.name);
    });

    final drugCategories = ['All', ...pharmacy.drugCategories];
    final formCategories = ['All', ...pharmacy.formCategories];

    return Scaffold(
      body: Column(
        children: [
          // Horizontal Filters Row
          Container(
            height: 50,
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                )
              ],
            ),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                _buildFilterChips(
                  l10n.translate('drug_cats'),
                  drugCategories,
                  _selectedDrugCategory,
                  (val) => setState(() => _selectedDrugCategory = val!),
                  Colors.teal,
                ),
                const VerticalDivider(width: 24, indent: 8, endIndent: 8),
                _buildFilterChips(
                  l10n.translate('form_cats'),
                  formCategories,
                  _selectedFormCategory,
                  (val) => setState(() => _selectedFormCategory = val!),
                  Colors.blue,
                ),
                const VerticalDivider(width: 24, indent: 8, endIndent: 8),
                FilterChip(
                  label: Text(ph(context, 'in_stock_only'), style: const TextStyle(fontSize: 11)),
                  selected: _inStockOnly,
                  onSelected: (v) => setState(() => _inStockOnly = v),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          // Search Bar (WhatsApp Style)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(25),
              ),
              child: TextField(
                controller: _searchController,
                      onChanged: (value) {
                        setState(() {
                          _searchQuery = value;
                        });
                      },
                      decoration: InputDecoration(
                        hintText: ph(context, 'search_drugs'),
                        prefixIcon: const Icon(Icons.search, color: Colors.grey),
                        suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, color: Colors.grey),
                              onPressed: () {
                                setState(() {
                                  _searchController.clear();
                                  _searchQuery = '';
                                });
                              },
                            )
                          : IconButton(
                              icon: const Icon(Icons.qr_code_scanner, color: Colors.teal),
                              onPressed: () async {
                                final scan = await scanOnce(context);
                                if (scan == null || !context.mounted) return;
                                final drug = await pharmacy.findDrugByCodes(scan.lookupCodes);
                                if (!context.mounted) return;
                                if (drug != null) {
                                  Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drug.id)));
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'unknown_barcode', args: {'code': scan.code}))));
                                }
                              },
                            ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
              ),
            ),
          ),
                // Drug List
          Expanded(
            child: filteredDrugs.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey[400]),
                              const SizedBox(height: 16),
                              Text(
                                _searchQuery.isEmpty
                                  ? l10n.translate('ph_no_drugs_cat')
                                  : l10n.translate('ph_no_drugs_match').replaceFirst('{query}', _searchQuery),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey[600], fontSize: 16),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: filteredDrugs.length,
                          itemBuilder: (context, index) {
                            final drug = filteredDrugs[index];
                            final bool isLow = drug.isLowStock;

                            return Card(
                              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: ListTile(
                                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DrugDetailScreen(drugId: drug.id))),
                                leading: CircleAvatar(
                                  backgroundColor: Colors.blue[50],
                                  backgroundImage: _drugImageProvider(drug.imagePath),
                                  child: _drugImageProvider(drug.imagePath) == null
                                      ? Icon(_getCategoryIcon(drug.formCategory), color: Colors.blue)
                                      : null,
                                ),
                                title: Row(
                                  children: [
                                    Expanded(child: Text(drug.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                                    if (drug.code != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(4)),
                                        child: Text(drug.code!, style: TextStyle(fontSize: 10, color: Colors.grey[700], fontWeight: FontWeight.bold)),
                                      ),
                                  ],
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${ph(context, 'stock')}: ${phStockText(context, drug.quantity, drug.unitsPerPack, unitName: drug.unitName)} | ${ph(context, 'nearest_expiry')}: ${phDate(drug.expirationDate)}',
                                      style: TextStyle(color: drug.expirationDate == null ? null : expiryColor(drug.expirationDate!.difference(DateTime.now()).inDays)),
                                    ),
                                    if (drug.genericName != null && drug.genericName!.isNotEmpty)
                                      Text(drug.genericName!, style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                                    if (drug.strength != null)
                                      Text('${l10n.translate('ph_strength')} ${drug.strength}', style: const TextStyle(color: Colors.indigo, fontWeight: FontWeight.bold, fontSize: 12)),
                                    Text('${l10n.translate('ph_batch')} ${drug.batchNumber ?? "N/A"} | ${l10n.translate('ph_mfr')} ${drug.manufacturer ?? "N/A"}', style: const TextStyle(fontSize: 11)),
                                    Text('${drug.category} | ${drug.formCategory}', style: TextStyle(fontSize: 12, color: Colors.grey[600], fontWeight: FontWeight.bold)),
                                    if (drug.usageAr != null && drug.usageAr!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4.0),
                                        child: Text(
                                          drug.usageAr!,
                                          style: const TextStyle(fontSize: 11, color: Colors.teal, fontWeight: FontWeight.w500),
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 1,
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(phMoney(context, drug.sellingPrice), style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                                        if (drug.soldByUnit)
                                          Text('${phMoney(context, drug.effectiveUnitPrice)} / ${drug.unitName?.isNotEmpty == true ? drug.unitName : ph(context, 'unit')}', style: const TextStyle(fontSize: 10, color: Colors.green)),
                                        if (isLow && drug.quantity > 0) Text(ph(context, 'low_stock_title'), style: const TextStyle(color: Colors.red, fontSize: 10, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                    PopupMenuButton<String>(
                                      enabled: permissions.canModifyData,
                                      onSelected: (value) {
                                        if (value == 'edit') {
                                          _editDrug(context, pharmacy, drug);
                                        } else if (value == 'delete') {
                                          _confirmDelete(context, pharmacy, drug);
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit, size: 18), SizedBox(width: 8), Text('Edit')])),
                                        const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red, size: 18), SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red))])),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
          ),
        ],
      ),
    floatingActionButton: Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (permissions.canModifyData) ...[
          FloatingActionButton(
            heroTag: 'manual_add',
            onPressed: () => _addNewDrug(context, pharmacy),
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
            tooltip: l10n.translate('ph_add_manual'),
            child: const Icon(Icons.add),
          ),
        ],
      ],
    ),
    );
  }

  Widget _buildFilterChips(String label, List<String> items, String selectedValue, Function(String?) onSelected, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: TextStyle(fontWeight: FontWeight.bold, color: color.withOpacity(0.8), fontSize: 12)),
        const SizedBox(width: 8),
        ...items.map((item) {
          final isSelected = selectedValue == item;
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(item == 'All' ? 'All' : item, style: TextStyle(fontSize: 11, color: isSelected ? Colors.white : Colors.black87)),
              selected: isSelected,
              onSelected: (selected) => onSelected(selected ? item : null),
              selectedColor: color,
              backgroundColor: color.withOpacity(0.05),
              checkmarkColor: Colors.white,
              padding: EdgeInsets.zero,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          );
        }),
      ],
    );
  }
}


void _manageCategories(BuildContext context, PharmacyProvider pharmacy) {
  showModalBottomSheet(
    context: context,
    builder: (context) => DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Manage Categories'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Drug Categories'),
              Tab(text: 'Form Categories'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            DrugCategoryManagementTab(pharmacy: pharmacy),
            FormCategoryManagementTab(pharmacy: pharmacy),
          ],
        ),
      ),
    ),
  );
}




void _confirmDelete(BuildContext context, PharmacyProvider pharmacy, PharmacyDrug drug) {
  final l10n = Provider.of<L10nProvider>(context, listen: false);
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.translate('delete_drug')),
      content: Text('Are you sure you want to delete ${drug.name}?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
          onPressed: () {
            pharmacy.deleteDrug(drug.id);
            Navigator.pop(context);
          },
          child: const Text('Delete'),
        ),
      ],
    ),
  );
}

void _editDrug(BuildContext context, PharmacyProvider pharmacy, PharmacyDrug drug) {
  showDrugForm(context, drug: drug);
}

void _addNewDrug(BuildContext context, PharmacyProvider pharmacy) {
  showDrugForm(context);
}

  IconData _getCategoryIcon(String type) {
    switch (type) {
      case 'Tablet': return Icons.adjust;
      case 'Capsule': return Icons.medication;
      case 'Syrup': return Icons.water_drop;
      case 'Injection': return Icons.vaccines;
      case 'Cream':
      case 'Ointment': return Icons.opacity;
      case 'Drops': return Icons.blur_on;
      default: return Icons.medication_liquid;
  }
}

class DrugCategoryManagementTab extends StatefulWidget {
  final PharmacyProvider? pharmacy;
  final bool isStandalone;
  const DrugCategoryManagementTab({super.key, this.pharmacy, this.isStandalone = false});

  @override
  State<DrugCategoryManagementTab> createState() => _DrugCategoryManagementTabState();
}

class _DrugCategoryManagementTabState extends State<DrugCategoryManagementTab> {
  final TextEditingController _addController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final pharmacy = widget.pharmacy ?? context.watch<PharmacyProvider>();
    final permissions = context.watch<PermissionProvider>();
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addController,
                  decoration: InputDecoration(
                    hintText: 'e.g. Antibiotic, Analgesic',
                    labelText: 'New Drug Category',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    prefixIcon: const Icon(Icons.add_box_outlined),
                  ),
                  onSubmitted: (val) => _addCategory(pharmacy),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: context.read<PermissionProvider>().canModifyData ? () => _addCategory(pharmacy) : null,
                icon: const Icon(Icons.add),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.teal,
                  padding: const EdgeInsets.all(16),
                ),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: ListView.builder(
            itemCount: pharmacy.drugCategories.length,
            itemBuilder: (context, index) {
              final cat = pharmacy.drugCategories[index];
              return Column(
                children: [
                  ListTile(
                    visualDensity: VisualDensity.compact,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: CircleAvatar(
                      backgroundColor: Colors.teal[50],
                      child: const Icon(Icons.label, color: Colors.teal, size: 20),
                    ),
                    title: Text(cat, style: const TextStyle(fontWeight: FontWeight.w500)),
                    trailing: PopupMenuButton<String>(
                      enabled: permissions.canModifyData,
                      onSelected: (value) {
                        if (value == 'edit') {
                          _editDrugCategory(context, pharmacy, cat);
                        } else if (value == 'delete') {
                          _confirmDeleteDrugCategory(context, pharmacy, cat);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [Icon(Icons.edit, color: Colors.grey), SizedBox(width: 8), Text('Edit')],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [Icon(Icons.delete, color: Colors.red), SizedBox(width: 8), Text('Delete')],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                ],
              );
            },
          ),
        ),
      ],
    );

    if (widget.isStandalone) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Manage Drug Categories', style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.teal,
          foregroundColor: Colors.white,
        ),
        body: content,
      );
    }
    return content;
  }

  void _addCategory(PharmacyProvider pharmacy) {
    if (_addController.text.isNotEmpty) {
      pharmacy.addDrugCategory(_addController.text);
      _addController.clear();
      FocusScope.of(context).unfocus();
    }
  }

  void _editDrugCategory(BuildContext context, PharmacyProvider pharmacy, String oldName) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final controller = TextEditingController(text: oldName);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('edit_category')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: l10n.translate('ph_drug_cat_label')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty && controller.text != oldName) {
                pharmacy.updateDrugCategory(oldName, controller.text);
                Navigator.pop(context);
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteDrugCategory(BuildContext context, PharmacyProvider pharmacy, String cat) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('delete_category_title')),
        content: Text(l10n.translate('confirm_delete_category').replaceFirst('{name}', cat)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
              pharmacy.deleteDrugCategory(cat);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class FormCategoryManagementTab extends StatefulWidget {
  final PharmacyProvider? pharmacy;
  final bool isStandalone;
  const FormCategoryManagementTab({super.key, this.pharmacy, this.isStandalone = false});

  @override
  State<FormCategoryManagementTab> createState() => _FormCategoryManagementTabState();
}

class _FormCategoryManagementTabState extends State<FormCategoryManagementTab> {
  final TextEditingController _addController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final pharmacy = widget.pharmacy ?? context.watch<PharmacyProvider>();
    final permissions = context.watch<PermissionProvider>();
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addController,
                  decoration: InputDecoration(
                    hintText: 'e.g. Tablet, Syrup',
                    labelText: 'New Form Category',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    prefixIcon: const Icon(Icons.add_box_outlined),
                  ),
                  onSubmitted: (val) => _addCategory(pharmacy),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: context.read<PermissionProvider>().canModifyData ? () => _addCategory(pharmacy) : null,
                icon: const Icon(Icons.add),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.blue,
                  padding: const EdgeInsets.all(16),
                ),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: ListView.builder(
            itemCount: pharmacy.formCategories.length,
            itemBuilder: (context, index) {
              final cat = pharmacy.formCategories[index];
              return Column(
                children: [
                  ListTile(
                    visualDensity: VisualDensity.compact,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: CircleAvatar(
                      backgroundColor: Colors.blue[50],
                      child: const Icon(Icons.medication, color: Colors.blue, size: 20),
                    ),
                    title: Text(cat, style: const TextStyle(fontWeight: FontWeight.w500)),
                    trailing: PopupMenuButton<String>(
                      enabled: permissions.canModifyData,
                      onSelected: (value) {
                        if (value == 'edit') {
                          _editFormCategory(context, pharmacy, cat);
                        } else if (value == 'delete') {
                          _confirmDeleteFormCategory(context, pharmacy, cat);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [Icon(Icons.edit, color: Colors.grey), SizedBox(width: 8), Text('Edit')],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [Icon(Icons.delete, color: Colors.red), SizedBox(width: 8), Text('Delete')],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                ],
              );
            },
          ),
        ),
      ],
    );

    if (widget.isStandalone) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Manage Form Categories', style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.blue,
          foregroundColor: Colors.white,
        ),
        body: content,
      );
    }
    return content;
  }

  void _addCategory(PharmacyProvider pharmacy) {
    if (_addController.text.isNotEmpty) {
      pharmacy.addFormCategory(_addController.text);
      _addController.clear();
      FocusScope.of(context).unfocus();
    }
  }

  void _editFormCategory(BuildContext context, PharmacyProvider pharmacy, String oldName) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final controller = TextEditingController(text: oldName);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('edit_category')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: l10n.translate('ph_form_cat_label')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty && controller.text != oldName) {
                pharmacy.updateFormCategory(oldName, controller.text);
                Navigator.pop(context);
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteFormCategory(BuildContext context, PharmacyProvider pharmacy, String cat) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('delete_category_title')),
        content: Text(l10n.translate('confirm_delete_category').replaceFirst('{name}', cat)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
              pharmacy.deleteFormCategory(cat);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}


class PendingRequestsTab extends StatefulWidget {
  /// Called after a prescription is sent to the sales cart.
  final VoidCallback? onSentToPos;
  const PendingRequestsTab({super.key, this.onSentToPos});

  @override
  State<PendingRequestsTab> createState() => _PendingRequestsTabState();
}

class _PendingRequestsTabState extends State<PendingRequestsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final permissions = context.watch<PermissionProvider>();
    final pharmacy = context.watch<PharmacyProvider>();
    final pending = pharmacy.pendingPrescriptions;

    if (pending.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.mark_email_read_outlined, size: 64, color: Colors.grey[300]),
            const SizedBox(height: 16),
            Text(Provider.of<L10nProvider>(context).translate('ph_no_pending_req'), style: TextStyle(color: Colors.grey[500])),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: pending.length,
      itemBuilder: (context, index) {
        final prescription = pending[index];
        return Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(prescription.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${Provider.of<L10nProvider>(context).translate('prescription')} • ${DateFormat('MMM d, h:mm a').format(prescription.date)}'),
            trailing: ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _processPrescription(context, pharmacy, prescription) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
              ),
              child: Text(Provider.of<L10nProvider>(context).translate('ph_process')),
            ),
          ),
        );
      },
    );
  }

  void _processPrescription(BuildContext context, PharmacyProvider pharmacy, Prescription prescription) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${Provider.of<L10nProvider>(context).translate('ph_process')}: ${prescription.patientName}'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...prescription.drugs.map((drug) => ListTile(
                title: Text(drug.name),
                subtitle: Text(drug.instructions),
                dense: true,
              )),
              if (prescription.notes.isNotEmpty) ...[
                const Divider(),
                Text('${Provider.of<L10nProvider>(context).translate('notes')}: ${prescription.notes}', style: const TextStyle(fontSize: 12)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('desc_close'))),
          ElevatedButton(
            onPressed: () {
              pharmacy.startProcessingPrescription(prescription);
              Navigator.pop(context);
              widget.onSentToPos?.call();
            },
            child: Text(Provider.of<L10nProvider>(context).translate('ph_send_to_pos')),
          ),
        ],
      ),
    );
  }
}

class SalesTab extends StatefulWidget {
  const SalesTab({super.key});

  @override
  State<SalesTab> createState() => _SalesTabState();
}

class _SalesTabState extends State<SalesTab> with AutomaticKeepAliveClientMixin {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
// Cart is now managed by PharmacyProvider sessions


  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Adds [packs] packs of [drug] to the cart (stock and cart quantities are in units).
  /// Returns false when there isn't enough stock.
  bool _addToCart(PharmacyDrug drug, int packs, PharmacyProvider pharmacy, {int units = 0}) {
    final add = packs * drug.unitsPerPack + units;
    final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
    final i = cart.indexWhere((item) => item.drugId == drug.id);
    final already = i == -1 ? 0 : cart[i].quantity;
    final messenger = ScaffoldMessenger.of(context);
    if (already + add > drug.quantity) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text('${ph(context, 'not_enough_stock')}: ${drug.name} (${phStockText(context, drug.quantity, drug.unitsPerPack, unitName: drug.unitName)})'),
        ));
      return false;
    }
    final qty = already + add;
    final price = drug.effectiveUnitPrice;
    final item = TransactionItem(drugId: drug.id, drugName: drug.name, quantity: qty, pricePerUnit: price, subtotal: qty * price);
    if (i == -1) {
      cart.add(item);
    } else {
      cart[i] = item;
    }
    pharmacy.updateCurrentSessionCart(cart);
    final days = drug.expirationDate?.difference(DateTime.now()).inDays;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 2),
        backgroundColor: days != null && days <= 30 ? Colors.orange.shade800 : null,
        content: Text(days != null && days <= 30
            ? '${ph(context, 'scanned_added', args: {'name': drug.name})} · ${ph(context, 'expiring_warning', args: {'n': days})}'
            : ph(context, 'scanned_added', args: {'name': drug.name})),
      ));
    return true;
  }

  Future<void> _openContinuousScan(PharmacyProvider pharmacy) async {
    String? unknown;
    await Navigator.of(context).push<PharmacyScan>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PharmacyScannerPage(
        title: ph(context, 'continuous_scan'),
        onScan: (scan) async {
          final drug = await pharmacy.findDrugByCodes(scan.lookupCodes);
          if (drug == null) {
            unknown = scan.code;
            return false;
          }
          _addToCart(drug, 1, pharmacy);
          return true;
        },
      ),
    ));
    if (unknown != null && mounted) {
      _showFilteredDrugBrowser(context, pharmacy, scannedBarcode: unknown);
    }
  }

  void _openPendingPrescriptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.7,
        child: Column(children: [
          ListTile(title: Text(ph(ctx, 'pending_rx'), style: const TextStyle(fontWeight: FontWeight.bold))),
          Expanded(child: PendingRequestsTab(onSentToPos: () => Navigator.of(ctx).maybePop())),
        ]),
      ),
    );
  }

  void _processCheckout(BuildContext context, PharmacyProvider pharmacy) {
    final session = pharmacy.currentSession;
    final gross = session.cart.fold(0.0, (sum, item) => sum + item.subtotal);
    final discountController = TextEditingController();
    String payment = 'cash';
    bool busy = false;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) {
          final discount = (double.tryParse(discountController.text.trim()) ?? 0).clamp(0, gross).toDouble();
          final total = gross - discount;
          return AlertDialog(
            title: Text(ph(dialogContext, 'confirm_sale')),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${context.read<L10nProvider>().translate('patient')}: ${session.patientName}'),
                const SizedBox(height: 8),
                ...session.cart.map((item) {
                  final drug = pharmacy.drugs.where((d) => d.id == item.drugId).firstOrNull;
                  return Row(children: [
                    Expanded(child: Text(item.drugName, overflow: TextOverflow.ellipsis)),
                    Text(phStockText(dialogContext, item.quantity, drug?.unitsPerPack ?? 1, unitName: drug?.unitName), style: const TextStyle(fontSize: 12)),
                    const SizedBox(width: 8),
                    Text(phMoney(dialogContext, item.subtotal)),
                  ]);
                }),
                const Divider(),
                TextField(
                  controller: discountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: ph(dialogContext, 'discount'), isDense: true, border: const OutlineInputBorder()),
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  for (final m in ['cash', 'card', 'credit'])
                    ChoiceChip(label: Text(ph(dialogContext, 'pay_$m')), selected: payment == m, onSelected: (_) => setLocal(() => payment = m)),
                ]),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(ph(dialogContext, 'total'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  Text(phMoney(dialogContext, total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: Colors.teal)),
                ]),
              ]),
            ),
            actions: [
              TextButton(onPressed: busy ? null : () => Navigator.pop(dialogContext), child: Text(ph(dialogContext, 'cancel'))),
              FilledButton.icon(
                icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: Text(ph(dialogContext, 'confirm_sale')),
                onPressed: busy
                    ? null
                    : () async {
                        setLocal(() => busy = true);
                        final messenger = ScaffoldMessenger.of(context);
                        final queuedBefore = pharmacy.pendingSyncCount;
                        try {
                          final tx = await pharmacy.sell(
                            session.cart,
                            discount: discount,
                            paymentMethod: payment,
                            customerName: session.patientName,
                            patientId: session.originalPrescription?.patientId,
                            prescriptionId: session.originalPrescription?.id,
                          );
                          if (!context.mounted) return;
                          // Departmental finance keeps its own record of pharmacy income.
                          final cost = Cost(
                            id: '${tx.id}_pharmacy',
                            patientId: session.originalPrescription?.patientId ?? 'pharmacy_sale',
                            serviceName: 'Pharmacy: Sale for ${session.patientName}',
                            totalAmount: tx.totalAmount,
                            paidAmount: payment == 'credit' ? 0 : tx.totalAmount,
                            date: DateTime.now(),
                            department: 'Pharmacy',
                          );
                          context.read<CostProvider>().addCost(cost);
                          pharmacy.removeSession(pharmacy.currentSessionIndex);
                          Navigator.pop(dialogContext);
                          final queued = pharmacy.pendingSyncCount > queuedBefore;
                          messenger.showSnackBar(SnackBar(
                            backgroundColor: queued ? Colors.orange.shade800 : Colors.green.shade700,
                            content: Text(ph(context, queued ? 'sale_queued' : 'sale_done')),
                            action: SnackBarAction(
                              label: ph(context, 'print_receipt'),
                              textColor: Colors.white,
                              onPressed: () {
                                final details = session.cart.map((item) => {'name': item.drugName, 'qty': 'x${item.quantity}'}).toList();
                                _printAccountantReceipt(context, cost, session.patientName, details);
                              },
                            ),
                          ));
                        } on ClinicSystemApiException catch (e) {
                          setLocal(() => busy = false);
                          messenger.showSnackBar(SnackBar(
                            backgroundColor: Colors.red.shade700,
                            content: Text(e.code == 'PHARMACY_INSUFFICIENT_STOCK' ? '${ph(context, 'not_enough_stock')}: ${e.message}' : e.message),
                          ));
                          pharmacy.syncDrugsRemote();
                        } catch (e) {
                          setLocal(() => busy = false);
                          messenger.showSnackBar(SnackBar(backgroundColor: Colors.red.shade700, content: Text('$e')));
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _printAccountantReceipt(BuildContext context, Cost cost, String patientName, List<Map<String, String>> details) async {
    final l10n = context.read<L10nProvider>();
    final costProvider = context.read<CostProvider>();
    final currency = costProvider.currency;

    // Show dialog to Choose Format
    final format = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.isArabic ? 'اختر تنسيق الطباعة' : 'Choose Print Format'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.receipt_long),
              title: Text(l10n.isArabic ? 'وصل حراري' : 'Thermal Ticket'),
              onTap: () => Navigator.pop(context, 'Thermal'),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf),
              title: Text(l10n.isArabic ? 'تقرير A4/A5' : 'A4/A5 Report'),
              onTap: () => Navigator.pop(context, 'A4'),
            ),
          ],
        ),
      ),
    );

    if (format == null) return;

    final pdf = await PdfUtils.buildAccountantReceipt(
      patientName: patientName,
      serviceName: cost.serviceName,
      totalAmount: cost.totalAmount,
      paidAmount: cost.paidAmount,
      date: cost.date,
      currency: currency,
      isArabic: l10n.isArabic,
      details: details,
      isA4: format == 'A4',
    );

    await Printing.layoutPdf(onLayout: (PdfPageFormat f) async => pdf.save());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final permissions = context.watch<PermissionProvider>();
    final pharmacy = context.watch<PharmacyProvider>();
    final currentSession = pharmacy.currentSession;
    final cart = currentSession.cart;

    // Calculate total price
    double total = cart.fold(0, (sum, item) => sum + item.subtotal);

    return Scaffold(
      body: Column(
        children: [
          // Horizontal Session Tabs
          Container(
            height: 60,
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, 2))],
            ),
            child: Row(
              children: [
                Expanded(
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    itemCount: pharmacy.activeSessions.length,
                    itemBuilder: (context, index) {
                      final session = pharmacy.activeSessions[index];
                      final isSelected = pharmacy.currentSessionIndex == index;
                      final sessionTotal = session.cart.fold(0.0, (sum, item) => sum + item.subtotal);

                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                session.originalPrescription != null ? Icons.person : Icons.shopping_basket,
                                size: 16,
                                color: isSelected ? Colors.white : Colors.teal,
                              ),
                              const SizedBox(width: 6),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    session.patientName,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: isSelected ? Colors.white : Colors.black87,
                                    ),
                                  ),
                                  Text(
                                    '${session.cart.length} items | \$${sessionTotal.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isSelected ? Colors.white70 : Colors.grey[600],
                                    ),
                                  ),
                                ],
                              ),
                              if (pharmacy.activeSessions.length > 1) ...[
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: permissions.canModifyData ? () => pharmacy.removeSession(index) : null,
                                  child: Icon(
                                    Icons.close,
                                    size: 14,
                                    color: isSelected ? Colors.white : Colors.grey,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          selected: isSelected,
                          selectedColor: Colors.teal,
                          backgroundColor: Colors.grey[100],
                          onSelected: (selected) => pharmacy.switchSession(index),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      );
                    },
                  ),
                ),
                if (permissions.canModifyData)
                  IconButton(
                    icon: const Icon(Icons.add_circle, color: Colors.teal),
                    onPressed: () => pharmacy.createSession(patientName: 'Walk-in Patient'),
                    tooltip: 'New walk-in',
                  ),
              ],
            ),
          ),
          // POS Content Area
          Expanded(
            child: Column(
              children: [
                // Top Controls Container
          Container(
                  padding: const EdgeInsets.all(12.0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, 2))],
                  ),
                  child: Column(
                    children: [
                      // Search Bar
                      TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: context.watch<L10nProvider>().translate('ph_search_drugs_hint'),
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          fillColor: Colors.grey[100],
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                }
                              )
                            : null,
                        ),
                        onChanged: (val) => setState(() => _searchQuery = val),
                      ),
                      const SizedBox(height: 12),
                      // Control Row
                      Row(
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => _openContinuousScan(pharmacy),
                            icon: const Icon(Icons.qr_code_scanner),
                            label: Text(ph(context, 'continuous_scan')),
                          ),
                          const SizedBox(width: 8),
                          if (pharmacy.pendingPrescriptions.isNotEmpty)
                            ActionChip(
                              avatar: const Icon(Icons.assignment, size: 18, color: Colors.blue),
                              label: Text('${pharmacy.pendingPrescriptions.length}'),
                              tooltip: ph(context, 'pending_rx'),
                              onPressed: () => _openPendingPrescriptions(context),
                            ),
                          const Spacer(),
                          // Actions
                          TextButton.icon(
                            onPressed: () => _showFilteredDrugBrowser(context, pharmacy),
                            icon: const Icon(Icons.list_alt, size: 20),
                            label: Text(context.watch<L10nProvider>().translate('ph_browse_drugs')),
                            style: TextButton.styleFrom(foregroundColor: Colors.blue),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.print, color: Colors.grey),
                            tooltip: context.watch<L10nProvider>().translate('settings'),
                            onPressed: () {
                               Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterScreen()));
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Cart List
                Expanded(
                  child: cart.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.shopping_cart_outlined, size: 64, color: Colors.grey[200]),
                              const SizedBox(height: 16),
                              Text(
                                context.watch<L10nProvider>().translate('ph_empty_cart').replaceFirst('{name}', currentSession.patientName),
                                style: TextStyle(color: Colors.grey[500], fontSize: 16)
                              ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 8.0),
                                  child: Text(context.watch<L10nProvider>().translate('ph_scan_search_hint'), style: TextStyle(fontSize: 12, color: Colors.grey[400])),
                                ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: cart.length,
                        separatorBuilder: (ctx, i) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = cart[index];
                          final cartDrug = pharmacy.drugs.where((d) => d.id == item.drugId).firstOrNull;
                          return InkWell(
                            onTap: permissions.canModifyData ? () => _editCartItem(context, index, item, pharmacy) : null,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 20,
                                    backgroundColor: Colors.teal.shade50,
                                    child: Text('${cartDrug != null && cartDrug.unitsPerPack > 1 && item.quantity % cartDrug.unitsPerPack == 0 ? item.quantity ~/ cartDrug.unitsPerPack : item.quantity}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal)),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(item.drugName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        Text(
                                          '${phStockText(context, item.quantity, cartDrug?.unitsPerPack ?? 1, unitName: cartDrug?.unitName)} · ${phMoney(context, cartDrug?.sellingPrice ?? item.pricePerUnit)} / ${ph(context, 'pack')}',
                                          style: TextStyle(color: Colors.grey[600], fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(phMoney(context, item.subtotal), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.teal)),
                                      const Icon(Icons.edit, size: 14, color: Colors.grey),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                ),

                // Checkout Bar
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [BoxShadow(blurRadius: 10, color: Colors.black.withOpacity(0.1), offset: const Offset(0, -2))],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(context.watch<L10nProvider>().translate('ph_total'), style: const TextStyle(color: Colors.grey, fontSize: 14)),
                          Text(phMoney(context, total), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.teal)),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: (cart.isEmpty || !permissions.canModifyData) ? null : () => _processCheckout(context, pharmacy),
                        icon: const Icon(Icons.check_circle_outline),
                        label: Text(context.watch<L10nProvider>().translate('ph_checkout'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
                          backgroundColor: Colors.teal,
                          foregroundColor: Colors.white,
                          elevation: 4,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }


  void _editCartItem(BuildContext context, int index, TransactionItem item, PharmacyProvider pharmacy) {
    final drug = pharmacy.drugs.where((d) => d.id == item.drugId).firstOrNull;
    final upp = drug?.unitsPerPack ?? 1;
    final packs = TextEditingController(text: '${item.quantity ~/ upp}');
    final units = TextEditingController(text: '${item.quantity % upp}');
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.drugName),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (drug != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('${ph(dialogContext, 'stock')}: ${phStockText(dialogContext, drug.quantity, upp, unitName: drug.unitName)}'),
            ),
          Row(children: [
            Expanded(
              child: TextField(
                controller: packs,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: ph(dialogContext, 'packs_qty'), border: const OutlineInputBorder()),
              ),
            ),
            if (upp > 1) ...[
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: units,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: drug?.unitName?.isNotEmpty == true ? drug!.unitName : ph(dialogContext, 'unit'), border: const OutlineInputBorder()),
                ),
              ),
            ],
          ]),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              final cart = List<TransactionItem>.from(pharmacy.currentSession.cart)..removeAt(index);
              pharmacy.updateCurrentSessionCart(cart);
              Navigator.pop(dialogContext);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(ph(dialogContext, 'remove')),
          ),
          FilledButton(
            onPressed: () {
              final newQty = (int.tryParse(packs.text.trim()) ?? 0) * upp + (upp > 1 ? (int.tryParse(units.text.trim()) ?? 0) : 0);
              if (newQty <= 0) return;
              if (drug != null && newQty > drug.quantity) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.red.shade700, content: Text(ph(context, 'not_enough_stock'))));
                return;
              }
              final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
              cart[index] = TransactionItem(
                drugId: item.drugId,
                drugName: item.drugName,
                quantity: newQty,
                pricePerUnit: item.pricePerUnit,
                subtotal: newQty * item.pricePerUnit,
              );
              pharmacy.updateCurrentSessionCart(cart);
              Navigator.pop(dialogContext);
            },
            child: Text(ph(dialogContext, 'save')),
          ),
        ],
      ),
    );
  }

  void _showFilteredDrugBrowser(
    BuildContext context,
    PharmacyProvider pharmacy, {
    String? scannedBarcode,
    String? highlightDrugId,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => _DrugBrowserModal(
        pharmacy: pharmacy,
        scannedBarcode: scannedBarcode,
        highlightDrugId: highlightDrugId,
        onDrugSelected: (drug, quantity) {
          _addToCart(drug, quantity, pharmacy);
          Navigator.pop(context);
        },
      ),
    );
  }
}


class _DrugBrowserModal extends StatefulWidget {
  final PharmacyProvider pharmacy;
  final String? scannedBarcode;
  final String? highlightDrugId;
  final Function(PharmacyDrug drug, int quantity) onDrugSelected;

  const _DrugBrowserModal({
    required this.pharmacy,
    this.scannedBarcode,
    this.highlightDrugId,
    required this.onDrugSelected,
  });

  @override
  State<_DrugBrowserModal> createState() => _DrugBrowserModalState();
}

class _DrugBrowserModalState extends State<_DrugBrowserModal> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategory;
  String? _selectedForm;
  String? _selectedBox;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<PharmacyDrug> get _filteredDrugs {
    var filtered = widget.pharmacy.drugs.toList();

    // Search filter
    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((d) =>
        d.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
        (d.barcode?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false)
      ).toList();
    }

    // Category filter
    if (_selectedCategory != null && _selectedCategory!.isNotEmpty) {
      filtered = filtered.where((d) => d.category == _selectedCategory).toList();
    }

    // Form filter
    if (_selectedForm != null && _selectedForm!.isNotEmpty) {
      filtered = filtered.where((d) => d.formCategory == _selectedForm).toList();
    }

    // Box filter
    if (_selectedBox != null && _selectedBox!.isNotEmpty) {
      filtered = filtered.where((d) => d.box == _selectedBox).toList();
    }

    // If barcode scanned, prioritize exact match
    if (widget.scannedBarcode != null) {
      filtered.sort((a, b) {
        if (a.barcode == widget.scannedBarcode) return -1;
        if (b.barcode == widget.scannedBarcode) return 1;
        return 0;
      });
    }

    return filtered;
  }

  Widget _buildSidebarHeader(BuildContext context, String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.teal),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarItem(BuildContext context, String label, bool isSelected, VoidCallback onTap) {
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      title: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      selected: isSelected,
      selectedTileColor: Colors.teal.withOpacity(0.1),
      selectedColor: Colors.teal[800],
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.pharmacy.drugCategories.toList();
    final forms = widget.pharmacy.formCategories.toList();
    final boxes = widget.pharmacy.boxes.toList();
    final l10n = context.watch<L10nProvider>();

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.medication, color: Colors.teal),
                        const SizedBox(width: 8),
                        Text(l10n.translate('ph_browse_drugs'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    if (widget.scannedBarcode != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade100,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.qr_code_scanner, size: 16, color: Colors.blue),
                            const SizedBox(width: 4),
                            Text(l10n.translate('ph_scanned_label').replaceFirst('{value}', widget.scannedBarcode!), style: const TextStyle(fontSize: 12, color: Colors.blue)),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    // Search bar
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: l10n.translate('ph_search_hint_browser'),
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        isDense: true,
                        suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      ),
                      onChanged: (val) => setState(() => _searchQuery = val),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Sidebar Filters
                    Container(
                      width: 200,
                      decoration: BoxDecoration(
                        color: Colors.grey[50],
                        border: Border(right: BorderSide(color: Colors.grey[200]!)),
                      ),
                      child: ListView(
                        children: [
                          if (_selectedCategory != null || _selectedForm != null || _selectedBox != null)
                            Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: TextButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _selectedCategory = null;
                                    _selectedForm = null;
                                    _selectedBox = null;
                                  });
                                },
                                icon: const Icon(Icons.clear_all, size: 16),
                                label: Text(l10n.translate('ph_clear')),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.red,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ),

                          _buildSidebarHeader(context, l10n.translate('category'), Icons.category),
                          _buildSidebarItem(context, 'All Categories', _selectedCategory == null, () => setState(() => _selectedCategory = null)),
                          ...categories.map((cat) => _buildSidebarItem(context, cat, _selectedCategory == cat, () => setState(() => _selectedCategory = cat))),

                          const Divider(),
                          _buildSidebarHeader(context, l10n.translate('ph_dosage_form'), Icons.medication_liquid),
                          _buildSidebarItem(context, 'All Forms', _selectedForm == null, () => setState(() => _selectedForm = null)),
                          ...forms.map((form) => _buildSidebarItem(context, form, _selectedForm == form, () => setState(() => _selectedForm = form))),

                          const Divider(),
                          _buildSidebarHeader(context, l10n.translate('boxes'), Icons.inbox),
                          _buildSidebarItem(context, 'All Boxes', _selectedBox == null, () => setState(() => _selectedBox = null)),
                          ...boxes.map((box) => _buildSidebarItem(context, box, _selectedBox == box, () => setState(() => _selectedBox = box))),
                        ],
                      ),
                    ),

                    // Main Content: Drug List
                    Expanded(
                      child: Column(
                        children: [
                          // Results count
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Text(
                                  l10n.translate('ph_drugs_found').replaceFirst('{count}', _filteredDrugs.length.toString()),
                                  style: TextStyle(color: Colors.grey[600], fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: _filteredDrugs.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.search_off, size: 48, color: Colors.grey[300]),
                                      const SizedBox(height: 16),
                                      Text(l10n.translate('ph_no_drugs_found'), style: TextStyle(color: Colors.grey[500])),
                                    ],
                                  ),
                                )
                              : ListView.builder(
                                  controller: scrollController,
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  itemCount: _filteredDrugs.length,
                                  itemBuilder: (context, index) {
                                    final drug = _filteredDrugs[index];
                                    final isHighlighted = drug.id == widget.highlightDrugId ||
                                                         drug.barcode == widget.scannedBarcode;

                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: isHighlighted ? Colors.teal.shade50 : null,
                          border: isHighlighted ? Border.all(color: Colors.teal, width: 2) : null,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListTile(
                          leading: _drugImageWidget(drug.imagePath, width: 50, height: 50, fit: BoxFit.cover) != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: _drugImageWidget(drug.imagePath, width: 50, height: 50, fit: BoxFit.cover),
                              )
                            : Container(
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  color: Colors.teal.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(Icons.medication, color: Colors.teal),
                              ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  drug.name,
                                  style: TextStyle(
                                    fontWeight: isHighlighted ? FontWeight.bold : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (isHighlighted)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.teal,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                    child: Text(
                                      context.watch<L10nProvider>().translate('ph_match'),
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text('${context.watch<L10nProvider>().translate('ph_stock_label').replaceFirst('{count}', drug.quantity.toString())} | \$${drug.sellingPrice.toStringAsFixed(2)}'),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: [
                                  _buildBadge(drug.category, Colors.blue),
                                  _buildBadge(drug.formCategory, Colors.purple),
                                  if (drug.box != null && drug.box!.isNotEmpty)
                                    _buildBadge(drug.box!, Colors.orange),
                                ],
                              ),
                            ],
                          ),
                          isThreeLine: true,
                          trailing: const Icon(Icons.add_shopping_cart, color: Colors.teal),
                          onTap: () => _showQuantityDialog(drug),
                        ),
                      );
                    },
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.teal : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? Colors.teal : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: isSelected ? Colors.white : Colors.grey[700]),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.grey[700],
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 12,
              ),
            ),
            if (isSelected) ...[
              const SizedBox(width: 4),
              const Icon(Icons.close, size: 14, color: Colors.white),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: color.withOpacity(0.8), fontWeight: FontWeight.w500),
      ),
    );
  }

  void _showCategoryPicker(List<String> categories) {
    showModalBottomSheet(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.clear),
            title: const Text('All Categories'),
            onTap: () {
              setState(() => _selectedCategory = null);
              Navigator.pop(context);
            },
          ),
          const Divider(),
          ...categories.map((cat) => ListTile(
            leading: const Icon(Icons.category),
            title: Text(cat),
            selected: _selectedCategory == cat,
            onTap: () {
              setState(() => _selectedCategory = cat);
              Navigator.pop(context);
            },
          )),
        ],
      ),
    );
  }

  void _showFormPicker(List<String> forms) {
    showModalBottomSheet(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.clear),
            title: const Text('All Forms'),
            onTap: () {
              setState(() => _selectedForm = null);
              Navigator.pop(context);
            },
          ),
          const Divider(),
          ...forms.map((form) => ListTile(
            leading: const Icon(Icons.medication_liquid),
            title: Text(form),
            selected: _selectedForm == form,
            onTap: () {
              setState(() => _selectedForm = form);
              Navigator.pop(context);
            },
          )),
        ],
      ),
    );
  }

  void _showBoxPicker(List<String> boxes) {
    showModalBottomSheet(
      context: context,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.clear),
            title: const Text('All Boxes'),
            onTap: () {
              setState(() => _selectedBox = null);
              Navigator.pop(context);
            },
          ),
          const Divider(),
          ...boxes.map((box) => ListTile(
            leading: const Icon(Icons.inbox),
            title: Text(box),
            selected: _selectedBox == box,
            onTap: () {
              setState(() => _selectedBox = box);
              Navigator.pop(context);
            },
          )),
        ],
      ),
    );
  }

  void _showQuantityDialog(PharmacyDrug drug) {
    int quantity = 1;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(drug.name),
        content: StatefulBuilder(
          builder: (context, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_drugImageWidget(drug.imagePath, width: 100, height: 100, fit: BoxFit.cover) != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _drugImageWidget(drug.imagePath, width: 100, height: 100, fit: BoxFit.cover),
                ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => quantity > 1 ? setState(() => quantity--) : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('$quantity', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    onPressed: () => setState(() => quantity++),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('${context.watch<L10nProvider>().translate('total')}: \$${(drug.sellingPrice * quantity).toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.teal)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.watch<L10nProvider>().translate('cancel')),
          ),
          ElevatedButton(
            onPressed: () {
              widget.onDrugSelected(drug, quantity);
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.teal,
              foregroundColor: Colors.white,
            ),
            child: Text(context.watch<L10nProvider>().translate('ph_add_to_cart_btn')), // I'll add this key
          ),
        ],
      ),
    );
  }
}

class LabelStudioTab extends StatefulWidget {
  const LabelStudioTab({super.key});

  @override
  State<LabelStudioTab> createState() => _LabelStudioTabState();
}

class _LabelStudioTabState extends State<LabelStudioTab> {
  PharmacyDrug? _selectedDrug;

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          DropdownButtonFormField<PharmacyDrug>(
            hint: Text(context.watch<L10nProvider>().translate('ph_select_drug')),
            items: pharmacy.drugs.map((d) => DropdownMenuItem(value: d, child: Text(d.name))).toList(),
            onChanged: (val) => setState(() => _selectedDrug = val),
          ),
          const SizedBox(height: 40),
          if (_selectedDrug != null)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(8)),
              child: Column(
                children: [
                  Text(_selectedDrug!.name.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  const SizedBox(height: 12),
                  BarcodeWidget(barcode: Barcode.code128(), data: _selectedDrug!.id, width: 250, height: 80),
                  const SizedBox(height: 12),
                  Text(context.watch<L10nProvider>().translate('ph_price_label').replaceFirst('{amount}', _selectedDrug!.sellingPrice.toString())),
                ],
              ),
            ),
        ],
      ),
    );
  }
}


class BoxManagementTab extends StatefulWidget {
  const BoxManagementTab({super.key});

  @override
  State<BoxManagementTab> createState() => _BoxManagementTabState();
}

class _BoxManagementTabState extends State<BoxManagementTab> {
  final TextEditingController _boxController = TextEditingController();

  void _addBox(PharmacyProvider pharmacy) {
    if (_boxController.text.isNotEmpty) {
      pharmacy.addBox(_boxController.text);
      _boxController.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.read<L10nProvider>().translate('ph_box_added'))));
    }
  }

  void _editBox(PharmacyProvider pharmacy, String oldName) {
    final controller = TextEditingController(text: oldName);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.watch<L10nProvider>().translate('ph_edit_box_title')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: context.watch<L10nProvider>().translate('ph_box_name_label')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                pharmacy.updateBox(oldName, controller.text);
                Navigator.pop(context);
              }
            },
            child: const Text('Save')
          ),
        ],
      ),
    );
  }

  void _confirmDelete(PharmacyProvider pharmacy, String box) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.watch<L10nProvider>().translate('ph_delete_box_title')),
        content: Text(context.watch<L10nProvider>().translate('ph_delete_box_confirm').replaceFirst('{box}', box)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              pharmacy.deleteBox(box);
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: Text(context.watch<L10nProvider>().translate('delete'))
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _boxController,
                  decoration: InputDecoration(
                    labelText: context.watch<L10nProvider>().translate('ph_new_box_label'),
                    hintText: context.watch<L10nProvider>().translate('ph_box_hint'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: context.read<PermissionProvider>().canModifyData ? () => _addBox(pharmacy) : null,
                icon: const Icon(Icons.add),
                label: const Text('Add'),
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(16)),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              itemCount: pharmacy.boxes.length,
              itemBuilder: (context, index) {
                final box = pharmacy.boxes[index];
                final drugCount = pharmacy.drugs.where((d) => d.box == box).length;
                return Column(
                  children: [
                    ListTile(
                      visualDensity: VisualDensity.compact,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      leading: const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
                      title: Text(box, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(context.watch<L10nProvider>().translate('ph_drugs_stored_here').replaceFirst('{count}', drugCount.toString())),
                      trailing: PopupMenuButton<String>(
                        enabled: context.read<PermissionProvider>().canModifyData,
                        onSelected: (value) {
                          if (value == 'edit') {
                            _editBox(pharmacy, box);
                          } else if (value == 'delete') {
                            _confirmDelete(pharmacy, box);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [Icon(Icons.edit, color: Colors.grey), SizedBox(width: 8), Text(context.watch<L10nProvider>().translate('edit'))],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [Icon(Icons.delete, color: Colors.red), SizedBox(width: 8), Text(context.watch<L10nProvider>().translate('delete'))],
                            ),
                          ),
// I'll leave this for a standalone replacement if it fails again.
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

extension ColorExtension on Color {
  Color darken([double amount = .1]) {
    assert(amount >= 0 && amount <= 1);
    final hsl = HSLColor.fromColor(this);
    final hslDark = hsl.withLightness((hsl.lightness - amount).clamp(0.0, 1.0));
    return hslDark.toColor();
  }
}

class SupplierManagementTab extends StatefulWidget {
  final PharmacyProvider? pharmacy;
  final bool isStandalone;
  const SupplierManagementTab({super.key, this.pharmacy, this.isStandalone = false});

  @override
  State<SupplierManagementTab> createState() => _SupplierManagementTabState();
}

class _SupplierManagementTabState extends State<SupplierManagementTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final pharmacy = widget.pharmacy ?? context.watch<PharmacyProvider>();
    final suppliers = pharmacy.suppliers;

    final content = Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: context.read<PermissionProvider>().canModifyData ? () => _editSupplier(context, pharmacy) : null,
        child: const Icon(Icons.add),
        tooltip: context.watch<L10nProvider>().translate('ph_add_supplier_tooltip'),
      ),
      body: suppliers.isEmpty
          ? Center(child: Text(context.watch<L10nProvider>().translate('ph_no_suppliers')))
          : ListView.builder(
              itemCount: suppliers.length,
              itemBuilder: (context, index) {
                final supplier = suppliers[index];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.purple[50],
                      child: Text(supplier.name.isNotEmpty ? supplier.name[0].toUpperCase() : '?', style: TextStyle(color: Colors.purple[800])),
                    ),
                    title: Text(supplier.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (supplier.contactNumber != null && supplier.contactNumber!.isNotEmpty)
                          Text('${context.watch<L10nProvider>().translate('phone')}: ${supplier.contactNumber}'),
                        if (supplier.email != null && supplier.email!.isNotEmpty)
                          Text('${context.watch<L10nProvider>().translate('email')}: ${supplier.email}'),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: PopupMenuButton<String>(
                      enabled: context.read<PermissionProvider>().canModifyData,
                      onSelected: (value) {
                        if (value == 'edit') {
                          _editSupplier(context, pharmacy, supplier);
                        } else if (value == 'delete') {
                          _confirmDelete(context, pharmacy, supplier);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit, size: 18), SizedBox(width: 8), Text('Edit')])),
                        const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red, size: 18), SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red))])),
                      ],
                    ),
                  ),
                );
              },
            ),
    );

    if (widget.isStandalone) {
      return Scaffold(
        appBar: AppBar(
          title: Text(context.watch<L10nProvider>().translate('ph_manage_suppliers'), style: const TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.purple,
          foregroundColor: Colors.white,
        ),
        body: content, // Embed the scaffold (works but better to just use body)
      );
    }
    return content;
  }

  void _editSupplier(BuildContext context, PharmacyProvider pharmacy, [PharmacySupplier? supplier]) {
    final nameCtrl = TextEditingController(text: supplier?.name);
    final phoneCtrl = TextEditingController(text: supplier?.contactNumber);
    final emailCtrl = TextEditingController(text: supplier?.email);
    final addressCtrl = TextEditingController(text: supplier?.address);
    final notesCtrl = TextEditingController(text: supplier?.notes);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(supplier == null ? context.watch<L10nProvider>().translate('ph_add_supplier') : context.watch<L10nProvider>().translate('ph_edit_supplier')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: InputDecoration(labelText: context.watch<L10nProvider>().translate('name'), icon: const Icon(Icons.business))),
              TextField(controller: phoneCtrl, decoration: InputDecoration(labelText: context.watch<L10nProvider>().translate('phone'), icon: const Icon(Icons.phone))),
              TextField(controller: emailCtrl, decoration: InputDecoration(labelText: context.watch<L10nProvider>().translate('email'), icon: const Icon(Icons.email))),
              TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Address', icon: Icon(Icons.location_on))),
              TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'Notes', icon: Icon(Icons.note)), maxLines: 2),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (nameCtrl.text.isEmpty) return;

              final newSupplier = PharmacySupplier(
                id: supplier?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                name: nameCtrl.text,
                contactNumber: phoneCtrl.text.isEmpty ? null : phoneCtrl.text,
                email: emailCtrl.text.isEmpty ? null : emailCtrl.text,
                address: addressCtrl.text.isEmpty ? null : addressCtrl.text,
                notes: notesCtrl.text.isEmpty ? null : notesCtrl.text,
              );

              if (supplier == null) {
                pharmacy.addSupplier(newSupplier);
              } else {
                pharmacy.updateSupplier(newSupplier);
              }
              Navigator.pop(context);
            } : null,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, PharmacyProvider pharmacy, PharmacySupplier supplier) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.watch<L10nProvider>().translate('ph_delete_supplier_title')),
        content: Text(context.watch<L10nProvider>().translate('ph_delete_supplier_confirm').replaceFirst('{name}', supplier.name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              pharmacy.deleteSupplier(supplier.id);
              Navigator.pop(context);
            } : null,
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class WindowsBarcodeScanner extends StatefulWidget {
  final Function(String?) onDetect;
  final VoidCallback onClose;

  const WindowsBarcodeScanner({super.key, required this.onDetect, required this.onClose});

  @override
  State<WindowsBarcodeScanner> createState() => _WindowsBarcodeScannerState();
}

class _WindowsBarcodeScannerState extends State<WindowsBarcodeScanner> {
  CameraController? _controller;
  bool _isInitialized = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) setState(() => _errorMessage = "No camera found");
        return;
      }

      _controller = CameraController(
        cameras.first,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await _controller!.initialize();
      if (mounted) {
        setState(() {
          _isInitialized = true;
          _errorMessage = null;
        });
      }
    } catch (e) {
      debugPrint("Camera initialize error: $e");
      if (mounted) {
        setState(() => _errorMessage = "Camera Error: ${e.toString().split('\n').first}");
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.videocam_off, color: Colors.red, size: 48),
            const SizedBox(height: 16),
            Text(_errorMessage!, style: const TextStyle(color: Colors.white)),
            TextButton(onPressed: _initializeCamera, child: const Text("Retry")),
          ],
        ),
      );
    }

    if (!_isInitialized || _controller == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(_controller!),
        // Visual indicator
        Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 250,
                height: 150,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.green.withOpacity(0.5), width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Icon(Icons.qr_code_scanner, color: Colors.green.withOpacity(0.3), size: 64),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  "Scan barcode with handheld scanner or type above",
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: IconButton(
            icon: const Icon(Icons.close, color: Colors.white, size: 28),
            onPressed: widget.onClose,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ),
      ],
    );
  }
}
