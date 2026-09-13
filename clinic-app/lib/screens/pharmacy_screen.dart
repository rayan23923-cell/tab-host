import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:mobile_scanner/mobile_scanner.dart' as scanner;
import 'package:intl/intl.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' as esc_pos;
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:camera/camera.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image/image.dart' as imglib;
import 'package:flutter/foundation.dart';

import '../providers/pharmacy_provider.dart';
import '../providers/gudea_provider.dart';
import 'pharmacy/gudea_webview.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/prescription_history_provider.dart';
import '../models/pharmacy_drug.dart';
import '../models/pharmacy_supplier.dart';
import '../models/pharmacy_transaction.dart';
import '../models/prescription.dart';
import '../models/cost.dart';
import '../services/clinic_system_api_service.dart';
import '../providers/cost_provider.dart';
import '../services/ocr_service.dart';
import '../services/printer_service.dart';
import 'package:pdf/pdf.dart';
import 'image_markup_screen.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:http/http.dart' as http;
import 'printer_screen.dart';
import '../data/pharmacy_data.dart';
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
  late TabController _tabController;
  final OcrService _ocrService = OcrService();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 10, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final l10n = context.watch<L10nProvider>();
    final pharmacy = context.watch<PharmacyProvider>();

    if (pharmacy.isLoading) {
      return const HealthBeautyLoading();
    }
    
    // Define all tabs and their corresponding permissions
    final allTabs = [
      {'title': l10n.translate('inventory'), 'icon': Icons.inventory, 'perm': 'pharmacy_tabs_inventory', 'widget': const InventoryTab()},
      {'title': l10n.translate('sales_pos'), 'icon': Icons.point_of_sale, 'perm': 'pharmacy_tabs_sales', 'widget': const SalesTab()},
      {'title': l10n.translate('ph_smart_add'), 'icon': Icons.auto_awesome, 'perm': 'pharmacy_tabs_smart_add', 'widget': const SmartAddTab()},
      {'title': l10n.translate('drug_cats'), 'icon': Icons.category, 'perm': 'pharmacy_tabs_drug_cats', 'widget': const DrugCategoryManagementTab()},
      {'title': l10n.translate('form_cats'), 'icon': Icons.medication, 'perm': 'pharmacy_tabs_form_cats', 'widget': const FormCategoryManagementTab()},
      {'title': l10n.translate('boxes'), 'icon': Icons.inbox, 'perm': 'pharmacy_tabs_boxes', 'widget': const BoxManagementTab()},
      {'title': l10n.translate('pending'), 'icon': Icons.pending_actions, 'perm': 'pharmacy_tabs_pending', 'widget': PendingRequestsTab(tabController: _tabController)},
      {'title': l10n.translate('alerts'), 'icon': Icons.notifications_active, 'perm': 'pharmacy_tabs_alerts', 'widget': const AlertsTab()},
      {'title': l10n.translate('history'), 'icon': Icons.history, 'perm': 'pharmacy_tabs_history', 'widget': const HistoryTab()},
      {'title': l10n.translate('suppliers'), 'icon': Icons.business, 'perm': 'pharmacy_tabs_suppliers', 'widget': const SupplierManagementTab()},
      {'title': l10n.translate('ph_gudea_portal'), 'icon': Icons.health_and_safety, 'perm': 'pharmacy_tabs_gudea', 'widget': const GudeaTab()},
      {'title': l10n.translate('label_studio'), 'icon': Icons.label, 'perm': 'pharmacy_tabs_label', 'widget': const LabelStudioTab()},
    ];

    // Filter available tabs
    final availableTabs = allTabs.where((tab) {
      if (!permissions.canAccess('pharmacy')) return false;
      return permissions.canAccess(tab['perm'] as String);
    }).toList();

    // If no tabs available, show access denied
    if (availableTabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.translate('pharmacy_management'))),
        body: Center(child: Text(l10n.translate('access_denied'))),
      );
    }

    // Re-initialize controller if length changes
    if (_tabController.length != availableTabs.length) {
      _tabController.dispose();
      _tabController = TabController(length: availableTabs.length, vsync: this);
      _tabController.addListener(() {
        if (mounted) setState(() {});
      });
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 0, // Remove title area to increase space
        backgroundColor: Colors.teal.shade800,
        foregroundColor: Colors.white,
        elevation: 2,
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: Colors.amberAccent,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.normal, fontSize: 12),
          tabs: availableTabs.map((t) => Tab(
            height: 45,
            child: Row(
              children: [
                Icon(t['icon'] as IconData, size: 18),
                const SizedBox(width: 8),
                Text(t['title'] as String),
              ],
            ),
          )).toList(),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: availableTabs.map((t) => t['widget'] as Widget).toList(),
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
      final matchesSearch = d.name.toLowerCase().contains(_searchQuery.toLowerCase()) || 
                            (d.code?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false) ||
                            (d.strength?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false);
      return matchesDrugCat && matchesFormCat && matchesSearch;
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
                if (permissions.canModifyData)
                  IconButton(
                    icon: const Icon(Icons.settings, size: 20, color: Colors.grey),
                    onPressed: () => _manageCategories(context, pharmacy),
                    tooltip: 'Manage Categories',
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
                        hintText: l10n.translate('ph_search_drugs_hint'),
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
                          : null,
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
                                    Text('${l10n.translate('ph_stock')} ${drug.quantity} | Exp: ${drug.expirationDate != null ? DateFormat('yyyy-MM-dd').format(drug.expirationDate!) : 'N/A'}'),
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
                                        Text('\$${drug.sellingPrice}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                                        if (isLow) const Text('LOW STOCK', style: TextStyle(color: Colors.red, fontSize: 10, fontWeight: FontWeight.bold)),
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
          const SizedBox(height: 16),
          FloatingActionButton.extended(
            heroTag: 'smart_add',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => ImageMarkupScreen(imagePath: '')),
              );
            },
            icon: const Icon(Icons.camera_alt),
            label: Text(l10n.translate('ph_smart_add')),
            backgroundColor: Colors.blue,
            foregroundColor: Colors.white,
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
  showDialog(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: _DrugEditDialog(pharmacy: pharmacy, drug: drug),
    ),
  );
}

void _addNewDrug(BuildContext context, PharmacyProvider pharmacy) {
  showDialog(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: _DrugEditDialog(pharmacy: pharmacy),
    ),
  );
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


class _DrugEditDialog extends StatefulWidget {
  final PharmacyProvider pharmacy;
  final PharmacyDrug? drug;

  const _DrugEditDialog({required this.pharmacy, this.drug});

  @override
  State<_DrugEditDialog> createState() => _DrugEditDialogState();
}

