import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';
import '../models/clinic_user.dart';
import '../models/patient.dart';
import '../services/clinic_system_api_service.dart';
import 'patient_details_screen.dart';
import 'settings_dialog.dart';
import '../widgets/clinic_sidebar.dart';
import '../providers/l10n_provider.dart';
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
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Builder(
        builder: (innerContext) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildGreetingHeader(innerContext),
                const SizedBox(height: 18),
                _buildStatsChips(innerContext),
                const SizedBox(height: 20),
                _buildSearchBar(innerContext),
                const SizedBox(height: 22),
                _buildQuickCategories(innerContext),
                const SizedBox(height: 26),
                _buildUpcomingSection(innerContext),
                const SizedBox(height: 28),
                _buildRecentPatientsSection(innerContext),
                const SizedBox(height: 32),
                _buildCategorizedActions(innerContext),
              ],
            ),
          ),
        ),
      ),
      endDrawer: context.watch<PermissionProvider>().canAccess('clinic_info')
          ? const ClinicSidebar()
          : null,
    );
  }

  /// "Hello, {name}!" greeting + notification bell (badge when an update is
  /// pending or cloud sync is off) + avatar — both open [_showAccountSheet],
  /// which folds in everything the old gradient header used to show inline
  /// (cloud status/repair, clinic info, language switch, exit-clinic-control,
  /// update banner) so none of that functionality is lost, just decluttered.
  Widget _buildGreetingHeader(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();
    final user = permissions.currentUser;
    final needsAttention = context.watch<UpdateProvider>().hasUpdate || !permissions.isCloudAuthenticated;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.translate('welcome_back'),
                style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 2),
              Text(
                '${user?.username ?? 'Guest'}!',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Color(0xFF1E1E2D)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _headerIconButton(
          icon: Icons.notifications_none_rounded,
          showBadge: needsAttention,
          onTap: () => _showAccountSheet(context),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: () => _showAccountSheet(context),
          child: CircleAvatar(
            radius: 24,
            backgroundColor: AppTheme.primaryColor.withOpacity(0.1),
            backgroundImage: _profileImageProvider(user),
            child: _profileImageProvider(user) == null
                ? Icon(Icons.person, color: AppTheme.primaryColor)
                : null,
          ),
        ),
      ],
    );
  }

  Widget _headerIconButton({required IconData icon, required bool showBadge, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: Stack(
          children: [
            Center(child: Icon(icon, color: const Color(0xFF1E1E2D))),
            if (showBadge)
              Positioned(
                right: 10,
                top: 10,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Same `Image.network` + auth-header resolution as `ProfileScreen._avatarImage`
  /// — null falls back to the person icon.
  ImageProvider? _profileImageProvider(ClinicUser? user) {
    final path = user?.profileImage;
    if (path == null || !ClinicSystemApiService.isRemoteFileRef(path)) return null;
    final api = ClinicSystemApiService();
    return NetworkImage(api.absoluteFileUrl(path), headers: api.fileAuthHeaders);
  }

  void _showAccountSheet(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    final permissions = context.read<PermissionProvider>();
    final updateProvider = context.read<UpdateProvider>();
    final isOnline = permissions.isCloudAuthenticated;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(l10n.translate('account_menu'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ),
                ListTile(
                  leading: Icon(isOnline ? Icons.cloud_done : Icons.cloud_off, color: isOnline ? Colors.green : Colors.red),
                  title: Text(isOnline ? 'Cloud OK' : 'Cloud Sync Off'),
                  subtitle: permissions.authError != null ? Text(permissions.authError!) : null,
                  trailing: !isOnline ? const Icon(Icons.build) : null,
                  onTap: !isOnline
                      ? () {
                          Navigator.pop(sheetContext);
                          _handleRepairCloud(context);
                        }
                      : null,
                ),
                if (updateProvider.hasUpdate)
                  ListTile(
                    leading: const Icon(Icons.system_update, color: Colors.red),
                    title: const Text('Update available'),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.pushNamed(context, '/settings');
                    },
                  ),
                if (permissions.canAccess('clinic_info'))
                  ListTile(
                    leading: const Icon(Icons.business_center),
                    title: Text(l10n.translate('clinic_info')),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Scaffold.of(context).openEndDrawer();
                    },
                  ),
                if (permissions.controlledClinic != null)
                  ListTile(
                    leading: const Icon(Icons.exit_to_app),
                    title: const Text('Exit Control'),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      permissions.exitClinic();
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.language),
                  title: Text(l10n.translate('language')),
                  trailing: DropdownButton<String>(
                    value: l10n.locale.languageCode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'en', child: Text('EN')),
                      DropdownMenuItem(value: 'ar', child: Text('AR')),
                    ],
                    onChanged: (value) {
                      if (value != null) l10n.setLocale(Locale(value));
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleRepairCloud(BuildContext context) async {
    final permissions = context.read<PermissionProvider>();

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

  /// The three metrics the old gradient header showed as big cards — kept, just
  /// as a slim scrollable chip row so they fit the flatter, whiter layout below.
  Widget _buildStatsChips(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final patientProvider = context.watch<PatientProvider>();
    final queueProvider = context.watch<QueueProvider>();
    final costProvider = context.watch<CostProvider>();

    final chips = [
      (l10n.translate('today_patients_metric'), '${patientProvider.getTodayPatientsCount()}', Icons.people_alt_rounded, Colors.teal),
      (l10n.translate('active_queue_metric'), '${queueProvider.queue.length}', Icons.access_time_filled_rounded, Colors.orange),
      (l10n.translate('daily_revenue_metric'), '\$${costProvider.getTodayRevenue()}', Icons.payments_rounded, Colors.green),
    ];

    return SizedBox(
      height: 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final (title, value, icon, color) = chips[index];
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 3))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: color, size: 18),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF1E1E2D))),
                    Text(title, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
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

  /// Same 4 modules `main_shell.dart` puts in the bottom nav (permission-gated
  /// the same way) — replaces the image's Medicines/Health Care/Vitamins/Baby
  /// Care quick-access row with this app's own top modules.
  Widget _buildQuickCategories(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();

    final items = <_QuickCategory>[
      if (permissions.canAccess('patients') || permissions.canAccess('patients_list'))
        _QuickCategory(l10n.translate('patients'), Icons.people_alt_rounded, Colors.teal, () => Navigator.pushNamed(context, '/patient_list')),
      if (permissions.canAccess('pharmacy'))
        _QuickCategory(l10n.translate('pharmacy'), Icons.local_pharmacy_rounded, Colors.indigo, () => Navigator.pushNamed(context, '/pharmacy')),
      if (permissions.canAccess('laboratory'))
        _QuickCategory(l10n.translate('laboratory'), Icons.biotech_rounded, Colors.purple, () => Navigator.pushNamed(context, '/laboratory')),
      if (permissions.canAccess('x_ray'))
        _QuickCategory(l10n.translate('x_ray'), Icons.document_scanner_rounded, Colors.blueGrey, () => Navigator.pushNamed(context, '/xray')),
    ];

    if (items.isEmpty) return const SizedBox.shrink();

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: items.map(_quickCategoryTile).toList(),
    );
  }

  Widget _quickCategoryTile(_QuickCategory item) {
    return GestureDetector(
      onTap: item.onTap,
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: item.color.withOpacity(0.15)),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: Icon(item.icon, color: item.color, size: 26),
          ),
          const SizedBox(height: 6),
          Text(item.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1E1E2D))),
        ],
      ),
    );
  }

  /// Replaces the image's "Upcoming Order" card with the next not-yet-called
  /// entry in today's queue.
  Widget _buildUpcomingSection(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final queue = context.watch<QueueProvider>().queue;
    final next = queue.isEmpty ? null : queue.firstWhere((q) => !q.isCalled, orElse: () => queue.first);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.translate('next_in_queue'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF1E1E2D))),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () => Navigator.pushNamed(context, '/queue'),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppTheme.primaryColor, AppTheme.primaryColor.withBlue(200)],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [BoxShadow(color: AppTheme.primaryColor.withOpacity(0.3), blurRadius: 16, offset: const Offset(0, 8))],
            ),
            child: next == null
                ? Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), shape: BoxShape.circle),
                        child: const Icon(Icons.event_available_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          l10n.translate('no_patients_waiting'),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), shape: BoxShape.circle),
                            child: const Icon(Icons.confirmation_number_rounded, color: Colors.white, size: 24),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  next.patientName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                                ),
                                Text(next.serviceType, style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 13)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Icon(Icons.tag, color: Colors.white.withOpacity(0.85), size: 16),
                          const SizedBox(width: 6),
                          Text('#${next.sequenceNumber}', style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 12, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 18),
                          Icon(Icons.access_time_rounded, color: Colors.white.withOpacity(0.85), size: 16),
                          const SizedBox(width: 6),
                          Text(
                            DateFormat('hh:mm a').format(next.timestamp),
                            style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  /// Replaces the image's "My Recent Orders" list with the most recently
  /// registered patients.
  Widget _buildRecentPatientsSection(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();
    if (!(permissions.canAccess('patients') || permissions.canAccess('patients_list'))) {
      return const SizedBox.shrink();
    }

    final recent = List.of(context.watch<PatientProvider>().patients)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final shown = recent.take(8).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(l10n.translate('recent_patients'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF1E1E2D))),
            GestureDetector(
              onTap: () => Navigator.pushNamed(context, '/patient_list'),
              child: Text(l10n.translate('see_all'), style: TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          Text(l10n.translate('no_recent_patients'), style: TextStyle(color: Colors.grey.shade500))
        else
          SizedBox(
            height: 108,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: shown.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) => _recentPatientCard(context, shown[index]),
            ),
          ),
      ],
    );
  }

  Widget _recentPatientCard(BuildContext context, Patient patient) {
    final l10n = context.watch<L10nProvider>();
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PatientDetailsScreen(patientId: patient.id))),
      child: Container(
        width: 168,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppTheme.primaryColor.withOpacity(0.1),
                  backgroundImage: _patientAvatarProvider(patient),
                  child: _patientAvatarProvider(patient) == null
                      ? Icon(Icons.person, color: AppTheme.primaryColor, size: 18)
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    patient.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E1E2D)),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text('${patient.age} • ${patient.sex}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(l10n.translate('view'), style: TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.w600, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  /// Same local-vs-remote resolution as `_patientFileImage` in
  /// patient_details_screen.dart — a patient's first photo, or null.
  ImageProvider? _patientAvatarProvider(Patient patient) {
    if (patient.imagePaths.isEmpty) return null;
    final path = patient.imagePaths.first;
    if (ClinicSystemApiService.isRemoteFileRef(path)) {
      final api = ClinicSystemApiService();
      return NetworkImage(api.absoluteFileUrl(path), headers: api.fileAuthHeaders);
    }
    final file = File(path);
    return file.existsSync() ? FileImage(file) : null;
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

  void _showSettings(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const LanguageSettingsDialog(),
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

class _QuickCategory {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  _QuickCategory(this.label, this.icon, this.color, this.onTap);
}
