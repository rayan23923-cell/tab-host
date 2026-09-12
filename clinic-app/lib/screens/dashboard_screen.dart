import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/router_provider.dart';
import '../theme/app_theme.dart';
import 'interface_list_screen.dart';
import 'file_manager_screen.dart';
import 'printer_screen.dart';
import 'hotspot_users_screen.dart';
import 'settings_dialog.dart';
import '../widgets/clinic_sidebar.dart';
import '../providers/l10n_provider.dart';
import '../providers/backup_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/service_provider.dart';
import '../providers/stock_provider.dart';
import '../providers/medical_condition_provider.dart';
import '../providers/oral_condition_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/note_provider.dart';
import '../providers/queue_provider.dart';
import '../providers/drug_catalog_provider.dart';
import '../providers/prescription_history_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/cost_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/todo_provider.dart';
import '../providers/expense_provider.dart';
import '../providers/log_provider.dart';
import '../providers/update_provider.dart';
import '../services/system_service.dart';
import '../widgets/qr_scanner_dialog.dart';
import '../providers/laboratory_provider.dart';

import '../widgets/dashboard_widgets.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initPrinter();
      _initFirebaseSync();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initFirebaseSync() async {
    try {
      final permissions = context.read<PermissionProvider>();
      if (permissions.currentUser == null || permissions.currentUser!.clinicId == 'main_clinic' && permissions.currentUser!.isSuperAdmin == false) {
        debugPrint('Dashboard: Skipping Global Cloud Sync (User/Clinic not ready or default)');
        return;
      }
      
      debugPrint('Dashboard: Starting Global Cloud Sync for Clinic: ${permissions.currentUser!.clinicId}...');
      
      await Future.wait([
        context.read<ClinicProvider>().syncWithCloudBidirectional(),
        context.read<ToDoProvider>().syncWithCloudBidirectional(),
        context.read<QueueProvider>().syncWithCloudBidirectional(),
        context.read<PrescriptionHistoryProvider>().syncWithCloudBidirectional(),
        context.read<PermissionProvider>().syncWithCloudBidirectional(),
        context.read<ExpenseProvider>().syncWithCloudBidirectional(),
        context.read<PatientProvider>().syncWithCloudBidirectional(),
        context.read<DrugCatalogProvider>().syncWithCloudBidirectional(),
        context.read<CostProvider>().syncWithCloudBidirectional(),
        context.read<ServiceProvider>().syncWithCloudBidirectional(),
        context.read<StockProvider>().syncWithCloudBidirectional(),
        context.read<MedicalConditionProvider>().syncWithCloudBidirectional(),
        context.read<OralConditionProvider>().syncWithCloudBidirectional(),
        context.read<TicketProvider>().syncWithCloudBidirectional(),
        context.read<NoteProvider>().syncWithCloudBidirectional(),
        context.read<L10nProvider>().syncWithCloudBidirectional(),
        context.read<LogProvider>().syncWithCloudBidirectional(),
      ]);
      
      debugPrint('Dashboard: Global Cloud Sync Completed.');
      
    } catch (e) {
      debugPrint('Dashboard: Global Cloud Sync Partial Error: $e');
    }
  }

  Future<void> _initPrinter() async {
    final printerProvider = context.read<PrinterProvider>();
    await printerProvider.autoConnect();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Consumer<RouterProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading && provider.resources == null && !provider.isOfflineMode) {
            return const Center(child: CircularProgressIndicator());
          }

          final res = provider.resources;
          final isOffline = provider.isOfflineMode;

          return RefreshIndicator(
            onRefresh: provider.refreshData,
            child: CustomScrollView(
              slivers: [
                _buildSliverHeader(context, provider, res, isOffline),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 24),
                        _buildSearchBar(context),
                        const SizedBox(height: 12),
                        _buildCategorizedActions(context),
                        if (res != null && provider.isConnected) ...[
                          const SizedBox(height: 24),
                          _buildSystemInfo(context, res),
                          const SizedBox(height: 40),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      endDrawer: context.watch<PermissionProvider>().canAccess('clinic_info') 
          ? const ClinicSidebar() 
          : null,
    );
  }

  Widget _buildSliverHeader(BuildContext context, RouterProvider provider, dynamic res, bool isOffline) {
    final l10n = context.watch<L10nProvider>();
    final user = context.watch<PermissionProvider>().currentUser;
    final patientProvider = context.watch<PatientProvider>();
    final queueProvider = context.watch<QueueProvider>();

    return SliverAppBar(
      expandedHeight: 280,
      pinned: true,
      floating: false,
      elevation: 0,
      backgroundColor: AppTheme.primaryColor,
      flexibleSpace: FlexibleSpaceBar(
        background: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppTheme.primaryColor,
                AppTheme.primaryColor.withBlue(200),
              ],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -50,
                top: -30,
                child: Icon(Icons.blur_on, size: 250, color: Colors.white.withOpacity(0.05)),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.translate('welcome_back'),
                                style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 14),
                              ),
                              Row(
                                children: [
                                  Text(
                                    user?.username ?? 'Guest',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  _buildCloudStatus(context),
                                  if (context.watch<PermissionProvider>().controlledClinic != null) ...[
                                    const SizedBox(width: 12),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      child: InkWell(
                                        onTap: () {
                                          context.read<PermissionProvider>().exitClinic();
                                        },
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.exit_to_app, color: Colors.white, size: 16),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Exit Control',
                                              style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              if (provider.isConnected) ...[ 
                                IconButton(
                                  icon: const Icon(Icons.sync, color: Colors.white, size: 18),
                                  tooltip: l10n.translate('sync_to_router'),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _handleSyncAll(context) : null,
                                ),
                                IconButton(
                                  icon: const Icon(Icons.download, color: Colors.white, size: 18),
                                  tooltip: l10n.translate('fetch'),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _handleFetchAll(context) : null,
                                ),
                                IconButton(
                                  icon: const Icon(Icons.refresh, color: Colors.white, size: 18),
                                  tooltip: l10n.translate('refresh'),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () => context.read<RouterProvider>().refreshData(),
                                ),
                              ],
                              Consumer<UpdateProvider>(
                                builder: (context, updateProvider, child) {
                                  if (!updateProvider.hasUpdate) return const SizedBox.shrink();
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 8.0),
                                    child: InkWell(
                                      onTap: () => Navigator.pushNamed(context, '/settings'),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.red,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Text(
                                          'UPDATE',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 8,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 4),
                              if (context.watch<PermissionProvider>().canAccess('clinic_info'))
                                IconButton(
                                  icon: const Icon(Icons.business_center, color: Colors.white, size: 18),
                                  tooltip: l10n.translate('clinic_info'),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () => Scaffold.of(context).openEndDrawer(),
                                ),
                              const SizedBox(width: 4),
                              DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: l10n.locale.languageCode,
                                  dropdownColor: AppTheme.primaryColor,
                                  icon: const Icon(Icons.language, color: Colors.white, size: 18),
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                  onChanged: (String? newValue) {
                                    if (newValue != null) {
                                      l10n.setLocale(Locale(newValue));
                                    }
                                  },
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'en',
                                      child: Text('EN'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'ar',
                                      child: Text('AR'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (isOffline)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.orange.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.orange.withOpacity(0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.cloud_off, color: Colors.orange, size: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.translate('offline_mode'),
                                  style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                              TextButton(
                                onPressed: () => context.read<RouterProvider>().refreshData(),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  l10n.translate('retry'),
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Spacer(),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            DashboardMetricCard(
                              title: l10n.translate('today_patients_metric'),
                              value: '${patientProvider.getTodayPatientsCount()}',
                              icon: Icons.people_alt_rounded,
                              color: Colors.teal,
                            ),
                            DashboardMetricCard(
                              title: l10n.translate('active_queue_metric'),
                              value: '${queueProvider.queue.length}',
                              icon: Icons.access_time_filled_rounded,
                              color: Colors.orange,
                            ),
                            DashboardMetricCard(
                              title: l10n.translate('daily_revenue_metric'),
                              value: '\$${context.watch<CostProvider>().getTodayRevenue()}',
                              icon: Icons.payments_rounded,
                              color: Colors.green,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCloudStatus(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final isOnline = permissions.isCloudAuthenticated;
    final error = permissions.authError;
    final l10n = context.watch<L10nProvider>();

    if (permissions.currentUser == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isOnline ? Colors.green.withOpacity(0.2) : Colors.red.withOpacity(0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: isOnline ? Colors.green.withOpacity(0.3) : Colors.red.withOpacity(0.3)),
      ),
      child: InkWell(
        onTap: error != null || !isOnline ? () => _handleRepairCloud(context) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isOnline ? Icons.cloud_done : Icons.cloud_off,
              color: isOnline ? Colors.greenAccent : Colors.white,
              size: 14,
            ),
            const SizedBox(width: 4),
            Text(
              isOnline ? 'Cloud OK' : 'Cloud Sync Off',
              style: TextStyle(
                color: isOnline ? Colors.greenAccent : Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (!isOnline) ...[
              const SizedBox(width: 4),
              const Icon(Icons.build, color: Colors.white, size: 10),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _handleRepairCloud(BuildContext context) async {
    final permissions = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();
    
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Attempting to repair cloud session...')),
    );
    
    final success = await permissions.reAuthenticate();
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Cloud session repaired!' : 'Repair failed: ${permissions.authError ?? "Unknown error"}'),
          backgroundColor: success ? Colors.green : Colors.red,
        ),
      );
      if (success) _initFirebaseSync();
    }
  }

  Widget _buildSearchBar(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: l10n.translate('search_hint_dashboard'),
          border: InputBorder.none,
          icon: const Icon(Icons.search, color: Colors.grey),
          suffixIcon: IconButton(
            icon: const Icon(Icons.qr_code_scanner, color: AppTheme.primaryColor),
            onPressed: () => _showBarcodeScanner(context),
          ),
          fillColor: Colors.transparent,
        ),
        onChanged: (val) {
          // Implement global search if needed
        },
      ),
    );
  }

  void _showBarcodeScanner(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => const QRScannerDialog(),
    );
    if (result != null && mounted) {
      _handleBarcodeScanned(result);
    }
  }

  void _handleBarcodeScanned(String code) {
    if (!code.startsWith('AZO:')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid barcode format')),
      );
      return;
    }

    final parts = code.split(':');
    if (parts.length < 3) return;

    final type = parts[1];
    final id = parts[2];

    switch (type) {
      case 'PRESC':
        final history = context.read<PrescriptionHistoryProvider>();
        final presc = history.history.firstWhere((p) => p.id == id, orElse: () => throw 'Prescription not found');
        _showPrescriptionDetails(presc);
        break;
      case 'LAB':
        final lab = context.read<LaboratoryProvider>();
        final req = lab.requests.firstWhere((r) => r.id == id, orElse: () => throw 'Lab request not found');
        _showLabRequestDetails(req);
        break;
      case 'XRAY':
        // X-Ray requests are currently managed within patient details or specialized screens.
        // For now, search for the patient and let the user find it, or we could navigate to details.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('X-Ray barcode detected. Navigating to patient details...')),
        );
        break;
    }
  }

  void _showPrescriptionDetails(dynamic prescription) {
     showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.read<L10nProvider>().translate('prescription_details')),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Patient: ${prescription.patientName}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (prescription.notes.isNotEmpty) ...[
                Text('Notes: ${prescription.notes}'),
                const SizedBox(height: 8),
              ],
              const Text('Medications:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              ...prescription.drugs.map((drug) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4.0),
                  child: Text('• ${drug.name}${drug.instructions.isNotEmpty ? " - ${drug.instructions}" : ""}'),
                );
              }).toList(),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.read<L10nProvider>().translate('close'))),
        ],
      ),
    );
  }

  void _showLabRequestDetails(dynamic request) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lab Request Details'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Patient: ${request.patientName}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Status: ${request.status}', style: TextStyle(color: request.status == 'completed' ? Colors.green : Colors.orange, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Tests:', style: TextStyle(fontWeight: FontWeight.bold)),
              ...request.testIds.map((id) => Text('• $id')),
              if (request.status == 'completed' && request.results.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Results:', style: TextStyle(fontWeight: FontWeight.bold)),
                ...request.results.entries.map((e) => Text('${e.key}: ${e.value}')),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _buildCategorizedActions(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();

    final clinicalActions = [
      if (permissions.canAccess('patients') || permissions.canAccess('patients_list'))
        _actionData(l10n.translate('patients'), Icons.people, Colors.teal, () => Navigator.pushNamed(context, '/patient_list')),
      if (permissions.canAccess('appointments'))
        _actionData(l10n.translate('appointments'), Icons.calendar_month, Colors.blue.shade800, () => Navigator.pushNamed(context, '/appointments')),
      if (permissions.canAccess('queue'))
        _actionData(l10n.translate('queue'), Icons.queue, Colors.teal, () => Navigator.pushNamed(context, '/queue')),
      if (permissions.canAccess('prescription'))
        _actionData(l10n.translate('prescription'), Icons.assignment, Colors.purple, () => Navigator.pushNamed(context, '/prescription')),
    ];

    final financialActions = [
      if (permissions.canAccess('cost'))
        _actionData(l10n.translate('cost'), Icons.attach_money, Colors.green.shade700, () => Navigator.pushNamed(context, '/costs')),
      if (permissions.canAccess('expenses'))
        _actionData(l10n.translate('expenses'), Icons.money_off, Colors.red.shade800, () => Navigator.pushNamed(context, '/expenses')),
      if (permissions.canAccess('cost'))
        _actionData(l10n.translate('dept_finance'), Icons.pie_chart, Colors.indigo, () => Navigator.pushNamed(context, '/departmental_finance')),
    ];

    final opsActions = [
      if (permissions.canAccess('stock'))
        _actionData(l10n.translate('inventory'), Icons.inventory, Colors.brown.shade700, () => Navigator.pushNamed(context, '/stock')),
      if (permissions.canAccess('inventory_todo'))
        _actionData('Inventory To-Do', Icons.fact_check_outlined, Colors.teal.shade700, () => Navigator.pushNamed(context, '/inventory_todo')),
      if (permissions.canAccess('dashboard_todo'))
        _actionData(l10n.translate('todo_list'), Icons.check_circle_outline, Colors.orange.shade800, () => Navigator.pushNamed(context, '/todo')),
      if (permissions.currentUser?.defaultRole == UserRole.doctor)
        _actionData(l10n.translate('doctor_dashboard'), Icons.dashboard_customize, Colors.indigo.shade600, () => Navigator.pushNamed(context, '/doctor_dashboard')),
    ];

     return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (clinicalActions.isNotEmpty) ...[
          DashboardSectionHeader(title: l10n.translate('clinical_services'), icon: Icons.medical_services_outlined),
          _buildActionGrid(context, clinicalActions),
        ],

        if (financialActions.isNotEmpty) ...[
          DashboardSectionHeader(title: l10n.translate('financial_management_header'), icon: Icons.account_balance_wallet_outlined),
          _buildActionGrid(context, financialActions),
        ],

        if (opsActions.isNotEmpty) ...[
          DashboardSectionHeader(title: l10n.translate('operations_header'), icon: Icons.settings_suggest_outlined),
          _buildActionGrid(context, opsActions),
        ],
      ],
    );
  }

  Widget _buildActionGrid(BuildContext context, List<Map<String, dynamic>> actions) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.1,
      ),
      itemCount: actions.length,
      itemBuilder: (context, index) {
        final action = actions[index];
        return DashboardActionTile(
          title: action['title'],
          icon: action['icon'],
          color: action['color'],
          onTap: action['onTap'],
        );
      },
    );
  }

  Map<String, dynamic> _actionData(String title, IconData icon, Color color, VoidCallback onTap) {
    return {'title': title, 'icon': icon, 'color': color, 'onTap': onTap};
  }

  Future<void> _handleSyncAll(BuildContext context) async {
    final router = context.read<RouterProvider>();
    if (!router.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not connected to MikroTik')),
      );
      return;
    }

    final permissions = context.read<PermissionProvider>();
    final patients = context.read<PatientProvider>();
    final l10n = context.read<L10nProvider>();
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.translate('starting_sync'))),
    );

    // 1. Sync Staff/Users
    await permissions.syncWithRemote(router);

    // 2. Sync Patients to the User-Specific folder
    if (permissions.currentUser != null) {
      final userId = permissions.currentUser!.id;
      await patients.syncAllData(router, userId);
      
      // 3. Sync Costs
      if (mounted) {
        await context.read<CostProvider>().syncToRouter(router, userId);
      }
      
      // 4. Sync Drug Catalog
      if (mounted) {
        await context.read<DrugCatalogProvider>().syncToRouter(router, userId);
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.translate('backup_success')),
          backgroundColor: Colors.green,
        ),
      );
      // Trigger cloud sync as well
      _initFirebaseSync();
    }
  }

  Future<void> _handleFetchAll(BuildContext context) async {
    final router = context.read<RouterProvider>();
    final l10n = context.read<L10nProvider>();
    
    if (!router.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.translate('not_connected_mikrotik'))),
      );
      return;
    }

    final permissions = context.read<PermissionProvider>();
    final patients = context.read<PatientProvider>();
    
    if (permissions.currentUser == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('fetch_dialog_title')),
        content: Text(l10n.translate('fetch_dialog_msg')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.translate('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.translate('fetch'))),
        ],
      ),
    );

    if (confirm != true) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.translate('fetching_patients'))),
    );

    final success = await patients.fetchPatientsFromMikrotik(router, permissions.currentUser!.id);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Patients fetched successfully' : (patients.lastError ?? 'Failed to fetch patients')),
          backgroundColor: success ? Colors.green : Colors.red,
        ),
      );
    }
  }

  void _showSettings(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const LanguageSettingsDialog(),
    );
  }

  void _showBackupDialog(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    context.read<BackupProvider>().fetchBackups(context.read<RouterProvider>());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${l10n.translate('backup')} / ${l10n.translate('restore')}'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.translate('backup_desc')),
              const SizedBox(height: 16),
              Consumer<BackupProvider>(
                builder: (context, backup, child) {
                  if (backup.isLoading) {
                    return const Padding(
                      padding: EdgeInsets.all(16.0),
                      child: CircularProgressIndicator(),
                    );
                  }
                  
                  return Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: backup.availableBackups.length,
                            separatorBuilder: (_, __) => const Divider(),
                            itemBuilder: (context, index) {
                              final item = backup.availableBackups[index];
                              return ListTile(
                                leading: Icon(
                                  item.isLocal 
                                    ? Icons.smartphone 
                                    : (item.isGoogle ? Icons.cloud_done : Icons.dns),
                                  color: item.isLocal 
                                    ? Colors.green 
                                    : (item.isGoogle ? Colors.orange : Colors.blue),
                                ),
                                title: Text(
                                  item.date.toString().split('.')[0],
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(item.isLocal ? l10n.translate('local') : l10n.translate('remote')),
                                trailing: IconButton(
                                  icon: const Icon(Icons.restore),
                                  tooltip: l10n.translate('restore'),
                                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _confirmRestore(context, item) : null,
                                ),
                              );
                            },
                          ),
                        ),
                        const Divider(),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Row(
                            children: [
                              Icon(
                                backup.googleAccount != null ? Icons.check_circle : Icons.cloud_off,
                                color: backup.googleAccount != null ? Colors.green : Colors.grey,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  backup.googleAccount != null 
                                    ? 'Google Drive: ${backup.googleAccount}'
                                    : 'Google Drive: Disconnected',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: backup.googleAccount != null ? Colors.black87 : Colors.grey,
                                  ),
                                ),
                              ),
                              if (backup.googleAccount == null)
                                TextButton(
                                  onPressed: () => backup.signInGoogle(),
                                  child: const Text('Connect'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.translate('cancel')),
          ),
          Consumer<BackupProvider>(
            builder: (context, backup, child) {
              return ElevatedButton.icon(
                onPressed: (backup.isLoading || !context.read<PermissionProvider>().canModifyData) 
                  ? null 
                  : () async {
                      final router = context.read<RouterProvider>();
                      final success = await backup.createBackup(router);
                      if (ctx.mounted) {
                        backup.fetchBackups(router);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(success 
                              ? l10n.translate('backup_success')
                              : l10n.translate('backup_failed')),
                            backgroundColor: success ? Colors.green : Colors.red,
                          ),
                        );
                      }
                    },
                icon: const Icon(Icons.save),
                label: Text(l10n.translate('save')),
              );
            },
          ),
        ],
      ),
    );
  }

  void _confirmRestore(BuildContext context, dynamic item) {
    final l10n = context.read<L10nProvider>();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('restore')),
        content: Text(l10n.translate('restore_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.translate('cancel')),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx); 
              final success = await context.read<BackupProvider>().restoreBackup(
                item, 
                context.read<RouterProvider>()
              );
              
              if (context.mounted) {
                 Navigator.pop(context); 
                 
                 ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(success ? 'Restore successful. efficient restart recommended.' : 'Restore failed'),
                      backgroundColor: success ? Colors.green : Colors.red,
                    ),
                 );
                 if (success) {
                   await Future.wait([
                     context.read<RouterProvider>().refreshData(),
                     context.read<PatientProvider>().reloadData(),
                     context.read<QueueProvider>().reloadData(),
                     context.read<DrugCatalogProvider>().reloadData(),
                     context.read<PrescriptionHistoryProvider>().reloadData(),
                     context.read<TicketProvider>().reloadData(),
                     context.read<CostProvider>().reloadData(),
                   ]);
                 }
              }
            },
            child: Text(l10n.translate('restore'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }



  Widget _buildSystemInfo(BuildContext context, dynamic res) {
    final l10n = context.read<L10nProvider>();
    
    String formatBytes(int bytes) {
      if (bytes >= 1024 * 1024 * 1024) {
        return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
      }
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.verified_user),
              title: Text('Role: ${context.watch<PermissionProvider>().getRoleName()}'),
              subtitle: Text(res.boardName),
            ),
             const Divider(),
             ListTile(
              leading: const Icon(Icons.memory),
              title: const Text('System Resources'),
              subtitle: Text('CPU: ${res.cpuLoad}% | Memory: ${formatBytes(res.freeMemory)} / ${formatBytes(res.totalMemory)}'),
            ),
             const Divider(),
             ListTile(
              leading: const Icon(Icons.storage),
              title: const Text('Disk Usage'),
              subtitle: Text('Free: ${formatBytes(res.freeHddSpace)} / ${formatBytes(res.totalHddSpace)}'),
            ),
          ],
        ),
      ),
    );
  }

  void _showKeyboardOptions(BuildContext context) async {
    const gboardPackage = 'com.google.android.inputmethod.latin';
    final isGboardInstalled = await SystemService().isAppInstalled(gboardPackage);

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isGboardInstalled && Theme.of(context).platform == TargetPlatform.android)
              ListTile(
                leading: const Icon(Icons.download, color: Colors.red),
                title: const Text('Install Gboard', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                subtitle: const Text('Required for Handwriting'),
                onTap: () {
                   Navigator.pop(ctx);
                   SystemService().openPlayStore(gboardPackage);
                },
              ),
            ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('Keyboard Settings'),
              subtitle: const Text('Enable Gboard / Handwriting'),
              onTap: () {
                 Navigator.pop(ctx);
                 SystemService().openKeyboardSettings();
              },
            ),
            ListTile(
              leading: const Icon(Icons.keyboard),
              title: const Text('Switch Input Method'),
              subtitle: const Text('Select active keyboard'),
              onTap: () {
                 Navigator.pop(ctx);
                 SystemService().openInputMethodPicker();
              },
            ),
             ListTile(
              leading: const Icon(Icons.help_outline, color: Colors.blue),
              title: const Text('Help: Handwriting Missing?'),
              onTap: () {
                 Navigator.pop(ctx);
                 _showHandwritingHelp(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showHandwritingHelp(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Troubleshooting Handwriting'),
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('If you cannot see the "Handwriting" option in Gboard/Settings:', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 12),
              Text('1. Update Gboard: Ensure you have the latest version from the Play Store.'),
              SizedBox(height: 8),
              Text('2. Check Internet: Language packs need Wi-Fi to download initially.'),
              SizedBox(height: 8),
              Text('3. Select Specific Region:'),
              Padding(
                padding: EdgeInsets.only(left: 16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('• For English: Choose "English (US)".'),
                    Text('• For Arabic: Choose "Arabic (Morocco)" or "Arabic (Egypt)".'),
                    Text('  (Note: "Arabic (Morocco)" is confirmed to support handwriting on this device.)', style: TextStyle(fontStyle: FontStyle.italic, color: Colors.green)),
                  ],
                ),
              ),
              SizedBox(height: 8),
              Text('Some "Go Edition" or generic Android versions may bar handwriting. Updating Gboard usually fixes this.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton(
             onPressed: () {
               Navigator.pop(ctx);
               SystemService().openPlayStore('com.google.android.inputmethod.latin');
             },
             child: const Text('Check for Updates'),
          ),
        ],
      ),
    );
  }



}