class _DrugEditDialogState extends State<_DrugEditDialog> {
  final _nameController = TextEditingController();
  final _batchController = TextEditingController();
  final _manufacturerController = TextEditingController();
  final _expiryController = TextEditingController();
  final _priceController = TextEditingController();
  final _quantityController = TextEditingController();
  final _boxController = TextEditingController();
  final _boxPositionController = TextEditingController();
  final _codeController = TextEditingController();
  final _strengthController = TextEditingController();
  final _usageArController = TextEditingController();
  String _selectedFormType = 'Other';
  String _selectedDrugCategory = 'Other';
  String? _selectedSupplierId;
  String? _imagePath;
  bool _printLabel = false;

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: source);
    
    if (pickedFile != null) {
      final appDir = await getApplicationDocumentsDirectory();
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.jpg';
      final savedImage = await File(pickedFile.path).copy('${appDir.path}/$fileName');
      
      setState(() {
        _imagePath = savedImage.path;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.drug != null) {
      _nameController.text = widget.drug!.name;
      _batchController.text = widget.drug!.batchNumber ?? '';
      _manufacturerController.text = widget.drug!.manufacturer ?? '';
      _expiryController.text = widget.drug!.expirationDate != null 
          ? DateFormat('yyyy-MM-dd').format(widget.drug!.expirationDate!) 
          : '';
      _priceController.text = widget.drug!.sellingPrice.toString();
      _quantityController.text = widget.drug!.quantity.toString();
      _boxController.text = widget.drug!.box ?? '';
      _boxPositionController.text = widget.drug!.boxPosition ?? '';
      _codeController.text = widget.drug!.code ?? '';
      _strengthController.text = widget.drug!.strength ?? '';
      _usageArController.text = widget.drug!.usageAr ?? '';
      _selectedFormType = widget.drug!.formCategory;
      _selectedDrugCategory = widget.drug!.category;
      _selectedSupplierId = widget.drug!.supplierId;
      _imagePath = widget.drug!.imagePath;
    } else {
      if (widget.pharmacy.formCategories.isNotEmpty) {
        _selectedFormType = widget.pharmacy.formCategories.first;
      }
      if (widget.pharmacy.drugCategories.isNotEmpty) {
        _selectedDrugCategory = widget.pharmacy.drugCategories.first;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).dialogBackgroundColor,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(24), // Increased padding generally
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.95, // Increase height max
          maxWidth: MediaQuery.of(context).size.width * 0.98, // Almost full width
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.drug == null ? context.read<L10nProvider>().translate('ph_add_new_drug') : context.read<L10nProvider>().translate('ph_edit_drug'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ],
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    // Image Picker
                    Center(
                      child: GestureDetector(
                        onTap: () {
                          showModalBottomSheet(
                            context: context,
                            builder: (context) => SafeArea(
                              child: Wrap(
                                children: [
                                  ListTile(
                                    leading: const Icon(Icons.photo_library),
                                    title: Text(Provider.of<L10nProvider>(context).translate('ph_gallery')),
                                    onTap: () {
                                      Navigator.pop(context);
                                      _pickImage(ImageSource.gallery);
                                    },
                                  ),
                                  ListTile(
                                    leading: const Icon(Icons.camera_alt),
                                    title: Text(Provider.of<L10nProvider>(context).translate('ph_camera')),
                                    onTap: () {
                                      Navigator.pop(context);
                                      _pickImage(ImageSource.camera);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        child: Container(
                          width: 120,
                          height: 120,
                          decoration: BoxDecoration(
                            color: Colors.grey[200],
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey[400]!),
                            image: _drugImageProvider(_imagePath) != null
                              ? DecorationImage(
                                  image: _drugImageProvider(_imagePath)!,
                                  fit: BoxFit.cover,
                                )
                              : null,
                          ),
                          child: _drugImageProvider(_imagePath) == null
                            ? const Icon(Icons.add_a_photo, size: 40, color: Colors.grey)
                            : null,
                        ),
                      ),
                    ),
                    // Master Catalog Suggestion
                    Autocomplete<Map<String, dynamic>>(
                      displayStringForOption: (drug) => '${drug['name']} (${drug['strength']}) - ${drug['code']}',
                      optionsBuilder: (TextEditingValue textEditingValue) {
                        if (textEditingValue.text.isEmpty) return const Iterable.empty();
                        return PharmacyData.fullCatalog.where((drug) {
                          final name = drug['name'].toString().toLowerCase();
                          final code = drug['code'].toString().toLowerCase();
                          final search = textEditingValue.text.toLowerCase();
                          return name.contains(search) || code.contains(search);
                        });
                      },
                      onSelected: (Map<String, dynamic> selection) {
                        setState(() {
                          _nameController.text = selection['name'] ?? '';
                          _codeController.text = selection['code'] ?? '';
                          _strengthController.text = selection['strength'] ?? '';
                          _usageArController.text = selection['usage_ar'] ?? '';
                          
                          final type = selection['type'] ?? 'Other';
                          final form = selection['form'] ?? 'Other';
                          
                          _selectedDrugCategory = type;
                          _selectedFormType = form;
                          
                          // Ensure provider knows about these categories
                          if (!widget.pharmacy.drugCategories.contains(type)) {
                            widget.pharmacy.addDrugCategory(type);
                          }
                          if (!widget.pharmacy.formCategories.contains(form)) {
                            widget.pharmacy.addFormCategory(form);
                          }
                        });
                      },
                      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                        return TextField(
                          controller: controller,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            labelText: Provider.of<L10nProvider>(context).translate('ph_search_master_catalog'),
                            hintText: Provider.of<L10nProvider>(context).translate('ph_search_name_code_hint'),
                            prefixIcon: const Icon(Icons.saved_search, color: Colors.purple),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            suffixIcon: controller.text.isNotEmpty 
                                ? IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => controller.clear()) 
                                : null,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(Provider.of<L10nProvider>(context).translate('ph_manual_entry_details'), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: _nameController,
                      decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_drug_name_label'), prefixIcon: const Icon(Icons.medication)),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codeController,
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_national_code_label'), prefixIcon: const Icon(Icons.qr_code), hintText: '02-B...'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _strengthController,
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_strength_label'), prefixIcon: const Icon(Icons.bolt), hintText: '500mg'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _usageArController,
                      textDirection: ui.TextDirection.rtl,
                      decoration: InputDecoration(
                        labelText: Provider.of<L10nProvider>(context).translate('ph_usage_ar_label'), 
                        prefixIcon: const Icon(Icons.translate),
                        hintText: Provider.of<L10nProvider>(context).translate('ph_usage_hint')
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: widget.pharmacy.drugCategories.contains(_selectedDrugCategory) ? _selectedDrugCategory : (widget.pharmacy.drugCategories.isNotEmpty ? widget.pharmacy.drugCategories.first : 'Other'),
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_drug_cat_label'), prefixIcon: const Icon(Icons.category)),
                            items: widget.pharmacy.drugCategories.map((type) => DropdownMenuItem(value: type, child: Text(type))).toList(),
                            onChanged: (val) => setState(() => _selectedDrugCategory = val!),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                             Navigator.push(context, MaterialPageRoute(builder: (context) => DrugCategoryManagementTab(isStandalone: true, pharmacy: widget.pharmacy)));
                          },
                          icon: const Icon(Icons.settings, color: Colors.grey),
                          tooltip: Provider.of<L10nProvider>(context).translate('ph_manage_drug_cats'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: widget.pharmacy.formCategories.contains(_selectedFormType) ? _selectedFormType : (widget.pharmacy.formCategories.isNotEmpty ? widget.pharmacy.formCategories.first : 'Other'),
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_form_cat_label'), prefixIcon: const Icon(Icons.medication)),
                            items: widget.pharmacy.formCategories.map((type) => DropdownMenuItem(value: type, child: Text(type))).toList(),
                            onChanged: (val) => setState(() => _selectedFormType = val!),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                             Navigator.push(context, MaterialPageRoute(builder: (context) => FormCategoryManagementTab(isStandalone: true, pharmacy: widget.pharmacy)));
                          },
                          icon: const Icon(Icons.settings, color: Colors.grey),
                          tooltip: Provider.of<L10nProvider>(context).translate('ph_manage_form_cats'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _batchController,
                      decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_batch_label'), prefixIcon: const Icon(Icons.qr_code)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _manufacturerController,
                      decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_manufacturer_label'), prefixIcon: const Icon(Icons.business)),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: widget.pharmacy.suppliers.any((s) => s.id == _selectedSupplierId) ? _selectedSupplierId : null,
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_supplier_label'), prefixIcon: const Icon(Icons.local_shipping)),
                            items: [
                              DropdownMenuItem<String?>(value: null, child: Text(Provider.of<L10nProvider>(context).translate('desc_none'))),
                              ...widget.pharmacy.suppliers.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))),
                            ],
                            onChanged: (val) => setState(() => _selectedSupplierId = val),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                             Navigator.push(context, MaterialPageRoute(builder: (context) => SupplierManagementTab(isStandalone: true, pharmacy: widget.pharmacy)));
                          },
                          icon: const Icon(Icons.settings, color: Colors.grey),
                          tooltip: 'Manage Suppliers',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _expiryController,
                      decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_expiry_label'), prefixIcon: const Icon(Icons.calendar_today)),
                      readOnly: true,
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2050),
                        );
                        if (picked != null) {
                          setState(() => _expiryController.text = DateFormat('yyyy-MM-dd').format(picked));
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _priceController,
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_price_label'), prefixIcon: const Icon(Icons.attach_money)),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _quantityController,
                            decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_quantity_label'), prefixIcon: const Icon(Icons.inventory)),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    ),
                     Row(
                       children: [
                         Expanded(
                           child: DropdownButtonFormField<String?>(
                             value: widget.pharmacy.boxes.contains(_boxController.text) ? _boxController.text : null,
                             decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_box_label'), prefixIcon: const Icon(Icons.inventory_2)),
                             items: [
                               DropdownMenuItem<String?>(value: null, child: Text(Provider.of<L10nProvider>(context).translate('desc_none'))),
                               ...widget.pharmacy.boxes.map((box) => DropdownMenuItem(value: box, child: Text(box, overflow: TextOverflow.ellipsis))),
                             ],
                             onChanged: (val) => setState(() => _boxController.text = val ?? ''),
                             isExpanded: true,
                           ),
                         ),
                         IconButton(
                           onPressed: () {
                             showDialog(
                               context: context,
                               builder: (context) => AlertDialog(
                                 title: Text(Provider.of<L10nProvider>(context).translate('ph_manage_boxes')),
                                 content: SizedBox(width: 400, height: 500, child: BoxManagementTab()),
                               ),
                             );
                           },
                           icon: const Icon(Icons.settings, color: Colors.grey),
                           tooltip: Provider.of<L10nProvider>(context).translate('ph_manage_boxes'),
                         ),
                       ],
                     ),
                     const SizedBox(height: 12),
                     TextField(
                       controller: _boxPositionController,
                       decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('ph_position_label'), prefixIcon: const Icon(Icons.place)),
                     ),
                     const SizedBox(height: 12),
                     Container(
                       decoration: BoxDecoration(
                         border: Border.all(color: Colors.grey.shade300),
                         borderRadius: BorderRadius.circular(8),
                       ),
                       padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                       child: Row(
                         mainAxisAlignment: MainAxisAlignment.spaceBetween,
                         children: [
                           Row(
                             children: [
                               const Icon(Icons.print, color: Colors.blue),
                               const SizedBox(width: 8),
                               Text(Provider.of<L10nProvider>(context).translate('ph_print_on_save'), style: const TextStyle(fontWeight: FontWeight.w500)),
                             ],
                           ),
                           CupertinoSwitch(
                             value: _printLabel,
                             onChanged: (val) => setState(() => _printLabel = val),
                             activeColor: Colors.blue,
                           ),
                         ],
                       ),
                     ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: context.read<PermissionProvider>().canModifyData ? _save : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: Text(widget.drug == null ? Provider.of<L10nProvider>(context).translate('ph_save_drug') : Provider.of<L10nProvider>(context).translate('ph_update_drug')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _save() {
    if (_nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Provider.of<L10nProvider>(context).translate('ph_name_required'))));
      return;
    }

    final drug = PharmacyDrug(
      id: widget.drug?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameController.text,
      category: _selectedDrugCategory,
      formCategory: _selectedFormType,
      batchNumber: _batchController.text.isNotEmpty ? _batchController.text : null,
      manufacturer: _manufacturerController.text.isNotEmpty ? _manufacturerController.text : null,
      expirationDate: _expiryController.text.isNotEmpty ? DateTime.tryParse(_expiryController.text) : null,
      sellingPrice: double.tryParse(_priceController.text) ?? 0.0,
      quantity: int.tryParse(_quantityController.text) ?? 0,
      box: _boxController.text.isNotEmpty ? _boxController.text : null,
      boxPosition: _boxPositionController.text.isNotEmpty ? _boxPositionController.text : null,
      imagePath: _imagePath,
      supplierId: _selectedSupplierId,
      code: _codeController.text.isNotEmpty ? _codeController.text : null,
      strength: _strengthController.text.isNotEmpty ? _strengthController.text : null,
      usageAr: _usageArController.text.isNotEmpty ? _usageArController.text : null,
    );

    if (widget.drug == null) {
      widget.pharmacy.addDrug(drug);
    } else {
      widget.pharmacy.updateDrug(drug);
    }

    // A freshly-picked photo is still a local device path at this point — upload it so it's
    // visible from other devices too, same as patient photos. Nothing to do if it's already a
    // clinic-system URL (unedited) or null.
    if (_imagePath != null && !ClinicSystemApiService.isRemoteFileRef(_imagePath!)) {
      widget.pharmacy.uploadDrugImage(drug.id, File(_imagePath!));
    }

    if (_printLabel) {
       final printer = context.read<PrinterProvider>();
       printer.printDrugLabel(drug.name, drug.sellingPrice, drug.id);
    }

    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.drug == null ? Provider.of<L10nProvider>(context).translate('ph_drug_added') : Provider.of<L10nProvider>(context).translate('ph_drug_updated'))));
  }
}



class SmartAddTab extends StatefulWidget {
  const SmartAddTab({super.key});

  @override
  State<SmartAddTab> createState() => _SmartAddTabState();
}

class _SmartAddTabState extends State<SmartAddTab> with WidgetsBindingObserver {
  final OcrService _ocrService = OcrService();
  CameraController? _cameraController;
  bool _isProcessing = false;
  bool _isCapturing = false;
  bool _isCameraInitialized = false;
  Map<String, dynamic>? _latestOcrResult;
  DateTime? _lastProcessTime;
  
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _expiryController = TextEditingController();
  final TextEditingController _batchController = TextEditingController();
  final TextEditingController _manufacturerController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _boxController = TextEditingController();
  
  String _selectedFormType = 'Tablet';
  String _selectedDrugCategory = 'Other';
  bool _showForm = false;
  bool _isFlashOn = false;
  int _selectedCameraIndex = 0;
  List<CameraDescription> _cameras = [];
  String _currentLanguage = 'latin';
  bool _isManualEntry = false;
  
  // Focus area rectangle (in normalized coordinates 0.0 to 1.0)
  final Rect _focusArea = const Rect.fromLTRB(0.1, 0.3, 0.9, 0.5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    _nameController.dispose();
    _expiryController.dispose();
    _batchController.dispose();
    _manufacturerController.dispose();
    _priceController.dispose();
    _quantityController.dispose();
    _boxController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? cameraController = _cameraController;
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      cameraController.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera() async {
    _cameras = await availableCameras();
    if (_cameras.isEmpty) return;

    _cameraController = CameraController(
      _cameras[_selectedCameraIndex],
      ResolutionPreset.high,
      enableAudio: false,
    );

    try {
      await _cameraController!.initialize();
      if (mounted) {
        setState(() {
          _isCameraInitialized = true;
        });
        _startImageStream();
      }
    } catch (e) {
      debugPrint('Camera initialization error: $e');
    }
  }

  void _startImageStream() {
    // Continuous OCR disabled to support "OCR After Capture"
  }

  Future<void> _captureAndEdit() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    if (_isCapturing) return;

    setState(() {
      _isCapturing = true;
      _latestOcrResult = null; // Clear previous result
    });

    try {
      // Provide haptic feedback
      HapticFeedback.mediumImpact();

      // Take a high-resolution picture
      final XFile imageFile = await _cameraController!.takePicture();
      
      // Calculate crop rectangle relative to actual image size
      // We need to know the image dimensions.
      // takePicture returns an XFile which we can read as bytes to get dimensions
      final bytes = await imageFile.readAsBytes();
      final decodedImage = imglib.decodeImage(bytes);
      
      if (decodedImage == null) {
        throw Exception('Failed to decode captured image');
      }

      final double imgWidth = decodedImage.width.toDouble();
      final double imgHeight = decodedImage.height.toDouble();

      final cropRect = ui.Rect.fromLTRB(
        _focusArea.left * imgWidth,
        _focusArea.top * imgHeight,
        _focusArea.right * imgWidth,
        _focusArea.bottom * imgHeight,
      );

      // Process with OCR (using the captured file path)
      final result = await _ocrService.processCroppedImage(imageFile.path, cropRect);
      
      if (mounted) {
        setState(() {
          _latestOcrResult = result;
          _nameController.text = result['name'] ?? '';
          _expiryController.text = result['expiry'] ?? '';
          _batchController.text = result['batch'] ?? '';
          _manufacturerController.text = result['manufacturer'] ?? '';
          _selectedFormType = result['type'] ?? 'Tablet';
          _selectedDrugCategory = 'Other';
          _showForm = true;
          _isCapturing = false;
        });
      }
      
      // Clean up the captured file
      try {
        await File(imageFile.path).delete();
      } catch (_) {}
      
    } catch (e) {
      debugPrint('Capture and OCR error: $e');
      if (mounted) {
        setState(() {
          _isCapturing = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.read<L10nProvider>().translate('ph_ocr_error').replaceFirst('{error}', e.toString()))),
        );
      }
    }
  }
  
  void _enterManually() {
    setState(() {
      _showForm = true;
      _isManualEntry = true;
      _latestOcrResult = null;
    });
  }

  Future<void> _toggleFlash() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    
    try {
      await _cameraController!.setFlashMode(
        _isFlashOn ? FlashMode.off : FlashMode.torch,
      );
      setState(() {
        _isFlashOn = !_isFlashOn;
      });
    } catch (e) {
      debugPrint('Flash toggle error: $e');
    }
  }
  
  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    
    setState(() {
      _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
      _isCameraInitialized = false;
    });
    
    await _cameraController?.dispose();
    await _initializeCamera();
  }

  void _cancelForm() {
    setState(() {
      _showForm = false;
      _nameController.clear();
      _expiryController.clear();
      _batchController.clear();
      _manufacturerController.clear();
      _priceController.clear();
      _quantityController.clear();
      _boxController.clear();
      _latestOcrResult = null;
    });
    _startImageStream();
  }

  void _saveDrug() {
    if (_nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.read<L10nProvider>().translate('ph_name_required'))),
      );
      return;
    }

    final pharmacy = context.read<PharmacyProvider>();
    final drug = PharmacyDrug(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameController.text,
      category: _selectedDrugCategory,
      formCategory: _selectedFormType,
      batchNumber: _batchController.text.isNotEmpty ? _batchController.text : null,
      manufacturer: _manufacturerController.text.isNotEmpty ? _manufacturerController.text : null,
      expirationDate: _expiryController.text.isNotEmpty 
        ? _parseDate(_expiryController.text) 
        : null,
      sellingPrice: double.tryParse(_priceController.text) ?? 0.0,
      quantity: int.tryParse(_quantityController.text) ?? 0,
      box: _boxController.text.isNotEmpty ? _boxController.text : null,
    );

    pharmacy.addDrug(drug);
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.read<L10nProvider>().translate('ph_drug_added'))),
    );

    _cancelForm();
  }

  DateTime? _parseDate(String dateStr) {
    try {
      final formats = [
        RegExp(r'(\d{1,2})[/-](\d{4})'),
        RegExp(r'(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})'),
      ];

      for (var format in formats) {
        final match = format.firstMatch(dateStr);
        if (match != null) {
          if (match.groupCount == 2) {
            final month = int.parse(match.group(1)!);
            final year = int.parse(match.group(2)!);
            return DateTime(year, month);
          } else if (match.groupCount == 3) {
            final day = int.parse(match.group(1)!);
            final month = int.parse(match.group(2)!);
            var year = int.parse(match.group(3)!);
            if (year < 100) year += 2000;
            return DateTime(year, month, day);
          }
        }
      }
    } catch (e) {
      debugPrint('Date parsing error: $e');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final l10n = context.watch<L10nProvider>();
    if (_showForm) {
      return _buildEditForm();
    }

    return Stack(
      children: [
        // Live Camera Preview
        if (_isCameraInitialized && _cameraController != null)
          SizedBox.expand(
            child: CameraPreview(_cameraController!),
          )
        else
          const Center(child: CircularProgressIndicator()),

        // Focus Rectangle (Four Angles)
        if (_isCameraInitialized && !_showForm)
          Positioned.fill(
            child: CustomPaint(
              painter: FocusAreaPainter(area: _focusArea),
            ),
          ),

        // Camera Controls
        Positioned(
          top: 16,
          left: 16,
          right: 16,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Camera switch button
              if (_cameras.length > 1)
                IconButton(
                  onPressed: _switchCamera,
                  icon: const Icon(Icons.flip_camera_ios, color: Colors.white),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withOpacity(0.5),
                  ),
                ),
              
              // Language Switcher
              Container(
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.5),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildLanguageChip('latin', 'ABC'),
                    _buildLanguageChip('arabic', 'عربي'),
                  ],
                ),
              ),

              // Manual Entry Toggle
              IconButton(
                onPressed: _enterManually,
                icon: const Icon(Icons.edit_note, color: Colors.white),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withOpacity(0.5),
                ),
              ),

              // Flash toggle button
              IconButton(
                onPressed: _toggleFlash,
                icon: Icon(
                  _isFlashOn ? Icons.flash_on : Icons.flash_off,
                  color: Colors.white,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withOpacity(0.5),
                ),
              ),
            ],
          ),
        ),

        // Overlay with OCR results
        if (_latestOcrResult != null)
          Positioned(
            top: 70,
            left: 0,
            right: 0,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.7),
                    Colors.transparent,
                  ],
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _latestOcrResult!['confidence'] > 0.7 
                          ? Icons.check_circle 
                          : Icons.warning,
                        color: _getConfidenceColor(_latestOcrResult!['confidence']),
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l10n.translate('ph_confidence').replaceFirst('{value}', (_latestOcrResult!['confidence'] * 100).toStringAsFixed(0)),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_latestOcrResult!['name'] != null) ...[
                    Text(
                      '${l10n.translate('ph_drug_name_label')}:',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    Text(
                      _latestOcrResult!['name'],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                  if (_latestOcrResult!['type'] != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.translate('ph_form_cat_label')}: ${_latestOcrResult!['type']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                  if (_latestOcrResult!['expiry'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${l10n.translate('ph_expiry_label')}:',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    Text(
                      _latestOcrResult!['expiry'],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                  if (_latestOcrResult!['batch'] != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.translate('ph_batch_label')}: ${_latestOcrResult!['batch']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                  if (_latestOcrResult!['manufacturer'] != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.translate('ph_mfr')}: ${_latestOcrResult!['manufacturer']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ],
              ),
            ),
          ),

        // Capture button
        Positioned(
          bottom: 32,
          left: 0,
          right: 0,
          child: Center(
            child: Column(
              children: [
                if (_latestOcrResult != null &&
                    _latestOcrResult!['suggestions'] != null &&
                    (_latestOcrResult!['suggestions'] as List).isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      alignment: WrapAlignment.center,
                      children: (_latestOcrResult!['suggestions'] as List<String>)
                          .map((suggestion) {
                        return ActionChip(
                          label: Text(suggestion),
                          backgroundColor: Colors.white,
                          onPressed: () {
                            setState(() {
                              _latestOcrResult!['name'] = suggestion;
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),

                // Manual Entry Shortcut if no OCR result
                if (_latestOcrResult == null && !_isCapturing)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: TextButton.icon(
                      onPressed: _enterManually,
                      icon: const Icon(Icons.keyboard, color: Colors.white70),
                      label: Text(l10n.translate('ph_manual_entry_details').split(' /')[0], style: const TextStyle(color: Colors.white70)),
                    ),
                  ),

                FloatingActionButton.extended(
                  onPressed: _isCapturing ? null : _captureAndEdit,
                  backgroundColor: _isCapturing ? Colors.grey : Colors.green,
                  icon: _isCapturing 
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.camera_alt),
                  label: Text(_isCapturing ? l10n.translate('ph_processing') : l10n.translate('ph_capture_scan')),
                ),
              ],
            ),
          ),
        ),

        // Processing indicator (overlay)
        if (_isCapturing)
          Positioned.fill(
            child: Container(
              color: Colors.black.withOpacity(0.3),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white),
                      const SizedBox(height: 16),
                      Text(
                        l10n.translate('ph_processing_image'),
                        style: const TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEditForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _cancelForm,
              ),
              Text(
                context.watch<L10nProvider>().translate('ph_edit_drug_details'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 20),
          
          TextField(
            controller: _nameController,
            decoration: InputDecoration(
              labelText: '${context.watch<L10nProvider>().translate('ph_drug_name_label')} *',
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.medication),
            ),
          ),
          const SizedBox(height: 12),
          
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: context.read<PharmacyProvider>().drugCategories.contains(_selectedDrugCategory) ? _selectedDrugCategory : (context.read<PharmacyProvider>().drugCategories.isNotEmpty ? context.read<PharmacyProvider>().drugCategories.first : 'Other'),
                  decoration: InputDecoration(
                    labelText: context.watch<L10nProvider>().translate('ph_drug_cat_label'),
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.category),
                  ),
                  items: context.read<PharmacyProvider>().drugCategories.map((type) => DropdownMenuItem(value: type, child: Text(type))).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _selectedDrugCategory = value;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () {
                   Navigator.push(context, MaterialPageRoute(builder: (context) => DrugCategoryManagementTab(isStandalone: true, pharmacy: context.read<PharmacyProvider>())));
                },
                icon: const Icon(Icons.settings),
                tooltip: context.watch<L10nProvider>().translate('ph_manage_drug_cats'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: context.read<PharmacyProvider>().formCategories.contains(_selectedFormType) ? _selectedFormType : (context.read<PharmacyProvider>().formCategories.isNotEmpty ? context.read<PharmacyProvider>().formCategories.first : 'Other'),
                  decoration: InputDecoration(
                    labelText: context.watch<L10nProvider>().translate('ph_form_cat_label'),
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.medication),
                  ),
                  items: context.read<PharmacyProvider>().formCategories.map((type) => DropdownMenuItem(value: type, child: Text(type))).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _selectedFormType = value;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () {
                   Navigator.push(context, MaterialPageRoute(builder: (context) => FormCategoryManagementTab(isStandalone: true, pharmacy: context.read<PharmacyProvider>())));
                },
                icon: const Icon(Icons.settings),
                tooltip: context.watch<L10nProvider>().translate('ph_manage_form_cats'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          
          TextField(
            controller: _expiryController,
            decoration: InputDecoration(
              labelText: context.watch<L10nProvider>().translate('ph_expiry_label'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.calendar_today),
              hintText: context.watch<L10nProvider>().translate('ph_date_format_hint'),
            ),
          ),
          const SizedBox(height: 12),
          
          TextField(
            controller: _batchController,
            decoration: InputDecoration(
              labelText: context.watch<L10nProvider>().translate('ph_batch_label'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.qr_code),
            ),
          ),
          const SizedBox(height: 12),
          
          TextField(
            controller: _manufacturerController,
            decoration: InputDecoration(
              labelText: context.watch<L10nProvider>().translate('ph_manufacturer_label'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.business),
            ),
          ),
          const SizedBox(height: 12),
          
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.watch<L10nProvider>().translate('ph_price_label'),
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.attach_money),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _quantityController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.watch<L10nProvider>().translate('ph_quantity_label'),
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.inventory),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: context.read<PharmacyProvider>().boxes.contains(_boxController.text) ? _boxController.text : null,
                  decoration: const InputDecoration(
                    labelText: 'Box / Container',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.inventory_2),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('None')),
                    ...context.read<PharmacyProvider>().boxes.map((box) => DropdownMenuItem(value: box, child: Text(box))),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _boxController.text = value ?? '';
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (context) => const AlertDialog(
                      title: Text('Manage Boxes'),
                      content: SizedBox(width: 400, height: 500, child: BoxManagementTab()),
                    ),
                  );
                },
                icon: const Icon(Icons.settings),
                tooltip: 'Manage Boxes',
              ),
            ],
          ),
          const SizedBox(height: 20),
          
          ElevatedButton.icon(
            onPressed: context.read<PermissionProvider>().canModifyData ? _saveDrug : null,
            icon: const Icon(Icons.save),
            label: const Text('Save Drug'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.all(16),
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Color _getConfidenceColor(double confidence) {
    if (confidence > 0.7) return Colors.green;
    if (confidence > 0.4) return Colors.orange;
    return Colors.red;
  }

  Widget _buildLanguageChip(String lang, String label) {
    final bool isSelected = _currentLanguage == lang;
    return GestureDetector(
      onTap: () => _switchLanguage(lang),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Colors.blue : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Future<void> _switchLanguage(String lang) async {
    if (_currentLanguage == lang) return;
    
    setState(() {
      _currentLanguage = lang;
      _isProcessing = true; // Show scanning/loading
    });
    
    // In a real scenario, we might show a downloading dialog here
    // For now, we update the service
    await _ocrService.setLanguage(lang);
    
    if (mounted) {
      setState(() {
        _isProcessing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Language switched to ${lang.toUpperCase()}')),
      );
    }
  }
}

class GudeaTab extends StatefulWidget {
  const GudeaTab({super.key});

  @override
  State<GudeaTab> createState() => _GudeaTabState();
}

class _GudeaTabState extends State<GudeaTab> with AutomaticKeepAliveClientMixin {
  final TextEditingController _searchController = TextEditingController();
  final scanner.MobileScannerController _scannerController = scanner.MobileScannerController();
  bool _isScannerActive = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  void _onSearch(GudeaProvider gudea) {
    if (_searchController.text.isNotEmpty) {
      gudea.search(_searchController.text);
    }
  }

  void _openWebView() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GudeaWebView(
          initialUrl: 'https://gudea.gov.iq/',
          onImport: (data) {
             if (data['batch'] != null && data['batch']!.isNotEmpty) {
               setState(() {
                 _searchController.text = data['batch']!;
               });
               // Auto search
               context.read<GudeaProvider>().search(data['batch']!);
               
               ScaffoldMessenger.of(context).showSnackBar(
                 SnackBar(content: Text('Imported: ${data['name'] ?? 'Unknown'} (Batch: ${data['batch']})'))
               );
             } else {
               ScaffoldMessenger.of(context).showSnackBar(
                 const SnackBar(content: Text('No batch number detected on page. Try navigating to a specific drug page.'))
               );
             }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final gudea = context.watch<GudeaProvider>();
    final pharmacy = context.watch<PharmacyProvider>();

    return Scaffold(
      backgroundColor: Colors.grey[50],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openWebView,
        icon: const Icon(Icons.public),
        label: Text(context.watch<L10nProvider>().translate('ph_open_portal')),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // Search Header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: Provider.of<L10nProvider>(context).translate('ph_enter_batch_hint'),
                          prefixIcon: const Icon(Icons.search, color: Colors.blue),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchController.clear();
                                    gudea.clearResults();
                                  },
                                )
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          filled: true,
                          fillColor: Colors.grey[100],
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
                        ),
                        onSubmitted: (_) => _onSearch(gudea),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () => _onSearch(gudea),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
                      child: Text(Provider.of<L10nProvider>(context).translate('search')),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(() => _isScannerActive = !_isScannerActive),
                      icon: Icon(_isScannerActive ? Icons.camera_alt : Icons.qr_code_scanner, color: _isScannerActive ? Colors.red : Colors.green),
                      label: Text(_isScannerActive ? Provider.of<L10nProvider>(context).translate('ph_close_scanner') : Provider.of<L10nProvider>(context).translate('ph_scan_gudea_qr'), style: TextStyle(color: _isScannerActive ? Colors.red : Colors.green)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_isScannerActive)
            Container(
              height: 250,
              width: double.infinity,
              color: Colors.black,
              child: scanner.MobileScanner(
                controller: _scannerController,
                onDetect: (capture) {
                  final List<scanner.Barcode> barcodes = capture.barcodes;
                  for (final barcode in barcodes) {
                    if (barcode.rawValue != null) {
                      String code = barcode.rawValue!;
                      // Check if it's the long hex string from Gudea
                      // For now, assume we use it as is or try to extract batch if possible
                      // The user said the app reads it without login.
                      setState(() {
                        _searchController.text = code;
                        _isScannerActive = false;
                      });
                      gudea.search(code);
                      break;
                    }
                  }
                },
              ),
            ),

          // Results Section
          Expanded(
            child: gudea.isLoading
                ? const Center(child: CircularProgressIndicator())
                : gudea.errorMessage != null
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.error_outline, size: 48, color: Colors.red),
                            const SizedBox(height: 16),
                            Text(gudea.errorMessage!, style: const TextStyle(color: Colors.red)),
                            const SizedBox(height: 8),
                            ElevatedButton(onPressed: () => _onSearch(gudea), child: Text(Provider.of<L10nProvider>(context).translate('ph_retry'))),
                          ],
                        ),
                      )
                    : gudea.searchResults.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.medical_services_outlined, size: 64, color: Colors.grey[200]),
                                const SizedBox(height: 16),
                                Text(Provider.of<L10nProvider>(context).translate('ph_no_gudea_results'), style: TextStyle(color: Colors.grey[400])),
                              ],
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: gudea.searchResults.length,
                            itemBuilder: (context, index) {
                              final drug = gudea.searchResults[index];
                              final product = drug['product'] ?? {};
                              final manufactory = product['manufactory'] ?? {};
                              
                              return Card(
                                margin: const EdgeInsets.only(bottom: 16),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                                elevation: 2,
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            height: 80,
                                            width: 80,
                                            decoration: BoxDecoration(
                                              color: Colors.grey[100],
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: product['main_photo'] != null
                                                ? Image.network(product['main_photo'], fit: BoxFit.contain)
                                                : const Icon(Icons.medication, size: 40, color: Colors.grey),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  product['trading_name'] ?? product['name'] ?? Provider.of<L10nProvider>(context).translate('unknown'),
                                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  product['name'] ?? '',
                                                  style: TextStyle(fontSize: 14, color: Colors.grey[600], fontStyle: FontStyle.italic),
                                                ),
                                                const SizedBox(height: 8),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: Colors.blue[50],
                                                    borderRadius: BorderRadius.circular(20),
                                                  ),
                                                  child: Text(
                                                    '${Provider.of<L10nProvider>(context).translate('ph_batch_label')}: ${drug['batch_num']}',
                                                    style: TextStyle(fontSize: 12, color: Colors.blue[800], fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const Divider(height: 24),
                                      _buildInfoRow(Icons.event, Provider.of<L10nProvider>(context).translate('ph_expiry_label'), drug['expire_date'] ?? 'N/A'),
                                      _buildInfoRow(Icons.business, Provider.of<L10nProvider>(context).translate('ph_manufacturer_label'), '${manufactory['name'] ?? 'N/A'} (${manufactory['country'] ?? ''})'),
                                      _buildInfoRow(Icons.layers, Provider.of<L10nProvider>(context).translate('ph_dosage_form'), product['dosage_form'] ?? 'N/A'),
                                      _buildInfoRow(Icons.inventory_2, Provider.of<L10nProvider>(context).translate('ph_pack_unit'), product['pack_unit'] ?? 'N/A'),
                                      const SizedBox(height: 16),
                                      SizedBox(
                                        width: double.infinity,
                                        child: ElevatedButton.icon(
                                          onPressed: context.read<PermissionProvider>().canModifyData ? () => _importToInventory(pharmacy, drug) : null,
                                          icon: const Icon(Icons.add_business),
                                          label: Text(Provider.of<L10nProvider>(context).translate('ph_import_local')),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.teal,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(vertical: 12),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                        ),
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
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey[400]),
          const SizedBox(width: 8),
          Text('$label: ', style: TextStyle(fontSize: 14, color: Colors.grey[600])),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  void _importToInventory(PharmacyProvider pharmacy, dynamic gudeaData) {
    final product = gudeaData['product'] ?? {};
    final manufactory = product['manufactory'] ?? {};
    
    // Parse expiry date if possible
    DateTime? expiry;
    if (gudeaData['expire_date'] != null) {
      expiry = DateTime.tryParse(gudeaData['expire_date']);
    }

    final newDrug = PharmacyDrug(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: product['trading_name'] ?? product['name'] ?? Provider.of<L10nProvider>(context).translate('ph_imported_drug_label'),
      category: 'Other',
      formCategory: product['dosage_form'] ?? 'Other',
      batchNumber: gudeaData['batch_num'],
      manufacturer: manufactory['name'],
      expirationDate: expiry,
      sellingPrice: 0.0,
      quantity: 0,
      strength: product['dosage_form'], // Use dosage form as fallback for strength if not separate
      // We can also store the Gudea image URL in a custom field if we had one, 
      // but for now we'll just populate what we can.
    );

    showDialog(
      context: context,
      builder: (context) => _DrugEditDialog(pharmacy: pharmacy, drug: newDrug),
    );
  }
}

class PendingRequestsTab extends StatefulWidget {
  final TabController tabController;
  const PendingRequestsTab({super.key, required this.tabController});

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
              // Switch to Sales Tab (Index 1)
              widget.tabController.animateTo(1);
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
  final scanner.MobileScannerController _cameraController = scanner.MobileScannerController();

  bool _isCameraActive = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    _cameraController.dispose();
    super.dispose();
  }

  void _addToCart(PharmacyDrug drug, int quantity, PharmacyProvider pharmacy) {
    final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
    final existingItemIndex = cart.indexWhere((item) => item.drugId == drug.id);

    if (existingItemIndex != -1) {
      final existing = cart[existingItemIndex];
      final newQty = existing.quantity + quantity;
      cart[existingItemIndex] = TransactionItem(
        drugId: drug.id,
        drugName: drug.name,
        quantity: newQty,
        pricePerUnit: drug.sellingPrice,
        subtotal: newQty * drug.sellingPrice,
      );
    } else {
      cart.add(TransactionItem(
        drugId: drug.id,
        drugName: drug.name,
        quantity: quantity,
        pricePerUnit: drug.sellingPrice,
        subtotal: quantity * drug.sellingPrice,
      ));
    }
    pharmacy.updateCurrentSessionCart(cart);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(Provider.of<L10nProvider>(context).translate('ph_added_to_cart').replaceFirst('{name}', drug.name))),
    );
  }

  void _processCheckout(BuildContext context, PharmacyProvider pharmacy) {
    final session = pharmacy.currentSession;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(Provider.of<L10nProvider>(context).translate('ph_confirm_sale')),
        content: Text('${Provider.of<L10nProvider>(context).translate('patient')}: ${session.patientName}\n${Provider.of<L10nProvider>(context).translate('ph_total')}: \$${session.cart.fold(0.0, (sum, item) => sum + item.subtotal).toStringAsFixed(2)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              final total = session.cart.fold(0.0, (sum, item) => sum + item.subtotal);
              pharmacy.recordSale(session.cart, customerName: session.patientName);
              
              // Record in CostProvider for departmental finances
              final costId = DateTime.now().millisecondsSinceEpoch.toString() + "_pharmacy";
              final cost = Cost(
                id: costId,
                patientId: "pharmacy_sale", // Generic or specific patient if available
                serviceName: "Pharmacy: Sale for ${session.patientName}",
                totalAmount: total,
                paidAmount: total, // Assuming cash/direct pay for now
                date: DateTime.now(),
                department: 'Pharmacy',
              );
              context.read<CostProvider>().addCost(cost);

              pharmacy.removeSession(pharmacy.currentSessionIndex);
              Navigator.pop(context);
              
              // Show success snackbar with print option
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(Provider.of<L10nProvider>(context).translate('ph_sale_recorded')),
                  action: SnackBarAction(
                    label: 'PRINT',
                    onPressed: () {
                      final details = session.cart.map((item) => {
                        'name': item.drugName,
                        'qty': 'x${item.quantity}',
                      }).toList();
                      _printAccountantReceipt(context, cost, session.patientName, details);
                    },
                  ),
                ),
              );
            },
            child: Text(Provider.of<L10nProvider>(context).translate('confirm')),
          ),
        ],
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
                          // Camera Toggle
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              color: _isCameraActive ? Colors.green.withOpacity(0.1) : Colors.grey[100],
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                Transform.scale(
                                  scale: 0.7,
                                  child: CupertinoSwitch(
                                    value: _isCameraActive,
                                    activeColor: Colors.green,
                                    onChanged: (val) => setState(() => _isCameraActive = val),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _isCameraActive 
                                    ? context.watch<L10nProvider>().translate('ph_scan_on') 
                                    : context.watch<L10nProvider>().translate('ph_scan_off'), 
                                  style: TextStyle(fontSize: 12, color: _isCameraActive ? Colors.green[700] : Colors.grey[700], fontWeight: FontWeight.bold)
                                ),
                              ],
                            ),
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
                
                // Camera Section (Conditional)
                if (_isCameraActive)
                  Container(
                    height: 250,
                    width: double.infinity,
                    color: Colors.black,
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: (!kIsWeb && Platform.isWindows) 
                        ? WindowsBarcodeScanner(
                            onDetect: (value) {
                              if (value != null) {
                                 final drug = pharmacy.drugs.firstWhere(
                                   (d) => d.barcode == value,
                                   orElse: () => PharmacyDrug(id: '', name: '', category: '', formCategory: '', sellingPrice: 0, quantity: 0),
                                 );
                                 
                                 setState(() => _isCameraActive = false);
                                 _showFilteredDrugBrowser(
                                   context,
                                   pharmacy,
                                   scannedBarcode: value,
                                   highlightDrugId: drug.id.isNotEmpty ? drug.id : null,
                                 );
                              }
                            },
                            onClose: () => setState(() => _isCameraActive = false),
                          )
                        : Stack(
                        children: [
                          scanner.MobileScanner(
                            controller: _cameraController,
                            onDetect: (capture) {
                              final List<scanner.Barcode> barcodes = capture.barcodes;
                              for (final barcode in barcodes) {
                                if (barcode.rawValue != null) {
                                   final drug = pharmacy.drugs.firstWhere(
                                     (d) => d.barcode == barcode.rawValue,
                                     orElse: () => PharmacyDrug(id: '', name: '', category: '', formCategory: '', sellingPrice: 0, quantity: 0),
                                   );
                                   
                                   setState(() => _isCameraActive = false);
                                   _showFilteredDrugBrowser(
                                     context,
                                     pharmacy,
                                     scannedBarcode: barcode.rawValue,
                                     highlightDrugId: drug.id.isNotEmpty ? drug.id : null,
                                   );
                                   break;
                                }
                              }
                            },
                          ),
                          Positioned(
                            bottom: 10,
                            right: 10,
                            child: IconButton(
                              icon: const Icon(Icons.flash_on, color: Colors.white),
                              onPressed: () => _cameraController.toggleTorch(),
                            ),
                          ),
                        ],
                      ),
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
                              if (!_isCameraActive)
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
                                    child: Text('${item.quantity}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal)),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(item.drugName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        Text('\$${item.pricePerUnit.toStringAsFixed(2)} / unit', style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text('\$${item.subtotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.teal)),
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
                          Text('\$${total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.teal)),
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
    final qtyController = TextEditingController(text: item.quantity.toString());
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item.drugName),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: context.watch<L10nProvider>().translate('ph_quantity'), border: const OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
              cart.removeAt(index);
              pharmacy.updateCurrentSessionCart(cart);
              Navigator.pop(context);
            } : null,
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(context.watch<L10nProvider>().translate('ph_remove_cart')),
          ),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              final newQty = int.tryParse(qtyController.text) ?? item.quantity;
              if (newQty > 0) {
                 final cart = List<TransactionItem>.from(pharmacy.currentSession.cart);
                 cart[index] = TransactionItem(
                   drugId: item.drugId,
                   drugName: item.drugName,
                   quantity: newQty,
                   pricePerUnit: item.pricePerUnit,
                   subtotal: newQty * item.pricePerUnit,
                 );
                 pharmacy.updateCurrentSessionCart(cart);
                 Navigator.pop(context);
              }
            } : null,
            child: const Text('Update'),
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


