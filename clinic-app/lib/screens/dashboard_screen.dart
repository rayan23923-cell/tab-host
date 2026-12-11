import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/clinic_user.dart';
import '../models/patient.dart';
import '../services/clinic_system_api_service.dart';
import 'patient_details_screen.dart';
import 'profile_screen.dart';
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
import '../providers/menu_prefs_provider.dart';
import '../widgets/update_banner.dart';
import '../widgets/qr_scanner_dialog.dart';
import '../providers/laboratory_provider.dart';

import '../widgets/dashboard_widgets.dart';
import '../models/pharmacy_transaction.dart';
import '../providers/pharmacy_provider.dart';
import 'menu_setup_screen.dart';
import 'pharmacy/ph_strings.dart';
import 'pharmacy/pharmacy_home_tab.dart' show sendPendingNow;

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchExpanded = false;
  String _query = '';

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
      _query = '';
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
    Theme.of(context); // rebuild the home screen's own colours when the appearance changes
    return Scaffold(
      backgroundColor: DashTheme.background,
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
                    children: _query.isNotEmpty
                        ? [_buildSearchResults(context), const SizedBox(height: 40)]
                        : [
                            _buildTodayLine(context),
                            _buildNextAppointmentCard(context),
                            _buildMetricsRow(context),
                            _buildPharmacyCard(context),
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
                  icon: Icon(Icons.menu, color: DashTheme.textDark),
                  onPressed: ShellMenuScope.maybeOf(context),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _greeting(l10n.isArabic),
                        style: TextStyle(color: DashTheme.textMuted, fontSize: 13),
                      ),
                      Text(
                        user?.username ?? 'Guest',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: DashTheme.textDark, fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.search, color: DashTheme.textDark),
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
                        onTap: () => showUpdateSheet(context),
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
                color: DashTheme.card,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back, color: DashTheme.textDark),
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
                      onChanged: (val) => setState(() => _query = val.trim()),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.qr_code_scanner, color: DashTheme.primary),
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
                    child: Row(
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
    if (!context.watch<PermissionProvider>().canAccess('appointments')) return const SizedBox.shrink();
    final patientProvider = context.watch<PatientProvider>();
    final now = DateTime.now();
    final upcoming = patientProvider.appointments.where((p) => p.nextVisit != null && p.nextVisit!.isAfter(now)).toList()
      ..sort((a, b) => a.nextVisit!.compareTo(b.nextVisit!));

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: NextAppointmentCard(
        appointment: upcoming.isNotEmpty ? upcoming.first : null,
        onTap: () => Navigator.pushNamed(context, '/appointments'),
        titleLabel: l10n.translate('next_visit'),
        emptyLabel: l10n.translate('no_appointments'),
        viewLabel: l10n.translate('my_appointments'),
      ),
    );
  }

  String _greeting(bool ar) {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 12) return ar ? 'صباح الخير،' : 'Good morning,';
    if (h >= 12 && h < 17) return ar ? 'مساء الخير،' : 'Good afternoon,';
    return ar ? 'مساء الخير،' : 'Good evening,';
  }

  /// Today's date, and how much is waiting in the queue, in one quiet line.
  Widget _buildTodayLine(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    final now = DateTime.now();
    const daysAr = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const daysEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const monthsAr = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
    const monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final date = ar
        ? '${daysAr[now.weekday - 1]} ${now.day} ${monthsAr[now.month - 1]} ${now.year}'
        : '${daysEn[now.weekday - 1]}, ${now.day} ${monthsEn[now.month - 1]} ${now.year}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(Icons.calendar_today_rounded, size: 14, color: DashTheme.textMuted),
          const SizedBox(width: 6),
          Text(date, style: TextStyle(color: DashTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  /// Only the figures this user may see: patients, queue and the clinic's revenue each need their
  /// own permission, so a pharmacist or receptionist isn't shown the clinic's takings.
  Widget _buildMetricsRow(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();
    final patientProvider = context.watch<PatientProvider>();
    final queueProvider = context.watch<QueueProvider>();

    final metrics = <Widget>[
      if (permissions.canAccess('patients') || permissions.canAccess('patients_list'))
        DashboardMetricCard(
          title: l10n.translate('today_patients_metric'),
          value: '${patientProvider.getTodayPatientsCount()}',
          icon: Icons.people_alt_rounded,
          color: DashTheme.primary,
          onTap: () => Navigator.pushNamed(context, '/patient_list'),
        ),
      if (permissions.canAccess('queue'))
        DashboardMetricCard(
          title: l10n.translate('active_queue_metric'),
          value: '${queueProvider.queue.length}',
          icon: Icons.access_time_filled_rounded,
          color: Colors.orange.shade700,
          onTap: () => Navigator.pushNamed(context, '/queue'),
        ),
      if (permissions.canAccess('cost'))
        DashboardMetricCard(
          title: l10n.translate('daily_revenue_metric'),
          value: '\$${context.watch<CostProvider>().getTodayRevenue()}',
          icon: Icons.payments_rounded,
          color: Colors.green.shade700,
          onTap: () => Navigator.pushNamed(context, '/costs'),
        ),
    ];
    if (metrics.isEmpty) return const SizedBox.shrink();

    // Equal columns rather than a fixed-width scroller, which clipped or spaced them unevenly.
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < metrics.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: metrics[i]),
            ],
          ],
        ),
      ),
    );
  }

  /// For anyone who works in the pharmacy: today's sales, what's running low, unsent work, and
  /// one tap to a new sale.
  Widget _buildPharmacyCard(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    if (!permissions.canAccess('pharmacy') || !context.watch<MenuPrefsProvider>().isVisible('pharmacy')) {
      return const SizedBox.shrink();
    }
    final pharmacy = context.watch<PharmacyProvider>();
    final ar = context.watch<L10nProvider>().isArabic;
    final now = DateTime.now();
    final today = pharmacy.transactions.where((t) =>
        t.type == TransactionType.sale && t.date.year == now.year && t.date.month == now.month && t.date.day == now.day);
    final salesToday = today.fold<double>(0, (s, t) => s + t.totalAmount);
    final low = pharmacy.drugs.where((d) => d.quantity > 0 && d.isLowStock).length;
    final expired = pharmacy.drugs.where((d) => d.quantity > 0 && d.isExpired).length;
    final pending = pharmacy.pendingSyncCount;
    final canSell = permissions.canAccess('pharmacy_tabs_sales') || permissions.canAccess('pharmacy_tabs_pending');
    final canSeeStock = permissions.canAccess('pharmacy_tabs_inventory');

    Widget stat(String value, String label, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: color)),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: DashTheme.textMuted)),
            ],
          ),
        );

    Widget chip(IconData icon, String text, Color color, VoidCallback onTap) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6, top: 8),
          child: ActionChip(
            avatar: Icon(icon, size: 16, color: color),
            label: Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
            backgroundColor: color.withOpacity(0.08),
            side: BorderSide.none,
            visualDensity: VisualDensity.compact,
            onPressed: onTap,
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        decoration: BoxDecoration(
          color: DashTheme.card,
          borderRadius: BorderRadius.circular(DashTheme.cardRadius),
          boxShadow: DashTheme.cardShadow(),
          border: DashTheme.cardBorder,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: Colors.pink.shade50, shape: BoxShape.circle),
                  child: Icon(Icons.local_pharmacy, color: Colors.pink.shade600, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(ar ? 'الصيدلية اليوم' : 'Pharmacy today',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: DashTheme.textDark)),
                ),
                if (canSell)
                  FilledButton.icon(
                    onPressed: () => Navigator.pushNamed(context, '/pharmacy', arguments: 'sales'),
                    icon: const Icon(Icons.point_of_sale, size: 18),
                    label: Text(ar ? 'بيع جديد' : 'New sale'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.pink.shade600,
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  )
                else
                  TextButton(
                    onPressed: () => Navigator.pushNamed(context, '/pharmacy'),
                    child: Text(ar ? 'فتح' : 'Open'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                stat(phMoney(context, salesToday), ar ? 'مبيعات اليوم (هذا الجهاز)' : "Today's sales (this device)", Colors.green.shade700),
                stat('${today.length}', ar ? 'عدد الفواتير' : 'Invoices', DashTheme.textDark),
                stat('${pharmacy.drugs.where((d) => d.quantity > 0).length}', ar ? 'أصناف متوفرة' : 'Items in stock', DashTheme.primary),
              ],
            ),
            if (low > 0 || expired > 0 || pending > 0)
              Wrap(
                children: [
                  if (pending > 0)
                    chip(Icons.cloud_upload_outlined, ar ? '$pending بانتظار الإرسال' : '$pending waiting to send', Colors.orange.shade800,
                        () => sendPendingNow(context)),
                  if (low > 0 && canSeeStock)
                    chip(Icons.trending_down, ar ? '$low صنف قارب على النفاد' : '$low running low', Colors.red.shade700,
                        () => Navigator.pushNamed(context, '/pharmacy', arguments: 'home')),
                  if (expired > 0 && canSeeStock)
                    chip(Icons.event_busy, ar ? '$expired صنف منتهي' : '$expired expired', Colors.brown,
                        () => Navigator.pushNamed(context, '/pharmacy', arguments: 'home')),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// What the search box finds: the sections this user can open, and patients by name or phone.
  Widget _buildSearchResults(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final ar = l10n.isArabic;
    final permissions = context.watch<PermissionProvider>();
    final q = _query.toLowerCase();

    final actions = [
      for (final g in _actionGroups(context))
        for (final a in g.actions)
          if ((a['title'] as String).toLowerCase().contains(q)) a,
    ];
    final canPatients = permissions.canAccess('patients') || permissions.canAccess('patients_list');
    final patients = canPatients
        ? context
            .watch<PatientProvider>()
            .patients
            .where((p) => p.name.toLowerCase().contains(q) || p.phone.contains(q))
            .take(15)
            .toList()
        : const <Patient>[];

    if (actions.isEmpty && patients.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Column(
            children: [
              Icon(Icons.search_off, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 8),
              Text(ar ? 'لا توجد نتائج لـ «$_query»' : 'Nothing matches "$_query"', style: TextStyle(color: DashTheme.textMuted)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (actions.isNotEmpty) ...[
          DashboardSectionHeader(title: ar ? 'الأقسام' : 'Sections', icon: Icons.apps),
          _buildActionGrid(context, actions),
        ],
        if (patients.isNotEmpty) ...[
          DashboardSectionHeader(title: l10n.translate('patients'), icon: Icons.people_outline),
          Container(
            decoration: BoxDecoration(
              color: DashTheme.card,
              borderRadius: BorderRadius.circular(DashTheme.cardRadius),
              boxShadow: DashTheme.cardShadow(opacity: 0.04),
              border: DashTheme.cardBorder,
            ),
            child: Column(
              children: [
                for (final p in patients)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: DashTheme.primaryLight,
                      backgroundImage: _patientAvatarProvider(p),
                      child: _patientAvatarProvider(p) == null ? Icon(Icons.person, color: DashTheme.primary, size: 18) : null,
                    ),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text([p.age, p.sex, if (p.phone.isNotEmpty) p.phone].join(' • ')),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PatientDetailsScreen(patientId: p.id))),
                  ),
              ],
            ),
          ),
        ],
      ],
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
            Text(l10n.translate('recent_patients'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: DashTheme.textDark)),
            GestureDetector(
              onTap: () => Navigator.pushNamed(context, '/patient_list'),
              child: Text(l10n.translate('see_all'), style: TextStyle(color: DashTheme.primary, fontWeight: FontWeight.w600, fontSize: 13)),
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
          color: DashTheme.card,
          borderRadius: BorderRadius.circular(DashTheme.cardRadius),
          boxShadow: DashTheme.cardShadow(opacity: 0.04, blur: 10, dy: 4),
          border: DashTheme.cardBorder,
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
                      ? Icon(Icons.person, color: DashTheme.primary, size: 16)
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    patient.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: DashTheme.textDark),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text('${patient.age} • ${patient.sex}', style: TextStyle(fontSize: 10.5, color: DashTheme.textMuted)),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(l10n.translate('view'), style: TextStyle(color: DashTheme.primary, fontWeight: FontWeight.w600, fontSize: 11)),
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
          icon: Icon(Icons.notifications_none_rounded, color: DashTheme.textDark),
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
      return Icon(Icons.person, size: 20, color: DashTheme.primary);
    }
    if (!ClinicSystemApiService.isRemoteFileRef(path)) {
      // Local-only accounts (the super-admin) store their picture on-device instead of on the
      // clinic-system server — see PermissionProvider.updateProfileImage.
      final file = File(path);
      if (!file.existsSync()) return Icon(Icons.person, size: 20, color: DashTheme.primary);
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
          progress == null ? child : CircularProgressIndicator(strokeWidth: 2, color: DashTheme.primary),
      errorBuilder: (context, error, stackTrace) => Icon(Icons.person, size: 20, color: DashTheme.primary),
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

  /// The home-screen sections this user may open and chose to see, in their three groups.
  List<({String title, IconData icon, List<Map<String, dynamic>> actions})> _actionGroups(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissions = context.watch<PermissionProvider>();
    final menu = context.watch<MenuPrefsProvider>();
    // A section shows when the user may open it and chose to see it (menu_setup_screen.dart).
    bool show(String section) => menu.isVisible(section) && menuSections.firstWhere((s) => s.key == section).allowed(permissions);

    final clinicalActions = [
      if (show('patients'))
        _actionData(l10n.translate('patients'), Icons.people, Colors.teal, () => Navigator.pushNamed(context, '/patient_list')),
      if (show('appointments'))
        _actionData(l10n.translate('appointments'), Icons.calendar_month, Colors.blue.shade800, () => Navigator.pushNamed(context, '/appointments')),
      if (show('queue'))
        _actionData(l10n.translate('queue'), Icons.queue, Colors.teal, () => Navigator.pushNamed(context, '/queue')),
      if (show('prescription'))
        _actionData(l10n.translate('prescription'), Icons.assignment, Colors.purple, () => Navigator.pushNamed(context, '/prescription')),
      // Moved off the bottom nav bar (used to permanently occupy a tab each, crowding it for
      // any role holding several of these permissions at once) and into this grid instead.
      if (show('x_ray'))
        _actionData(l10n.translate('x_ray'), Icons.document_scanner, Colors.blueGrey.shade700, () => Navigator.pushNamed(context, '/xray')),
      if (show('pharmacy'))
        _actionData(l10n.translate('pharmacy'), Icons.local_pharmacy, Colors.pink.shade600, () => Navigator.pushNamed(context, '/pharmacy')),
      if (show('laboratory'))
        _actionData(l10n.translate('laboratory'), Icons.biotech, Colors.deepPurple.shade400, () => Navigator.pushNamed(context, '/laboratory')),
      if (show('cosmetic'))
        _actionData(l10n.translate('cosmetic'), Icons.spa, Colors.purple.shade300, () => Navigator.pushNamed(context, '/cosmetic')),
    ];

    final financialActions = [
      if (show('patients') && (permissions.canAccess('cost') || permissions.canAccess('patient_tabs_costs')))
        _actionData(l10n.isArabic ? 'المديونون ونسب الأطباء' : 'Debtors & doctor shares', Icons.account_balance_wallet_rounded, const Color(0xFF0F766E), () => Navigator.pushNamed(context, '/dental_accounts')),
      if (show('cost'))
        _actionData(l10n.translate('cost'), Icons.attach_money, Colors.green.shade700, () => Navigator.pushNamed(context, '/costs')),
      if (show('expenses'))
        _actionData(l10n.translate('expenses'), Icons.money_off, Colors.red.shade800, () => Navigator.pushNamed(context, '/expenses')),
      if (show('dept_finance'))
        _actionData(l10n.translate('dept_finance'), Icons.pie_chart, Colors.indigo, () => Navigator.pushNamed(context, '/departmental_finance')),
      if (show('reports'))
        _actionData(l10n.translate('reports_title'), Icons.insert_chart, Colors.indigo.shade700, () => Navigator.pushNamed(context, '/reports')),
      // Also moved off the bottom nav bar, same reasoning as the clinical modules above.
      if (show('accountant'))
        _actionData(l10n.translate('accountant'), Icons.account_balance_wallet, Colors.brown.shade700, () => Navigator.pushNamed(context, '/accountant')),
    ];

    final messages = context.watch<MessageProvider>();
    final opsActions = [
      if (show('stock'))
        _actionData(l10n.translate('inventory'), Icons.inventory, Colors.brown.shade700, () => Navigator.pushNamed(context, '/stock')),
      if (show('inventory_todo'))
        _actionData(l10n.translate('inventory_todo'), Icons.fact_check_outlined, Colors.teal.shade700, () => Navigator.pushNamed(context, '/inventory_todo')),
      if (show('todo'))
        _actionData(l10n.translate('todo_list'), Icons.check_circle_outline, Colors.orange.shade800, () => Navigator.pushNamed(context, '/todo')),
      if (show('messages'))
        _actionData(
          l10n.translate('messages'),
          Icons.forum_outlined,
          Colors.cyan.shade700,
          () => Navigator.pushNamed(context, '/messages'),
          badgeCount: messages.unreadCount,
        ),
      if (show('doctor_dashboard'))
        _actionData(l10n.translate('doctor_dashboard'), Icons.dashboard_customize, Colors.indigo.shade600, () => Navigator.pushNamed(context, '/doctor_dashboard')),
      if (show('ai_assistant'))
        _actionData(l10n.translate('ai_assistant_button'), Icons.auto_awesome, Colors.deepPurple.shade400, () => Navigator.pushNamed(context, '/ai_assistant')),
    ];

    return [
      (title: l10n.translate('clinical_services'), icon: Icons.medical_services_outlined, actions: clinicalActions),
      (title: l10n.translate('financial_management_header'), icon: Icons.account_balance_wallet_outlined, actions: financialActions),
      (title: l10n.translate('operations_header'), icon: Icons.settings_suggest_outlined, actions: opsActions),
    ].where((g) => g.actions.isNotEmpty).toList();
  }

  Widget _buildCategorizedActions(BuildContext context) {
    final groups = _actionGroups(context);
    final ar = context.watch<L10nProvider>().isArabic;
    void customize() => Navigator.push(context, MaterialPageRoute(builder: (_) => const MenuSetupScreen()));
    if (groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: TextButton.icon(
            onPressed: customize,
            icon: const Icon(Icons.dashboard_customize_outlined),
            label: Text(ar ? 'لا توجد أقسام معروضة. اختر الأقسام' : 'No sections shown. Choose sections'),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final g in groups) ...[
          DashboardSectionHeader(title: g.title, icon: g.icon),
          _buildActionGrid(context, g.actions),
        ],
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: customize,
            icon: const Icon(Icons.tune, size: 18),
            label: Text(ar ? 'تخصيص الأقسام' : 'Customize sections'),
          ),
        ),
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

  // Keyboard/handwriting help used to be duplicated here; the one actual entry point (Settings >
  // Keyboard) lives in settings_screen.dart, which now also covers iOS honestly instead of
  // silently no-opping there — see SettingsScreen._showKeyboardOptions/_showHandwritingHelp.


}
