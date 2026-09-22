import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/clinic_user.dart';
import '../models/patient.dart';
import '../services/clinic_system_api_service.dart';
import 'patient_details_screen.dart';
import 'profile_screen.dart';
import 'settings_dialog.dart';
import '../widgets/shell_menu_scope.dart';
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
import '../providers/cost_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/message_provider.dart';
import '../models/chat_message.dart';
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
  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchExpanded = false;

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
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _expandSearch() {
    setState(() => _isSearchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocusNode.requestFocus());
  }

  void _collapseSearch() {
    setState(() {
      _isSearchExpanded = false;
      _searchController.clear();
    });
    _searchFocusNode.unfocus();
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

  Future<void> _handleRefresh() async {
    await Future.wait([
      context.read<PatientProvider>().fetchInitialPatients(),
      context.read<QueueProvider>().fetchInitialQueue(),
      context.read<CostProvider>().fetchInitialCosts(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3FAF8),
      body: SafeArea(
        child: RefreshIndicator(
          color: DashTheme.primary,
          onRefresh: _handleRefresh,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _buildHeader(context)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildNextAppointmentCard(context),
                      const SizedBox(height: 16),
                      _buildMetricsRow(context),
                      const SizedBox(height: 16),
                      _buildRecentPatientsSection(context),
                      const SizedBox(height: 8),
                      _buildCategorizedActions(context),
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      // Lifted clear of MainShell's floating Instagram-style footer, which this screen has no
      // other way to know the height of — it's positioned on top of this Scaffold's content
      // rather than reserving space for it, so the FAB otherwise ends up peeking out from
      // behind it at the default bottom-right spot.
      floatingActionButton: context.watch<PermissionProvider>().canAccess('messages')
          ? Padding(
              padding: const EdgeInsets.only(bottom: 90),
              child: FloatingActionButton.extended(
                onPressed: () => _showQuickCallSheet(context),
                backgroundColor: Colors.red.shade600,
                icon: const Icon(Icons.campaign_rounded, color: Colors.white),
                label: Text(
                  context.watch<L10nProvider>().translate('quick_call'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            )
          : null,
    );
  }

  /// One-tap alert for staff who can't step away to type a message — reuses the same messaging
  /// backend (direct message to every RECEPTION-role account, or a broadcast) that Messages
  /// already sends over, so it shows up there too and still fires a push notification.
  void _showQuickCallSheet(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.translate('quick_call'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              _quickCallButton(
                sheetContext: sheetContext,
                icon: Icons.support_agent,
                color: Colors.blue.shade700,
                label: l10n.translate('call_reception'),
                onTap: () => _sendQuickCall(context, role: 'RECEPTION', bodyKey: 'quick_call_reception_body'),
              ),
              const SizedBox(height: 12),
              _quickCallButton(
                sheetContext: sheetContext,
                icon: Icons.emergency_share,
                color: Colors.red.shade700,
                label: l10n.translate('request_assistance'),
                onTap: () => _sendQuickCall(context, role: null, bodyKey: 'quick_call_assistance_body'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickCallButton({
    required BuildContext sheetContext,
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: () {
          Navigator.pop(sheetContext);
          onTap();
        },
        icon: Icon(icon, color: Colors.white),
        label: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  /// [role] targets every staff account with that server role (falling back to a broadcast if
  /// none are registered, so the call still reaches someone instead of silently going nowhere);
  /// null broadcasts to the whole clinic directly.
  Future<void> _sendQuickCall(BuildContext context, {required String? role, required String bodyKey}) async {
    final l10n = context.read<L10nProvider>();
    final messageProvider = context.read<MessageProvider>();
    final currentUser = context.read<PermissionProvider>().currentUser;
    final body = '🔔 ${l10n.translate(bodyKey)} — ${currentUser?.username ?? ''}';

    try {
      final targets = role == null ? const <StaffDirectoryEntry>[] : messageProvider.staff.where((s) => s.defaultRole == role).toList();
      if (role != null && targets.isNotEmpty) {
        for (final target in targets) {
          await messageProvider.send(recipientId: target.id, body: body);
        }
      } else {
        await messageProvider.send(recipientId: null, body: body);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.translate('quick_call_sent'))));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Widget _buildHeader(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final user = context.watch<PermissionProvider>().currentUser;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: _isSearchExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: Row(
              children: [
                // Opens the same Settings side panel as the shell's floating footer (see
                // MainShell/ShellMenuScope) — profile/photo, language and clinic info all live
                // there now instead of a separate drawer, so this row stays to just the essentials.
                IconButton(
                  icon: const Icon(Icons.menu, color: DashTheme.textDark),
                  onPressed: ShellMenuScope.maybeOf(context),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.translate('welcome_back'),
                        style: const TextStyle(color: DashTheme.textMuted, fontSize: 13),
                      ),
                      Text(
                        user?.username ?? 'Guest',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: DashTheme.textDark, fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.search, color: DashTheme.textDark),
                  onPressed: _expandSearch,
                ),
                _buildNotificationBell(context),
                _buildProfileAvatar(context, user),
                Consumer<UpdateProvider>(
                  builder: (context, updateProvider, child) {
                    if (!updateProvider.hasUpdate) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8.0),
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
                            style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            secondChild: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: DashTheme.textDark),
                    onPressed: _collapseSearch,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: l10n.translate('search_hint_dashboard'),
                        border: InputBorder.none,
                        isCollapsed: true,
                      ),
                      onChanged: (val) {
                        // Implement global search if needed
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.qr_code_scanner, color: DashTheme.primary),
                    onPressed: () => _showBarcodeScanner(context),
                  ),
                ],
              ),
            ),
          ),
          if (!_isSearchExpanded && context.watch<PermissionProvider>().controlledClinic != null)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => context.read<PermissionProvider>().exitClinic(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: DashTheme.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.exit_to_app, color: DashTheme.primary, size: 14),
                        SizedBox(width: 4),
                        Text('Exit Control', style: TextStyle(color: DashTheme.primary, fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Real data only — the soonest upcoming visit among patients with a scheduled `nextVisit`,
  /// or an honest empty state (see [NextAppointmentCard]) when nothing is scheduled.
  Widget _buildNextAppointmentCard(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final patientProvider = context.watch<PatientProvider>();
    final now = DateTime.now();
    final upcoming = patientProvider.appointments.where((p) => p.nextVisit != null && p.nextVisit!.isAfter(now)).toList()
      ..sort((a, b) => a.nextVisit!.compareTo(b.nextVisit!));

    return NextAppointmentCard(
      appointment: upcoming.isNotEmpty ? upcoming.first : null,
      onTap: () => Navigator.pushNamed(context, '/appointments'),
      titleLabel: l10n.translate('next_visit'),
      emptyLabel: l10n.translate('no_appointments'),
      viewLabel: l10n.translate('my_appointments'),
    );
  }

  Widget _buildMetricsRow(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final patientProvider = context.watch<PatientProvider>();
    final queueProvider = context.watch<QueueProvider>();

    // Exactly 3 metrics, always — a fixed-width horizontal scroller left them clipped or
    // unevenly spaced depending on screen width, so lay them out as equal columns instead.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DashboardMetricCard(
              title: l10n.translate('today_patients_metric'),
              value: '${patientProvider.getTodayPatientsCount()}',
              icon: Icons.people_alt_rounded,
              color: DashTheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DashboardMetricCard(
              title: l10n.translate('active_queue_metric'),
              value: '${queueProvider.queue.length}',
              icon: Icons.access_time_filled_rounded,
              color: Colors.orange.shade700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DashboardMetricCard(
              title: l10n.translate('daily_revenue_metric'),
              value: '\$${context.watch<CostProvider>().getTodayRevenue()}',
              icon: Icons.payments_rounded,
              color: Colors.green.shade700,
            ),
          ),
        ],
      ),
    );
  }

  /// Most recently registered patients — a quick way back into a record that isn't necessarily
  /// today's queue or an upcoming appointment.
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
            Text(l10n.translate('recent_patients'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: DashTheme.textDark)),
            GestureDetector(
              onTap: () => Navigator.pushNamed(context, '/patient_list'),
              child: Text(l10n.translate('see_all'), style: const TextStyle(color: DashTheme.primary, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          Text(l10n.translate('no_recent_patients'), style: TextStyle(color: Colors.grey.shade500))
        else
          SizedBox(
            height: 100,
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
        width: 160,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(DashTheme.cardRadius),
          boxShadow: DashTheme.cardShadow(opacity: 0.04, blur: 10, dy: 4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: DashTheme.primaryLight,
                  backgroundImage: _patientAvatarProvider(patient),
                  child: _patientAvatarProvider(patient) == null
                      ? const Icon(Icons.person, color: DashTheme.primary, size: 16)
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    patient.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: DashTheme.textDark),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text('${patient.age} • ${patient.sex}', style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(l10n.translate('view'), style: const TextStyle(color: DashTheme.primary, fontWeight: FontWeight.w600, fontSize: 11)),
            ),
          ],
        ),
      ),
    );
  }

  /// Same local-vs-remote resolution as `_patientFileImage` in patient_details_screen.dart —
  /// a patient's first photo, or null.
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

  Widget _buildNotificationBell(BuildContext context) {
    final unreadCount = context.watch<MessageProvider>().unreadCount;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          icon: const Icon(Icons.notifications_none_rounded, color: DashTheme.textDark),
          onPressed: () => Navigator.pushNamed(context, '/messages'),
        ),
        if (unreadCount > 0)
          Positioned(
            right: 10,
            top: 10,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildProfileAvatar(BuildContext context, ClinicUser? user) {
    final path = user?.profileImage;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
      child: CircleAvatar(
        radius: 18,
        backgroundColor: DashTheme.primaryLight,
        child: ClipOval(child: _profileAvatarImage(path)),
      ),
    );
  }

  Widget _profileAvatarImage(String? path) {
    if (path == null) {
      return const Icon(Icons.person, size: 20, color: DashTheme.primary);
    }
    if (!ClinicSystemApiService.isRemoteFileRef(path)) {
      // Local-only accounts (the super-admin) store their picture on-device instead of on the
      // clinic-system server — see PermissionProvider.updateProfileImage.
      final file = File(path);
      if (!file.existsSync()) return const Icon(Icons.person, size: 20, color: DashTheme.primary);
      return Image.file(file, width: 36, height: 36, fit: BoxFit.cover);
    }
    final api = ClinicSystemApiService();
    return Image.network(
      api.absoluteFileUrl(path),
      width: 36,
      height: 36,
      fit: BoxFit.cover,
      headers: api.fileAuthHeaders,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : const CircularProgressIndicator(strokeWidth: 2, color: DashTheme.primary),
      errorBuilder: (context, error, stackTrace) => const Icon(Icons.person, size: 20, color: DashTheme.primary),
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
      // Moved off the bottom nav bar (used to permanently occupy a tab each, crowding it for
      // any role holding several of these permissions at once) and into this grid instead.
      if (permissions.canAccess('x_ray'))
        _actionData(l10n.translate('x_ray'), Icons.document_scanner, Colors.blueGrey.shade700, () => Navigator.pushNamed(context, '/xray')),
      if (permissions.canAccess('pharmacy'))
        _actionData(l10n.translate('pharmacy'), Icons.local_pharmacy, Colors.pink.shade600, () => Navigator.pushNamed(context, '/pharmacy')),
      if (permissions.canAccess('laboratory'))
        _actionData(l10n.translate('laboratory'), Icons.biotech, Colors.deepPurple.shade400, () => Navigator.pushNamed(context, '/laboratory')),
      if (permissions.canAccess('cosmetic'))
        _actionData(l10n.translate('cosmetic'), Icons.spa, Colors.purple.shade300, () => Navigator.pushNamed(context, '/cosmetic')),
    ];

    final financialActions = [
      if (permissions.canAccess('cost'))
        _actionData(l10n.translate('cost'), Icons.attach_money, Colors.green.shade700, () => Navigator.pushNamed(context, '/costs')),
      if (permissions.canAccess('expenses'))
        _actionData(l10n.translate('expenses'), Icons.money_off, Colors.red.shade800, () => Navigator.pushNamed(context, '/expenses')),
      if (permissions.canAccess('cost'))
        _actionData(l10n.translate('dept_finance'), Icons.pie_chart, Colors.indigo, () => Navigator.pushNamed(context, '/departmental_finance')),
      if (permissions.canAccess('cost'))
        _actionData(l10n.translate('reports_title'), Icons.insert_chart, Colors.indigo.shade700, () => Navigator.pushNamed(context, '/reports')),
      // Also moved off the bottom nav bar, same reasoning as the clinical modules above.
      if (permissions.canAccess('cost'))
        _actionData(l10n.translate('accountant'), Icons.account_balance_wallet, Colors.brown.shade700, () => Navigator.pushNamed(context, '/accountant')),
    ];

    final messages = context.watch<MessageProvider>();
    final opsActions = [
      if (permissions.canAccess('stock'))
        _actionData(l10n.translate('inventory'), Icons.inventory, Colors.brown.shade700, () => Navigator.pushNamed(context, '/stock')),
      if (permissions.canAccess('inventory_todo'))
        _actionData('Inventory To-Do', Icons.fact_check_outlined, Colors.teal.shade700, () => Navigator.pushNamed(context, '/inventory_todo')),
      if (permissions.canAccess('dashboard_todo'))
        _actionData(l10n.translate('todo_list'), Icons.check_circle_outline, Colors.orange.shade800, () => Navigator.pushNamed(context, '/todo')),
      if (permissions.canAccess('messages'))
        _actionData(
          l10n.translate('messages'),
          Icons.forum_outlined,
          Colors.cyan.shade700,
          () => Navigator.pushNamed(context, '/messages'),
          badgeCount: messages.unreadCount,
        ),
      if (permissions.currentUser?.defaultRole == UserRole.doctor)
        _actionData(l10n.translate('doctor_dashboard'), Icons.dashboard_customize, Colors.indigo.shade600, () => Navigator.pushNamed(context, '/doctor_dashboard')),
      if (permissions.canAccess('ai_assistant'))
        _actionData(l10n.translate('ai_assistant_button'), Icons.auto_awesome, Colors.deepPurple.shade400, () => Navigator.pushNamed(context, '/ai_assistant')),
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
    // Fixed 3 columns — the same column count as the metrics row above (today's patients / queue /
    // revenue) — so this grid reads as that row continuing downward instead of a differently-tiled
    // widget. childAspectRatio is tuned for the tile's actual content now (a small icon roundel
    // plus up to two lines of a short label), not left over from the old bigger centered-icon tile.
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.92,
      ),
      itemCount: actions.length,
      itemBuilder: (context, index) {
        final action = actions[index];
        return DashboardActionTile(
          title: action['title'],
          icon: action['icon'],
          color: action['color'],
          onTap: action['onTap'],
          badgeCount: action['badgeCount'] as int?,
        );
      },
    );
  }

  Map<String, dynamic> _actionData(String title, IconData icon, Color color, VoidCallback onTap, {int? badgeCount}) {
    return {'title': title, 'icon': icon, 'color': color, 'onTap': onTap, 'badgeCount': badgeCount};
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