class FocusAreaPainter extends CustomPainter {
  final Rect area;
  
  FocusAreaPainter({required this.area});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    final rect = Rect.fromLTRB(
      area.left * size.width,
      area.top * size.height,
      area.right * size.width,
      area.bottom * size.height,
    );

    // Draw four angles
    const cornerSize = 30.0;
    
    // Top Left
    canvas.drawLine(Offset(rect.left, rect.top), Offset(rect.left + cornerSize, rect.top), paint);
    canvas.drawLine(Offset(rect.left, rect.top), Offset(rect.left, rect.top + cornerSize), paint);
    
    // Top Right
    canvas.drawLine(Offset(rect.right, rect.top), Offset(rect.right - cornerSize, rect.top), paint);
    canvas.drawLine(Offset(rect.right, rect.top), Offset(rect.right, rect.top + cornerSize), paint);
    
    // Bottom Left
    canvas.drawLine(Offset(rect.left, rect.bottom), Offset(rect.left + cornerSize, rect.bottom), paint);
    canvas.drawLine(Offset(rect.left, rect.bottom), Offset(rect.left, rect.bottom - cornerSize), paint);
    
    // Bottom Right
    canvas.drawLine(Offset(rect.right, rect.bottom), Offset(rect.right - cornerSize, rect.bottom), paint);
    canvas.drawLine(Offset(rect.right, rect.bottom), Offset(rect.right, rect.bottom - cornerSize), paint);

