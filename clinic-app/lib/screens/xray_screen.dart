import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/xray_provider.dart';
import '../providers/permission_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/number_formatter.dart';
import '../models/xray_type.dart';
import '../models/xray_request.dart';
import '../models/patient.dart';
import '../widgets/xray_selectors.dart';
import 'package:intl/intl.dart';
import '../providers/patient_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image/image.dart' as img;
import '../providers/router_provider.dart';
import '../widgets/dicom_viewer_widget.dart';
import '../widgets/pdf_zoom_viewer_widget.dart';
import '../widgets/health_beauty_loading.dart';

class XRayScreen extends StatefulWidget {
  const XRayScreen({super.key});

  @override
  State<XRayScreen> createState() => _XRayScreenState();
}
class _XRayScreenState extends State<XRayScreen> {
  String? _selectedCategory;
  late TextEditingController _searchController; // Changed to late

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(); 
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
   Widget build(BuildContext context) {
    final xrayProvider = context.watch<XRayProvider>();
    final l10n = context.watch<L10nProvider>();

    final permissions = context.watch<PermissionProvider>();

    if (xrayProvider.isLoading) {
      return const HealthBeautyLoading();
    }

    final allTabs = [
      {'title': l10n.translate('catalog') ?? 'Catalog', 'perm': 'xray_tabs_catalog', 'widget': _buildCatalogTab(xrayProvider, l10n)},
      {
        'title': l10n.translate('xr_pending'), 
        'perm': 'xray_tabs_pending', 
        'widget': _buildPendingRequests(xrayProvider, l10n),
        'count': xrayProvider.pendingRequests.length
      },
      {'title': l10n.translate('xr_completed'), 'perm': 'xray_tabs_completed', 'widget': _buildCompletedRequests(xrayProvider, l10n)},
    ];

    final availableTabs = allTabs.where((tab) {
      if (!permissions.canAccess('x_ray')) return false;
      return permissions.canAccess(tab['perm'] as String);
    }).toList();

    if (availableTabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.translate('x_ray'))),
        body: Center(child: Text(l10n.translate('access_denied'))),
      );
    }

    return DefaultTabController(
      key: ValueKey(availableTabs.length),
      length: availableTabs.length,
      child: WillPopScope(
        onWillPop: () async {
          if (_selectedCategory != null) {
            setState(() => _selectedCategory = null);
            return false;
          }
          return true;
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              xrayProvider.filterDate != null 
                ? DateFormat('yyyy-MM-dd').format(xrayProvider.filterDate!)
                : (_selectedCategory != null ? l10n.translate('xr_cat_$_selectedCategory') : l10n.translate('x_ray')),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            leading: _selectedCategory != null
                ? IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => _selectedCategory = null),
                  )
                : null,
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
            centerTitle: true,
            actions: [
              IconButton(
                icon: const Icon(Icons.calendar_month),
                onPressed: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: xrayProvider.filterDate ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (date != null) xrayProvider.setFilterDate(date);
                },
              ),
              IconButton(
                icon: const Icon(Icons.today),
                onPressed: () => xrayProvider.setFilterDate(DateTime.now()),
              ),
              if (xrayProvider.filterDate != null)
                IconButton(
                  icon: const Icon(Icons.filter_list_off),
                  onPressed: () => xrayProvider.setFilterDate(null),
                ),
               if (_selectedCategory != null)
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: context.watch<PermissionProvider>().canModifyData 
                    ? () => _showAddTypeDialog(context, xrayProvider, _selectedCategory!)
                    : null,
                ),
            ],
            bottom: TabBar(
              isScrollable: true,
              indicatorColor: Colors.white,
              indicatorWeight: 3,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              unselectedLabelStyle: const TextStyle(fontSize: 14),
              tabs: availableTabs.map((t) => Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                     Text(t['title'] as String),
                     if (t.containsKey('count') && (t['count'] as int) > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            t['count'].toString(),
                            style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                        ),
                     ],
                  ],
                ),
              )).toList(),
            ),
          ),
          body: TabBarView(
            children: availableTabs.map((t) => t['widget'] as Widget).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogTab(XRayProvider xrayProvider, L10nProvider l10n) {
    return Column(
      children: [
        _buildSearchBar(xrayProvider, l10n),
        if (_selectedCategory != null) _buildFilterBar(xrayProvider, l10n),
        Expanded(
          child: _selectedCategory == null
              ? _buildCategoryGrid(xrayProvider, l10n)
              : _buildTypeList(xrayProvider, l10n),
        ),
      ],
    );
  }

  Widget _buildSearchBar(XRayProvider provider, L10nProvider l10n) {
    return Container(
      padding: const EdgeInsets.all(16),
      color: Colors.indigo.shade50,
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: l10n.translate('search') ?? 'Search X-Ray types...',
          prefixIcon: const Icon(Icons.search),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
        ),
        onChanged: (val) => provider.setSearchQuery(val),
      ),
    );
  }

  Widget _buildFilterBar(XRayProvider provider, L10nProvider l10n) {
    final modalities = provider.modalities;
    return Container(
      height: 44, // Reduced height
      padding: const EdgeInsets.symmetric(vertical: 4), // Reduced vertical padding
      color: Colors.indigo.shade50.withOpacity(0.5),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8), // Reduced horizontal padding
        itemCount: modalities.length,
        itemBuilder: (context, index) {
          final mod = modalities[index];
          final isSelected = provider.selectedModality == mod;
          return Padding(
            padding: const EdgeInsets.only(right: 4), // Reduced spacing between chips
            child: FilterChip(
              label: Text(l10n.translate('xr_mod_$mod'), style: const TextStyle(fontSize: 12)), // Smaller text
              selected: isSelected,
              onSelected: (val) => provider.setModality(mod),
              selectedColor: Colors.indigo.shade100,
              checkmarkColor: Colors.indigo,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0), // Compact chip padding
            ),
          );
        },
      ),
    );
  }

  Widget _buildCategoryGrid(XRayProvider provider, L10nProvider l10n) {
    final categories = provider.categories.where((c) => c != 'All').toList();
    
    return GridView.builder(
      padding: const EdgeInsets.all(2),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 5, // Even more columns
        childAspectRatio: 1.0, 
        crossAxisSpacing: 2,
        mainAxisSpacing: 2,
      ),
      itemCount: categories.length,
      itemBuilder: (context, index) {
        final cat = categories[index];
        return _buildCategoryCard(
          context,
          l10n.translate('xr_cat_$cat'),
          _getIconForCategory(cat),
          _getColorForCategory(cat),
          () => setState(() => _selectedCategory = cat),
        );
      },
    );
  }
  Widget _buildTypeList(XRayProvider provider, L10nProvider l10n) {
    final types = provider.filteredTypes.where((t) => t.category == _selectedCategory).toList();

    if (types.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              l10n.translate('xr_no_types_found'),
              style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: types.length,
      itemBuilder: (context, index) {
        final type = types[index];
        return Card(
          elevation: 2,
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            title: Text(l10n.translate(type.name), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.indigo.shade50,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        l10n.translate('xr_mod_${type.modality}'),
                        style: TextStyle(
                          fontSize: 10, 
                          color: Colors.indigo.shade700, 
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        type.views.join(', '),
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            trailing: IconButton(
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: context.read<PermissionProvider>().canModifyData 
                ? () => _showEditTypeDialog(context, provider, type)
                : null,
            ),
            onTap: () => _handleTypeSelection(context, type),
          ),
        );
      },
    );
  }

  Widget _buildPendingRequests(XRayProvider provider, L10nProvider l10n) {
    final requests = provider.pendingRequests;

    if (requests.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.assignment_turned_in_outlined, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(l10n.translate('xr_no_pending_requests'), style: const TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: requests.length,
      itemBuilder: (context, index) {
        final req = requests[index];
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          child: ExpansionTile(
            leading: CircleAvatar(
              backgroundColor: Colors.indigo.shade50,
              child: Icon(Icons.person_outline, size: 20, color: Colors.indigo.shade700),
            ),
            title: Text(req.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${req.xrayTypeName} | ${DateFormat('HH:mm').format(req.date)}'),
                if (req.isManualSend)
                   Text(
                    l10n.translate('sent_manually'),
                    style: const TextStyle(color: Colors.orange, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  if (req.paymentStatus == 'paid')
                    Text(
                      l10n.translate('paid') ?? 'PAID',
                      style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12),
                    )
                  else if (req.paymentStatus == 'partial')
                    Text(
                      l10n.translate('partially_paid') ?? 'PARTIAL PAID',
                      style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
              ],
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildRequestDetail(l10n.translate('desc_category'), req.category),
                    _buildRequestDetail(l10n.translate('xr_modality'), req.modality),
                    if (req.side != null) _buildRequestDetail(l10n.translate('xr_side'), req.side!),
                    if (req.arch != null) _buildRequestDetail(l10n.translate('xr_arch'), req.arch!),
                    if (req.teeth != null && req.teeth!.isNotEmpty)
                      _buildRequestDetail(l10n.translate('xr_teeth'), req.teeth!.join(', ')),
                    if (req.withReport)
                      _buildRequestDetail(l10n.translate('report'), l10n.translate('requested'), color: Colors.indigo, fontWeight: FontWeight.bold),
                    _buildRequestDetail(l10n.translate('xr_total_cost'), '\$${req.totalPrice.toStringAsFixed(2)}', fontWeight: FontWeight.bold),
                    if (req.notes.isNotEmpty) _buildRequestDetail(l10n.translate('xr_notes'), req.notes),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: context.read<PermissionProvider>().canModifyData 
                              ? () => provider.deleteRequest(req.id)
                              : null,
                            icon: const Icon(Icons.delete_outline),
                            label: Text(l10n.translate('cancel')),
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: context.read<PermissionProvider>().canModifyData 
                              ? () => _fulfillRequest(context, provider, req)
                              : null,
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: Text(l10n.translate('xr_completed')),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.indigo,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 32), // Correct way to set height
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (!req.sentToAccountant)
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: context.read<PermissionProvider>().canModifyData 
                            ? () => _showPricingDialog(context, provider, req)
                            : null,
                          icon: const Icon(Icons.account_balance_wallet_outlined),
                          label: Text(l10n.translate('send_to_accountant')),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.teal,
                            side: const BorderSide(color: Colors.teal),
                            minimumSize: const Size(0, 32), // Correct way to set height
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.teal.shade50,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.teal.shade200),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.check_circle_outline, size: 16, color: Colors.teal),
                            const SizedBox(width: 8),
                            Text(
                              l10n.translate('sent_to_accountant'),
                              style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.bold),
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

  Future<void> _showPricingDialog(BuildContext context, XRayProvider provider, XRayRequest request) async {
    final l10n = context.read<L10nProvider>();
    
    // Find matching XRayType for base prices
    final xrayType = provider.xrayTypes.firstWhere(
      (t) => t.id == request.xrayTypeId,
      orElse: () => const XRayType(id: '', name: '', category: '', modality: ''),
    );

    double basePrice = xrayType.basePrice;
    if (request.withReport) {
      basePrice += xrayType.reportPrice;
    }

    final TextEditingController priceController = TextEditingController(text: formatCurrency(basePrice));
    final TextEditingController discountController = TextEditingController(text: '0');
    final TextEditingController finalPriceController = TextEditingController(text: formatCurrency(basePrice));

    void calculateFinal() {
      double p = CurrencyInputFormatter.parse(priceController.text);
      double d = CurrencyInputFormatter.parse(discountController.text);
      finalPriceController.text = NumberFormat('#,###.##').format(p - d);
    }

    void calculateDiscount() {
      double p = CurrencyInputFormatter.parse(priceController.text);
      double fp = CurrencyInputFormatter.parse(finalPriceController.text);
      discountController.text = NumberFormat('#,###.##').format(p - fp);
    }

    return showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          void adjustPrice(double delta) {
            double p = CurrencyInputFormatter.parse(priceController.text);
            p += delta;
            if (p < 0) p = 0;
            priceController.text = formatCurrency(p);
            calculateFinal();
            setState(() {});
          }

          void setPreset(double val) {
            priceController.text = formatCurrency(val);
            calculateFinal();
            setState(() {});
          }

          return AlertDialog(
            title: Text(l10n.translate('send_to_accountant') ?? 'Send to Accountant'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: priceController,
                          inputFormatters: [CurrencyInputFormatter()],
                          decoration: InputDecoration(
                            labelText: l10n.translate('base_price') ?? 'Base Price',
                            prefixText: '\$',
                          ),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) {
                            calculateFinal();
                            setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline, color: Colors.teal),
                            onPressed: () => adjustPrice(1000),
                            tooltip: '+1000',
                          ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                            onPressed: () => adjustPrice(-1000),
                            tooltip: '-1000',
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [5000, 10000, 20000, 25000].map((val) {
                      return ActionChip(
                        label: Text(formatCurrency(val.toDouble())),
                        onPressed: () => setPreset(val.toDouble()),
                        backgroundColor: Colors.teal.shade50,
                        labelStyle: const TextStyle(fontSize: 12, color: Colors.teal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: discountController,
                    inputFormatters: [CurrencyInputFormatter()],
                    decoration: InputDecoration(
                      labelText: l10n.translate('discount') ?? 'Discount',
                      prefixText: '\$',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) {
                      calculateFinal();
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: finalPriceController,
                    inputFormatters: [CurrencyInputFormatter()],
                    decoration: InputDecoration(
                      labelText: l10n.translate('final_price') ?? 'Final Price',
                      prefixText: '\$',
                      labelStyle: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) {
                      calculateDiscount();
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
            actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel') ?? 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final finalPrice = CurrencyInputFormatter.parse(finalPriceController.text);
              final discount = CurrencyInputFormatter.parse(discountController.text);
              final bPrice = CurrencyInputFormatter.parse(priceController.text);

              final updated = request.copyWith(
                sentToAccountant: true,
                sentToAccountantDate: DateTime.now(),
                totalPrice: finalPrice,
                basePrice: bPrice,
                discount: discount,
              );
              provider.updateRequest(updated);
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
            child: Text(l10n.translate('confirm') ?? 'Confirm'),
          ),
        ],
      );
    },
  ),
);
  }


  Widget _buildRequestDetail(String label, String value, {Color? color, FontWeight? fontWeight}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 13, color: color, fontWeight: fontWeight)),
          ),
        ],
      ),
    );
  }

  Future<File?> _pickDiagnosticFile(BuildContext context) async {
    return await showModalBottomSheet<File>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Text(Provider.of<L10nProvider>(context).translate('xr_complete_diagnostic'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _buildSourceOption(
                    context, 
                    icon: Icons.camera_alt, 
                    label: Provider.of<L10nProvider>(context).translate('ph_camera'), 
                    color: Colors.blue, 
                    onTap: () async {
                      final picker = ImagePicker();
                      final XFile? image = await picker.pickImage(source: ImageSource.camera);
                      if (image != null) Navigator.pop(context, File(image.path));
                    }
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildSourceOption(
                    context, 
                    icon: Icons.image, 
                    label: Provider.of<L10nProvider>(context).translate('ph_gallery'), 
                    color: Colors.green, 
                    onTap: () async {
                      final picker = ImagePicker();
                      final XFile? image = await picker.pickImage(source: ImageSource.gallery);
                      if (image != null) Navigator.pop(context, File(image.path));
                    }
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildSourceOption(
              context, 
              icon: Icons.attach_file, 
              label: Provider.of<L10nProvider>(context).translate('xr_upload_doc_hint'), 
              color: Colors.orange, 
              onTap: () async {
                final result = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: ['pdf', 'dcm', 'zip'],
                );
                if (result != null && result.files.single.path != null) {
                  Navigator.pop(context, File(result.files.single.path!));
                }
              }
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceOption(BuildContext context, {required IconData icon, required String label, required Color color, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 8),
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Future<void> _fulfillRequest(BuildContext context, XRayProvider provider, XRayRequest request) async {
    // Check payment status before allowing completion
    if (request.paymentStatus != 'paid') {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.read<L10nProvider>().translate('payment_required_error') ?? 'Payment must be completed before sending to doctor'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    // Option to send manually check
    bool manualSend = false;
    
    final bool? mode = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Provider.of<L10nProvider>(ctx).translate('complete_request_mode') ?? 'Completion Mode'),
        content: Text(Provider.of<L10nProvider>(ctx).translate('complete_request_mode_desc') ?? 'How would you like to complete this request?'),
        actions: [
            TextButton(
            onPressed: () => Navigator.pop(ctx, false), // Manual
            child: Text(Provider.of<L10nProvider>(ctx).translate('send_manually') ?? 'Send Manually (No Attachments)'),
            ),
            ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true), // With Files
            child: Text(Provider.of<L10nProvider>(ctx).translate('attach_results') ?? 'Attach Results & Complete'),
            ),
        ],
      ),
    );

    if (mode == null) return;
    manualSend = !mode;

    List<File> selectedFiles = [];
    
    if (!manualSend) {
        // Initial pick
        final File? firstFile = await _pickDiagnosticFile(context);
        if (firstFile == null) return;
        selectedFiles.add(firstFile);
    }

    if (!context.mounted) return;

    final TextEditingController notesController = TextEditingController();
    
    final bool? result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(Provider.of<L10nProvider>(context).translate('xr_complete_request')),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.4),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: selectedFiles.length,
                      itemBuilder: (context, index) {
                        final file = selectedFiles[index];
                        final isImage = ['.jpg', '.jpeg', '.png'].contains(p.extension(file.path).toLowerCase());
                        
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: InkWell(
                              onTap: () => _openFile(context, file.path, selectedFiles.map((f) => f.path).toList()),
                              child: SizedBox(width: 40, height: 40, child: _buildFilePreview(file, patientId: request.patientId, small: true))
                            ),
                            title: Text(p.basename(file.path), style: const TextStyle(fontSize: 12), maxLines: 1),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isImage)
                                  IconButton(
                                    icon: const Icon(Icons.edit, size: 20),
                                    onPressed: () async {
                                      final edited = await _editImage(context, file);
                                      if (edited != null) setDialogState(() => selectedFiles[index] = edited);
                                    },
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.cached, size: 20),
                                  onPressed: () async {
                                    final replacement = await _pickDiagnosticFile(context);
                                    if (replacement != null) setDialogState(() => selectedFiles[index] = replacement);
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                  onPressed: () => setDialogState(() => selectedFiles.removeAt(index)),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!manualSend)
                    TextButton.icon(
                        onPressed: () async {
                        final more = await _pickDiagnosticFile(context);
                        if (more != null) setDialogState(() => selectedFiles.add(more));
                        },
                        icon: const Icon(Icons.add),
                        label: Text(Provider.of<L10nProvider>(context).translate('xr_add_more_files')),
                    ),
                  const Divider(),
                  TextField(
                    controller: notesController,
                    decoration: InputDecoration(
                      labelText: Provider.of<L10nProvider>(context).translate('xr_technician_notes'),
                      hintText: Provider.of<L10nProvider>(context).translate('xr_technician_notes_hint'),
                      border: const OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
              ElevatedButton(
                onPressed: ((selectedFiles.isEmpty && !manualSend) || !context.read<PermissionProvider>().canModifyData) ? null : () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white),
                child: Text(Provider.of<L10nProvider>(context).translate('xr_complete_save')),
              ),
            ],
          );
        }
      ),
    );

    if (result == true) {
      final patientProvider = context.read<PatientProvider>();
      final router = context.read<RouterProvider>();
      
      // Save to patient radiographs
      await patientProvider.addRadiographs(
        request.patientId, 
        selectedFiles.map((f) => f.path).toList(), 
        tags: request.teeth?.map((t) => t.toString()).toList(),
        router: router
      );
      
      // Mark request as completed in XRayProvider
      final updatedReq = request.copyWith(
        status: 'completed',
        resultFilePaths: selectedFiles.map((f) => f.path).toList(),
        technicianNotes: notesController.text,
        isManualSend: manualSend,
        manualSendNotes: manualSend ? notesController.text : null,
      );

      await provider.updateRequest(updatedReq);
      
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.read<L10nProvider>().translate('xr_fulfilled_message').replaceFirst('{count}', manualSend ? 'Manual' : selectedFiles.length.toString()))),
      );
    }
  }

  Future<File?> _editImage(BuildContext context, File file) async {
    // Show a small choice or just go straight to cropper
    // Let's add a "Rotate" option too
    final bool? rotate = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(Provider.of<L10nProvider>(context).translate('xr_edit_image')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(Provider.of<L10nProvider>(context).translate('xr_crop'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(Provider.of<L10nProvider>(context).translate('xr_rotate_90'))),
        ],
      ),
    );

    if (rotate == null) return null;

    if (rotate) {
      // Rotate 90 degrees using image package
      try {
        final bytes = await file.readAsBytes();
        // Use the alias because of potential conflicts
        final image = img.decodeImage(bytes);
        if (image == null) return null;
        
        final rotated = img.copyRotate(image, angle: 90);
        final rotatedFile = File('${file.path}_rotated.jpg');
        await rotatedFile.writeAsBytes(img.encodeJpg(rotated));
        return rotatedFile;
      } catch (e) {
        debugPrint('Rotation error: $e');
        return null;
      }
    } else {
      // Crop
      final cropped = await ImageCropper().cropImage(
        sourcePath: file.path,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop Diagnostic',
            toolbarColor: Colors.indigo,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false,
          ),
          IOSUiSettings(title: 'Crop Diagnostic'),
        ],
      );
      if (cropped != null) return File(cropped.path);
    }
    return null;
  }

  Widget _buildFilePreview(File file, {required String patientId, bool small = false}) {
    final fileName = p.basename(file.path);
    final ext = p.extension(file.path).toLowerCase();

    return FutureBuilder<bool>(
      future: file.exists(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(width: small ? 60 : 100, height: small ? 60 : 100, color: Colors.grey.shade100);
        }

        final exists = snapshot.data ?? false;

        if (!exists) {
          // File missing locally, attempt to download from MikroTik
          return FutureBuilder<File?>(
            future: _downloadFromRouter(context, patientId, fileName),
            builder: (context, downloadSnapshot) {
              if (downloadSnapshot.connectionState == ConnectionState.waiting) {
                return SizedBox(
                  width: small ? 60 : 100,
                  height: small ? 60 : 100,
                  child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
              }
              if (downloadSnapshot.hasData && downloadSnapshot.data != null) {
                return _buildValidPreview(downloadSnapshot.data!, ext, small);
              }
              return Container(
                width: small ? 60 : 100,
                height: small ? 60 : 100,
                color: Colors.red.shade50,
                child: const Icon(Icons.cloud_off, color: Colors.red, size: 20),
              );
            },
          );
        }

        return _buildValidPreview(file, ext, small);
      },
    );
  }

  Future<File?> _downloadFromRouter(BuildContext context, String patientId, String fileName) async {
    final router = context.read<RouterProvider>();
    if (!router.isConnected) return null;
    
    final remotePath = 'xrays/$patientId/$fileName';
    return await router.downloadFile(remotePath, fileName);
  }

  Widget _buildValidPreview(File file, String ext, bool small) {
    if (['.jpg', '.jpeg', '.png'].contains(ext)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.file(file, height: small ? 60 : 150, width: small ? 60 : double.infinity, fit: BoxFit.cover),
      );
    }

    IconData icon;
    Color color;
    if (ext == '.pdf') { icon = Icons.picture_as_pdf; color = Colors.red; }
    else if (ext == '.dcm') { icon = Icons.settings_overscan; color = Colors.indigo; }
    else if (ext == '.zip') { icon = Icons.folder_zip; color = Colors.orange; }
    else { icon = Icons.insert_drive_file; color = Colors.grey; }

    return Container(
      height: small ? 60 : 150,
      width: small ? 60 : double.infinity,
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(small ? 4 : 8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: small ? 20 : 48, color: color),
          if (!small) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                p.basename(file.path), 
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryCard(BuildContext context, String title, IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16), // Reduced radius
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.12), // Subtle shadow
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
          border: Border.all(color: color.withOpacity(0.2), width: 1.2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(8), // Reduced padding from 10
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 22, color: color), // Reduced icon size from 24
            ),
            const SizedBox(height: 4), // Reduced height from 8
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13, // Reduced font size from 14
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getIconForCategory(String cat) {
    switch (cat.toLowerCase()) {
      case 'dental': return Icons.medical_services_outlined;
      case 'head & neck': return Icons.face;
      case 'spine': return Icons.accessibility_new;
      case 'upper limb': return Icons.sports_handball;
      case 'lower limb': return Icons.directions_walk;
      case 'chest & abdomen': return Icons.shutter_speed_outlined;
      case 'contrast/functional': return Icons.opacity;
      case "women's health": return Icons.woman;
      default: return Icons.category;
    }
  }

  Color _getColorForCategory(String cat) {
    switch (cat.toLowerCase()) {
      case 'dental': return Colors.teal;
      case 'head & neck': return Colors.blue;
      case 'spine': return Colors.indigo;
      case 'upper limb': return Colors.orange;
      case 'lower limb': return Colors.green;
      case 'chest & abdomen': return Colors.red;
      case 'contrast/functional': return Colors.purple;
      case "women's health": return Colors.pink;
      default: return Colors.blueGrey;
    }
  }

  void _handleTypeSelection(BuildContext context, XRayType type) {
    // Show specialized selector dialog based on type.inputRequired
    final input = type.inputRequired;
    final typeStr = input['type'] ?? 'none';

    if (typeStr == 'none') {
       ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Provider.of<L10nProvider>(context).translate('desc_selected').replaceFirst('{item}', type.name))),
      );
      return;
    }

    _showSpecializedSelector(context, type);
  }

  void _showSpecializedSelector(BuildContext context, XRayType type) {
     final input = type.inputRequired;
     final typeStr = input['type'] ?? 'none';
     final mode = input['mode'] ?? '';
     
     List<int> selectedTeeth = [];
     String selectedSide = 'Left';
     String selectedArch = 'Maxilla (Upper)';

     showModalBottomSheet(
       context: context,
       isScrollControlled: true,
       backgroundColor: Colors.transparent,
       builder: (context) {
         return StatefulBuilder(
           builder: (context, setModalState) {
             return Container(
               padding: const EdgeInsets.all(24),
               decoration: const BoxDecoration(
                 color: Colors.white,
                 borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
               ),
               child: Column(
                 mainAxisSize: MainAxisSize.min,
                 children: [
                   Container(
                     width: 40,
                     height: 4,
                     decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
                   ),
                   const SizedBox(height: 20),
                   Text(type.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                   const SizedBox(height: 8),
                   Text(input['instruction'] ?? Provider.of<L10nProvider>(context).translate('xr_select_details'), style: TextStyle(color: Colors.grey.shade600)),
                   const Divider(height: 32),
                   
                   if (typeStr == 'tooth_selector')
                     ToothSelector(
                       selectedTeeth: selectedTeeth,
                       mode: mode,
                       onChanged: (val) => setModalState(() => selectedTeeth = val),
                     )
                   else if (typeStr == 'side_selector')
                     SideSelector(
                       selectedSide: selectedSide,
                       mode: mode,
                       onChanged: (val) => setModalState(() => selectedSide = val),
                     )
                   else if (typeStr == 'arch_selector')
                     ArchSelector(
                       selectedArch: selectedArch,
                       onChanged: (val) => setModalState(() => selectedArch = val),
                     )
                   else if (typeStr == 'quadrant_selector')
                      Text(Provider.of<L10nProvider>(context).translate('xr_quadrant_construction'))
                   else
                     Text(Provider.of<L10nProvider>(context).translate('xr_details_confirmed')),
                     
                   const SizedBox(height: 32),
                   ElevatedButton(
                   onPressed: context.read<PermissionProvider>().canModifyData ? () {
                     Navigator.pop(context);
                     String detailStr = '';
                     if (typeStr == 'tooth_selector') detailStr = ' (${Provider.of<L10nProvider>(context).translate('teeth')}: ${selectedTeeth.join(", ")})';
                     if (typeStr == 'side_selector') detailStr = ' (${Provider.of<L10nProvider>(context).translate('side')}: $selectedSide)';
                     if (typeStr == 'arch_selector') detailStr = ' (${Provider.of<L10nProvider>(context).translate('arch')}: $selectedArch)';

                     _selectPatientAndCreateRequest(context, type, detailStr, selectedTeeth, selectedSide, selectedArch);
                   } : null,
                     style: ElevatedButton.styleFrom(
                       minimumSize: const Size(double.infinity, 54),
                       backgroundColor: Colors.indigo,
                       foregroundColor: Colors.white,
                       elevation: 0,
                       shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                     ),
                     child: Text(Provider.of<L10nProvider>(context).translate('xr_confirm_order'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                   ),
                   const SizedBox(height: 8),
                 ],
               ),
             );
           }
         );
       }
     );
  }

  // --- CRUD Dialogs ---

  void _showAddTypeDialog(BuildContext context, XRayProvider provider, String category) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final nameController = TextEditingController();
    String modality = provider.modalities.firstWhere((m) => m != 'All', orElse: () => '2D X-Ray');

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('xr_add_to_cat').replaceFirst('{cat}', l10n.translate('xr_cat_$category'))),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
                decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('xr_xray_name')),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: modality,
              decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('xr_modality')),
              items: provider.modalities.where((m) => m != 'All').map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
              onChanged: (val) => modality = val!,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (nameController.text.isNotEmpty) {
                final newType = XRayType(
                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                  name: nameController.text,
                  category: category,
                  modality: modality,
                );
                provider.addXRayType(newType);
                Navigator.pop(context);
              }
            } : null,
            child: Text(Provider.of<L10nProvider>(context).translate('add')),
          ),
        ],
      ),
    );
  }

  void _showEditTypeDialog(BuildContext context, XRayProvider provider, XRayType type) {
    final nameController = TextEditingController(text: type.name);
    String modality = type.modality;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(Provider.of<L10nProvider>(context).translate('xr_edit_type')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('xr_xray_name')),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: modality,
              decoration: InputDecoration(labelText: Provider.of<L10nProvider>(context).translate('xr_modality')),
              items: provider.modalities.where((m) => m != 'All').map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
              onChanged: (val) => modality = val!,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              provider.deleteXRayType(type.id);
              Navigator.pop(context);
            } : null,
            child: Text(Provider.of<L10nProvider>(context).translate('desc_delete'), style: const TextStyle(color: Colors.red)),
          ),
          const Spacer(),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context).translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (nameController.text.isNotEmpty) {
                provider.updateXRayType(type.copyWith(
                  name: nameController.text,
                  modality: modality,
                ));
                Navigator.pop(context);
              }
            } : null,
            child: Text(Provider.of<L10nProvider>(context).translate('save')),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletedRequests(XRayProvider provider, L10nProvider l10n) {
    final requests = provider.filteredCompletedRequests;

    return Column(
      children: [
        _buildSearchBar(provider, l10n),
        Expanded(
          child: requests.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.search_off, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 16),
                      Text(provider.searchQuery.isEmpty 
                          ? l10n.translate('xr_no_completed') 
                          : l10n.translate('ph_no_drugs_match').replaceFirst('{query}', provider.searchQuery), 
                          style: const TextStyle(color: Colors.grey)),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: requests.length,
                  itemBuilder: (context, index) {
                    final req = requests[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: InkWell(
                        onTap: () => _viewRequestDetails(context, req),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: (req.resultFilePaths != null && req.resultFilePaths!.isNotEmpty)
                                    ? _buildFilePreview(File(req.resultFilePaths!.first), patientId: req.patientId, small: true)
                                    : Icon(Icons.broken_image_outlined, color: Colors.grey.shade400),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(req.xrayTypeName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                    const SizedBox(height: 4),
                                    Text(req.patientName, style: TextStyle(color: Colors.indigo.shade700, fontWeight: FontWeight.w500)),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${req.modality} | ${DateFormat('MMM dd, yyyy').format(req.date)}',
                                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (req.paymentStatus == 'paid')
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    margin: const EdgeInsets.only(bottom: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      l10n.translate('paid') ?? 'PAID',
                                      style: TextStyle(color: Colors.green.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  )
                                else if (req.paymentStatus == 'partial')
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    margin: const EdgeInsets.only(bottom: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.shade50,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      l10n.translate('partially_paid') ?? 'PARTIAL',
                                      style: TextStyle(color: Colors.orange.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    margin: const EdgeInsets.only(bottom: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.red.shade50,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      l10n.translate('unpaid'),
                                      style: TextStyle(color: Colors.red.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                if (req.resultFilePaths != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.indigo.shade50,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '${req.resultFilePaths!.length} ${l10n.translate('desc_files')}',
                                      style: TextStyle(color: Colors.indigo.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                const Icon(Icons.chevron_right, color: Colors.grey),
                              ],
                            ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _viewRequestDetails(BuildContext context, XRayRequest request) {
    showDialog(
      context: context,
      builder: (context) {
        final l10n = Provider.of<L10nProvider>(context);
        return AlertDialog(
          title: Text('${request.xrayTypeName} ${l10n.translate('xr_details')}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildDetailRow(l10n.translate('patient'), request.patientName),
                _buildDetailRow(l10n.translate('date'), DateFormat('MMM dd, yyyy HH:mm').format(request.date)),
                _buildDetailRow(l10n.translate('status'), request.status.toUpperCase()),
                if (request.technicianNotes != null && request.technicianNotes!.isNotEmpty)
                  _buildDetailRow(l10n.translate('xr_notes'), request.technicianNotes!),
                const SizedBox(height: 16),
                Text(l10n.translate('xr_attachments'), style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (request.resultFilePaths != null)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: request.resultFilePaths!.map((path) => 
                      InkWell(
                        onTap: () => _openFile(context, path, request.resultFilePaths!),
                        child: SizedBox(width: 60, height: 60, child: _buildFilePreview(File(path), patientId: request.patientId, small: true))
                      )
                    ).toList(),
                  )
                else
                  Text(l10n.translate('xr_no_attachments'), style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 12)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('desc_close'))),
          ],
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  void _openFile(BuildContext context, String path, List<String> allPaths) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final ext = p.extension(path).toLowerCase();
    if (ext == '.dcm') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DicomViewerWidget(
            paths: allPaths.where((p) => p.toLowerCase().endsWith('.dcm')).toList(),
            initialIndex: allPaths.where((p) => p.toLowerCase().endsWith('.dcm')).toList().indexOf(path),
          ),
        ),
      );
    } else if (ext == '.pdf') {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PdfZoomViewerWidget(path: path)),
      );
    } else if (['.jpg', '.jpeg', '.png'].contains(ext)) {
      _showFullImage(context, path);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.translate('xr_preview_not_supported').replaceFirst('{ext}', ext))),
      );
    }
  }

  void _showFullImage(BuildContext context, String path) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          children: [
            InteractiveViewer(
              child: Image.file(File(path), width: double.infinity, height: double.infinity, fit: BoxFit.contain),
            ),
            Positioned(
              top: 40,
              right: 20,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 30),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectPatientAndCreateRequest(
    BuildContext context, 
    XRayType type, 
    String detailStr,
    List<int> teeth,
    String side,
    String arch
  ) async {
    final l10n = context.read<L10nProvider>();
    final patientProvider = context.read<PatientProvider>();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('xr_select_patient') ?? 'Select Patient'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_search, color: Colors.indigo),
              title: Text(l10n.translate('xr_registered_patient') ?? 'Registered Patient'),
              onTap: () async {
                Navigator.pop(context);
                final Patient? selected = await showSearch<Patient?>(
                  context: context,
                  delegate: _PatientSearchDelegate(patientProvider, l10n),
                );
                if (selected != null) {
                  _executeXRayOrder(context, type, selected.id, selected.name, detailStr, teeth, side, arch);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt_1, color: Colors.orange),
              title: Text(l10n.translate('xr_external_patient') ?? 'External Patient'),
              onTap: () {
                Navigator.pop(context);
                _showExternalPatientDialog(context, type, detailStr, teeth, side, arch);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showExternalPatientDialog(
    BuildContext context, 
    XRayType type, 
    String detailStr,
    List<int> teeth,
    String side,
    String arch
  ) {
    final l10n = context.read<L10nProvider>();
    final TextEditingController nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('xr_external_patient_name') ?? 'External Patient Name'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            hintText: l10n.translate('xr_enter_name') ?? 'Enter full name...',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel') ?? 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameController.text.trim().isEmpty) return;
              Navigator.pop(context);
              _executeXRayOrder(context, type, 'external', nameController.text.trim(), detailStr, teeth, side, arch);
            },
            child: Text(l10n.translate('confirm') ?? 'Confirm'),
          ),
        ],
      ),
    );
  }

  void _executeXRayOrder(
    BuildContext context, 
    XRayType type, 
    String patientId, 
    String patientName, 
    String detailStr,
    List<int> teeth,
    String side,
    String arch
  ) {
    final xrayProvider = context.read<XRayProvider>();
    final permissionProvider = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();

    final request = XRayRequest(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientId: patientId,
      patientName: patientName,
      xrayTypeId: type.id,
      xrayTypeName: type.name,
      category: type.category,
      modality: type.modality,
      teeth: teeth,
      side: side,
      arch: arch,
      date: DateTime.now(),
      status: 'pending',
      requestedByDoctorId: permissionProvider.currentUser?.id,
      requestedByDoctorName: permissionProvider.currentUser?.username,
      totalPrice: type.basePrice,
      notes: detailStr,
    );

    xrayProvider.updateRequest(request);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.translate('xr_order_success') ?? 'Request created for $patientName'),
        backgroundColor: Colors.green,
      ),
    );
  }
}

class _PatientSearchDelegate extends SearchDelegate<Patient?> {
  final PatientProvider patientProvider;
  final L10nProvider l10n;

  _PatientSearchDelegate(this.patientProvider, this.l10n);

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () => query = '',
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildList();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildList();
  }

  Widget _buildList() {
    final results = patientProvider.patients
        .where((p) => p.name.toLowerCase().contains(query.toLowerCase()) || 
                     p.phone.contains(query))
        .toList();

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final patient = results[index];
        return ListTile(
          title: Text(patient.name),
          subtitle: Text(patient.phone),
          onTap: () => close(context, patient),
        );
      },
    );
  }
}
