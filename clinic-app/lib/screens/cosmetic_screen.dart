import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/cosmetic_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/cosmetic_service.dart';
import '../models/cosmetic_catalog_service.dart';
import '../widgets/cosmetic/cosmetic_session_sheet.dart';
import '../widgets/cosmetic/cosmetic_session_card.dart';
import '../widgets/cosmetic/cosmetic_settings_widgets.dart';
import '../utils/number_formatter.dart';

class CosmeticScreen extends StatefulWidget {
  const CosmeticScreen({super.key});

  @override
  State<CosmeticScreen> createState() => _CosmeticScreenState();
}

class _CosmeticScreenState extends State<CosmeticScreen> {
  final List<CosmeticServiceType> _availableTabs = [];

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAvailableTabs();
  }

  void _updateAvailableTabs() {
    final permissions = context.read<PermissionProvider>();
    final newTabs = <CosmeticServiceType>[];

    if (permissions.canAccess('cosmetic_tabs_laser')) newTabs.add(CosmeticServiceType.laser);
    if (permissions.canAccess('cosmetic_tabs_botox')) newTabs.add(CosmeticServiceType.botox);
    if (permissions.canAccess('cosmetic_tabs_filler')) newTabs.add(CosmeticServiceType.filler);
    if (permissions.canAccess('cosmetic_tabs_skincare')) newTabs.add(CosmeticServiceType.skinCare);

    // Default fallback if no permissions (shouldn't happen if they have 'cosmetic' access, but safety first)
    if (newTabs.isEmpty) {
        // Option 1: Show nothing
        // Option 2: Show all (fallback)
        // Let's show empty list
    }

    if (newTabs.length != _availableTabs.length || 
        !newTabs.asMap().entries.every((e) => e.value == _availableTabs[e.key])) {
      setState(() {
        _availableTabs.clear();
        _availableTabs.addAll(newTabs);
      });
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();
    final hasSettingsPerm = permissions.canAccess('cosmetic_settings');
    final hasCreatePerm = permissions.canAccess('cosmetic_create');

    return DefaultTabController(
      key: ValueKey(_availableTabs.length),
      length: _availableTabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.translate('cosmetic_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
          backgroundColor: Colors.white,
          foregroundColor: Colors.teal.shade800,
          elevation: 0,
          actions: [
            if (hasSettingsPerm)
              IconButton(
                icon: const Icon(Icons.settings_suggest),
                onPressed: permissions.canModifyData ? () => _showSettingsModal(context) : null,
                tooltip: l10n.translate('machine_settings'),
              ),
            IconButton(
              icon: const Icon(Icons.currency_exchange),
              onPressed: permissions.canModifyData ? () => _showExchangeRateDialog(context) : null,
              tooltip: l10n.translate('exchange_rate'),
            ),
          ],
          bottom: _availableTabs.isEmpty 
            ? null 
            : TabBar(
                isScrollable: true,
                labelColor: Colors.teal.shade700,
                unselectedLabelColor: Colors.grey,
                indicatorColor: Colors.teal.shade400,
                indicatorWeight: 3,
                indicatorSize: TabBarIndicatorSize.label,
                labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                tabs: _availableTabs.map((type) => _buildTabHeader(type, l10n)).toList(),
              ),
        ),
        body: Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
          ),
          child: _availableTabs.isEmpty
              ? Center(child: Text(l10n.translate('no_access_permission')))
              : TabBarView(
                  children: _availableTabs.map((type) => _buildServiceTab(type)).toList(),
                ),
        ),
        floatingActionButton: (hasCreatePerm && _availableTabs.isNotEmpty && permissions.canModifyData)
            ? Builder(
                builder: (context) => FloatingActionButton.extended(
                  onPressed: () => _showAddServiceDialog(context),
                  backgroundColor: Colors.teal.shade600,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.translate('add_service_catalog')),
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildTabHeader(CosmeticServiceType type, L10nProvider l10n) {
    switch (type) {
      case CosmeticServiceType.laser: return Tab(text: l10n.translate('laser_tab'), icon: const Icon(Icons.bolt_outlined));
      case CosmeticServiceType.botox: return Tab(text: l10n.translate('botox_tab'), icon: const Icon(Icons.face_retouching_natural));
      case CosmeticServiceType.filler: return Tab(text: l10n.translate('filler_tab'), icon: const Icon(Icons.opacity_outlined));
      case CosmeticServiceType.skinCare: return Tab(text: l10n.translate('skin_care_tab'), icon: const Icon(Icons.auto_awesome_outlined));
    }
  }

  Widget _buildServiceTab(CosmeticServiceType type) {
    final l10n = context.watch<L10nProvider>();
    final cosmetic = context.watch<CosmeticProvider>();
    final permissions = context.watch<PermissionProvider>();
    final canEdit = permissions.canAccess('cosmetic_edit');
    final canDelete = permissions.canAccess('cosmetic_delete');
    
    final services = cosmetic.getServicesByType(type);

    final totalIncome = services.fold(0.0, (sum, s) => sum + s.income);

    return RefreshIndicator(
      onRefresh: () async {
        await cosmetic.loadData();
      },
      child: Column(
        children: [
          if (services.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.teal.shade700, Colors.teal.shade500],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: Colors.teal.withOpacity(0.3), blurRadius: 10, offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet_outlined, color: Colors.white, size: 32),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.translate('category_potential_income'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        Text(
                          formatCurrencyWithSuffix(totalIncome),
                          style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: services.isEmpty
                ? _buildEmptyState(type)
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: services.length,
                    itemBuilder: (context, index) {
                      final service = services[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 2,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          title: Text(service.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _buildPriceInfo(l10n.translate('price_label'), service.price, Colors.blue),
                                  const SizedBox(width: 16),
                                  _buildPriceInfo(l10n.translate('cost_label'), service.cost, Colors.red),
                                  const SizedBox(width: 16),
                                  if (service.doctorPercentage > 0) ...[
                                    _buildPriceInfo(l10n.translate('doctor_income_label'), service.doctorIncome, Colors.orange),
                                    const SizedBox(width: 16),
                                    _buildPriceInfo(l10n.translate('net_income_label'), service.netIncome, Colors.green, isBold: true),
                                  ] else
                                    _buildPriceInfo(l10n.translate('income_label'), service.income, Colors.green, isBold: true),
                                ],
                              ),
                            ),
                          ),
                          trailing: (canEdit || canDelete) 
                            ? PopupMenuButton<String>(
                                onSelected: (val) {
                                  if (!permissions.canModifyData) return;
                                  if (val == 'edit') {
                                    _showEditServiceDialog(context, service);
                                  } else if (val == 'delete') {
                                    _confirmDelete(context, service);
                                  }
                                },
                                itemBuilder: (context) => [
                                  if (canEdit) PopupMenuItem(value: 'edit', child: Text(l10n.translate('edit_service'))),
                                  if (canDelete) PopupMenuItem(value: 'delete', child: Text(l10n.translate('delete_service'), style: const TextStyle(color: Colors.red))),
                                ],
                              )
                            : null,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceInfo(String label, double value, Color color, {bool isBold = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
        Text(
          formatCurrencyWithSuffix(value),
          style: TextStyle(
            fontSize: 13, 
            fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(CosmeticServiceType type) {
    final permissions = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();
    IconData icon = Icons.history;
    switch (type) {
      case CosmeticServiceType.laser: icon = Icons.bolt; break;
      case CosmeticServiceType.botox: icon = Icons.face; break;
      case CosmeticServiceType.filler: icon = Icons.opacity; break;
      default: icon = Icons.auto_awesome;
    }

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 80, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Text(l10n.translate('no_services_added'), style: const TextStyle(color: Colors.grey, fontSize: 16)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: permissions.canModifyData ? () => _showAddServiceDialog(context) : null,
            child: Text(l10n.translate('add_first_service_btn')),
          ),
        ],
      ),
    );
  }

  void _showAddServiceDialog(BuildContext context) {
    final index = DefaultTabController.of(context).index;
    final type = CosmeticServiceType.values[index];
    _showServiceEditor(context, type: type);
  }

  void _showEditServiceDialog(BuildContext context, CosmeticCatalogService service) {
    _showServiceEditor(context, service: service);
  }

  void _showServiceEditor(BuildContext context, {CosmeticServiceType? type, CosmeticCatalogService? service}) {
    final cosmetic = context.read<CosmeticProvider>();
    final l10n = context.read<L10nProvider>();
    final nameController = TextEditingController(text: service?.name);
    final priceController = TextEditingController(text: service?.price.toString());
    final costController = TextEditingController(text: service?.cost.toString());
    final doctorPctController = TextEditingController(text: (service?.doctorPercentage ?? 0.0).toString());
    final selectedType = service?.type ?? type ?? CosmeticServiceType.laser;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(service == null ? l10n.translate('add_service_dialog_title') : l10n.translate('edit_service_dialog_title')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(labelText: l10n.translate('service_name_field'), hintText: 'e.g. Full Body'),
                  autofocus: true,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: priceController,
                  decoration: InputDecoration(labelText: l10n.translate('price_customer_field'), suffixText: 'IQD'),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: costController,
                  decoration: InputDecoration(labelText: l10n.translate('cost_clinic_field'), suffixText: 'IQD'),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: doctorPctController,
                  decoration: InputDecoration(labelText: l10n.translate('doctor_percentage_field'), suffixText: '%'),
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: 24),
                
                // Live Preview Section
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    children: [
                      _buildPreviewRow(l10n.translate('income_label'), 
                                      (double.tryParse(priceController.text) ?? 0) - (double.tryParse(costController.text) ?? 0), 
                                      Colors.blueGrey),
                      const Divider(height: 16),
                      _buildPreviewRow(l10n.translate('doctor_income_label'), 
                                      ((double.tryParse(priceController.text) ?? 0) - (double.tryParse(costController.text) ?? 0)) * 
                                      ((double.tryParse(doctorPctController.text) ?? 0) / 100), 
                                      Colors.orange),
                      const Divider(height: 16),
                      _buildPreviewRow(l10n.translate('net_income_label'), 
                                      ((double.tryParse(priceController.text) ?? 0) - (double.tryParse(costController.text) ?? 0)) - 
                                      (((double.tryParse(priceController.text) ?? 0) - (double.tryParse(costController.text) ?? 0)) * 
                                      ((double.tryParse(doctorPctController.text) ?? 0) / 100)), 
                                      Colors.green, isBold: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (nameController.text.isEmpty) return;
                final price = double.tryParse(priceController.text) ?? 0;
                final cost = double.tryParse(costController.text) ?? 0;
                final doctorPct = double.tryParse(doctorPctController.text) ?? 0;
                
                if (service == null) {
                  cosmetic.addCatalogService(CosmeticCatalogService.create(
                    name: nameController.text,
                    type: selectedType,
                    price: price,
                    cost: cost,
                    doctorPercentage: doctorPct,
                  ));
                } else {
                  cosmetic.updateCatalogService(service.copyWith(
                    name: nameController.text,
                    price: price,
                    cost: cost,
                    doctorPercentage: doctorPct,
                  ));
                }
                Navigator.pop(ctx);
              } : null,
              child: Text(service == null ? l10n.translate('add') : l10n.translate('save')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewRow(String label, double value, Color color, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        Text(
          '${value.toStringAsFixed(0)} IQD',
          style: TextStyle(
            fontSize: 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  void _confirmDelete(BuildContext context, CosmeticCatalogService service) {
    final cosmetic = context.read<CosmeticProvider>();
    final l10n = context.read<L10nProvider>();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('delete_service_title')),
        content: Text(l10n.translate('confirm_delete_service').replaceAll('{name}', service.name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              cosmetic.deleteCatalogService(service.id);
              Navigator.pop(ctx);
            } : null,
            child: Text(l10n.translate('delete_service'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showSettingsModal(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    
    showDialog(
      context: context,
      builder: (context) => DefaultTabController(
        length: 4,
        child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          title: Consumer<CosmeticProvider>(
            builder: (context, provider, _) {
              String syncStatus;
              if (provider.isSyncing) {
                syncStatus = 'Syncing...';
              } else if (provider.lastSyncTime != null) {
                final diff = DateTime.now().difference(provider.lastSyncTime!);
                if (diff.inSeconds < 60) {
                  syncStatus = 'Synced just now';
                } else if (diff.inMinutes < 60) {
                  syncStatus = 'Synced ${diff.inMinutes}m ago';
                } else {
                  syncStatus = 'Synced ${diff.inHours}h ago';
                }
              } else {
                syncStatus = 'Not synced';
              }

              return Row(
                children: [
                  const Icon(Icons.settings_suggest, color: Colors.teal),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l10n.translate('machine_settings'))),
                  if (provider.isSyncing)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      Icons.cloud_done,
                      size: 16,
                      color: provider.lastSyncTime != null ? Colors.green : Colors.grey,
                    ),
                  const SizedBox(width: 4),
                  Text(
                    syncStatus,
                    style: TextStyle(
                      fontSize: 11,
                      color: provider.isSyncing ? Colors.orange : Colors.grey,
                    ),
                  ),
                ],
              );
            },
          ),
          content: SizedBox(
            width: MediaQuery.of(context).size.width,
            height: MediaQuery.of(context).size.height * 0.6,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TabBar(
                  isScrollable: true,
                  labelColor: Colors.teal,
                  unselectedLabelColor: Colors.grey,
                  indicatorColor: Colors.teal,
                  tabs: [
                    Tab(text: l10n.translate('settings_laser_tab')),
                    Tab(text: l10n.translate('settings_botox_tab')),
                    Tab(text: l10n.translate('settings_filler_tab')),
                    Tab(text: l10n.translate('settings_skincare_tab')),
                  ],
                ),
                const Expanded(
                  child: TabBarView(
                    children: [
                      LaserSettingsTab(),
                      ListSettingsTab(type: CosmeticServiceType.botox),
                      ListSettingsTab(type: CosmeticServiceType.filler),
                      ListSettingsTab(type: CosmeticServiceType.skinCare),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('close'))),
          ],
        ),
      ),
    );
  }

  void _showExchangeRateDialog(BuildContext context) {
    final cosmetic = context.read<CosmeticProvider>();
    final l10n = context.read<L10nProvider>();
    final controller = TextEditingController(text: cosmetic.exchangeRate.toString());
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('exchange_rate')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: l10n.translate('usd_iqd_hint')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              cosmetic.setExchangeRate(double.parse(controller.text));
              Navigator.pop(context);
            } : null,
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
  }
}