    // Darken exterior
    final outsidePaint = Paint()..color = Colors.black.withOpacity(0.4);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, rect.top), outsidePaint); // Top
    canvas.drawRect(Rect.fromLTRB(0, rect.bottom, size.width, size.height), outsidePaint); // Bottom
    canvas.drawRect(Rect.fromLTRB(0, rect.top, rect.left, rect.bottom), outsidePaint); // Left
    canvas.drawRect(Rect.fromLTRB(rect.right, rect.top, size.width, rect.bottom), outsidePaint); // Right
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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

class AlertsTab extends StatelessWidget {
  const AlertsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final List<PharmacyDrug> sortedDrugs = List.from(pharmacy.drugs);
    sortedDrugs.sort((a, b) {
      // Primary sort by box (using master list order)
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
    final lowStock = sortedDrugs.where((d) => d.isLowStock).toList();
    final expiring = sortedDrugs.where((d) => d.isExpiringSoon).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (lowStock.isNotEmpty) ...[
          Text(context.watch<L10nProvider>().translate('ph_low_stock'), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ...lowStock.map((d) => ListTile(title: Text(d.name), subtitle: Text('Qty: ${d.quantity}'))),
          const Divider(),
        ],
        if (expiring.isNotEmpty) ...[
          Text(context.watch<L10nProvider>().translate('ph_expiring_soon'), style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold)),
          ...expiring.map((d) => ListTile(title: Text(d.name), subtitle: Text('Exp: ${DateFormat('yyyy-MM-dd').format(d.expirationDate!)}'))),
        ],
        if (lowStock.isEmpty && expiring.isEmpty)
          Center(child: Padding(padding: const EdgeInsets.only(top: 100), child: Text(context.watch<L10nProvider>().translate('ph_no_alerts')))),
      ],
    );
  }
}

class HistoryTab extends StatelessWidget {
  const HistoryTab({super.key});

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          color: Colors.blue.shade900, // Helper for dark blue
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _StatCard(label: context.watch<L10nProvider>().translate('ph_total_income'), amount: pharmacy.totalIncome, color: Colors.greenAccent),
              _StatCard(label: context.watch<L10nProvider>().translate('ph_total_expenses'), amount: pharmacy.totalExpenses, color: Colors.orangeAccent),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: pharmacy.transactions.length,
            itemBuilder: (context, index) {
              final tx = pharmacy.transactions[index];
              final isSale = tx.type == TransactionType.sale;
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ExpansionTile(
                  leading: Icon(isSale ? Icons.arrow_upward : Icons.arrow_downward, color: isSale ? Colors.green : Colors.red),
                  title: Text('${isSale ? context.watch<L10nProvider>().translate('ph_sale') : context.watch<L10nProvider>().translate('ph_purchase')} - \$${tx.totalAmount.toStringAsFixed(2)}'),
                  subtitle: Text(DateFormat('yyyy-MM-dd HH:mm').format(tx.date)),
                  children: tx.items.map((it) => ListTile(title: Text(it.drugName), subtitle: Text('${it.quantity} ${context.watch<L10nProvider>().translate('ph_units')}'), trailing: Text('\$${it.subtotal.toStringAsFixed(2)}'))).toList(),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;
  const _StatCard({required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        Text('\$${amount.toStringAsFixed(0)}', style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.bold)),
      ],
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

class SmartAddScreen extends StatelessWidget {
  const SmartAddScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.watch<L10nProvider>().translate('ph_smart_drug_add_title')),
        backgroundColor: Colors.purple,
        foregroundColor: Colors.white,
      ),
      body: const SmartAddTab(),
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
