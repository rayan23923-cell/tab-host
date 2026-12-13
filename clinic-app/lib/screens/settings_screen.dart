import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/clinic_provider.dart';
import '../widgets/appearance_sheet.dart';
import '../theme/app_theme.dart';
import '../providers/backup_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/queue_provider.dart';
import '../providers/drug_catalog_provider.dart';
import '../providers/prescription_history_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/cost_provider.dart';
import '../services/system_service.dart';
import '../services/clinic_system_api_service.dart';
import 'profile_screen.dart';
import 'notification_settings_screen.dart';
import 'settings_dialog.dart';
import '../providers/update_provider.dart';
import '../services/apk_update_feed.dart';
import '../services/app_edition.dart';
import '../widgets/update_banner.dart';
import 'menu_setup_screen.dart';
import 'server_printers_screen.dart';
import 'server_license_screen.dart';
import '../services/https_setup.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// What the search box at the top filters the menu by.
  String _q = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(String text) => _q.isEmpty || text.toLowerCase().contains(_q.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    Theme.of(context); // repaint the panel's own colours when the appearance changes
    final userProvider = context.watch<PermissionProvider>();
    final user = userProvider.currentUser;

    if (user == null) {
      return const Scaffold(body: Center(child: Text('Not logged in')));
    }

    return Scaffold(
      backgroundColor: AppTheme.palette.background,
      appBar: AppBar(
        title: Text(l10n.translate('settings')),
        elevation: 0,
        backgroundColor: AppTheme.palette.card,
        foregroundColor: AppTheme.palette.text,
      ),
      body: ListView(
        children: [
          const SizedBox(height: 12),
          // Profile Header Section
          _buildProfileHeader(context, user, l10n, userProvider),
          _buildQuickRow(context, l10n),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: l10n.isArabic ? 'ابحث في القائمة...' : 'Search the menu...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _q.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          _q = '';
                          _searchController.clear();
                        }),
                      ),
                isDense: true,
                filled: true,
                fillColor: AppTheme.palette.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppTheme.palette.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppTheme.palette.border)),
              ),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          const SizedBox(height: 8),
          
          // Language, theme, notifications and the account are in the quick row above, so they
          // aren't repeated here. Each item appears once, grouped by what it is about.
          _buildSettingsGroup(context, l10n.isArabic ? 'العيادة' : 'Clinic', [
            if (userProvider.canAccess('clinic_info'))
            _buildSettingItem(
              context,
              l10n.translate('clinic_info'),
              Icons.business_center_outlined,
              '/clinic_info',
              color: Colors.blueGrey.shade700,
            ),
            if (userProvider.canAccess('system_users'))
            _buildSettingItem(
              context,
              l10n.translate('system_users'),
              Icons.admin_panel_settings_outlined,
              '/system_users',
              color: Colors.brown,
            ),
            if (userProvider.canAccess('services'))
            _buildSettingItem(
              context,
              l10n.translate('services'),
              Icons.price_change_outlined,
              '/services',
              color: Colors.teal.shade800,
            ),
            if (userProvider.canAccess('services') || userProvider.canAccess('system_users'))
            _buildSettingItem(
              context,
              l10n.isArabic ? 'نسب الأطباء' : "Doctors' shares",
              Icons.percent_rounded,
              '/doctor_shares',
              color: Colors.teal,
            ),
            if (userProvider.canAccess('catalog_settings'))
            _buildSettingItem(
              context,
              l10n.translate('catalog'),
              Icons.book_outlined,
              '/catalog',
              color: Colors.green,
            ),
            if (userProvider.canAccess('conditions_settings'))
            _buildSettingItem(
              context,
              l10n.translate('medical_conditions'),
              Icons.health_and_safety_outlined,
              '/medical_conditions',
              color: Colors.redAccent,
            ),
            if (userProvider.canAccess('archived_patients'))
            _buildSettingItem(
              context,
              l10n.translate('archived_patients'),
              Icons.archive_outlined,
              '/archived_patients',
              color: Colors.orange.shade700,
            ),
            if (userProvider.canAccess('subscription'))
            _buildSettingItem(context, l10n.translate('subscription'), Icons.subscriptions, null),
          ]),

          _buildSettingsGroup(context, l10n.isArabic ? 'الطباعة' : 'Printing', [
            if (userProvider.canAccess('printers'))
            _buildSettingItem(
              context,
              l10n.translate('printers'),
              Icons.print_outlined,
              '/printer',
              color: Colors.blue,
            ),
            if (userProvider.canAccess('printers'))
            _buildSettingItem(
              context,
              l10n.isArabic ? 'طابعات السيرفر' : 'Server printers',
              Icons.dns_outlined,
              null,
              color: Colors.blue.shade800,
              subtitle: l10n.isArabic ? 'الطباعة من الويب على طابعة جهاز السيرفر' : "Print from the web on the server's printer",
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerPrintersScreen())),
            ),
            _buildSettingItem(
              context,
              l10n.isArabic ? 'ترخيص السيرفر' : 'Server licence',
              Icons.verified_user_outlined,
              null,
              color: Colors.green.shade700,
              subtitle: l10n.isArabic ? 'الفترة التجريبية وتفعيل السيرفر برمز' : 'The trial and activating the server with a code',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerLicenseScreen())),
            ),
            if (userProvider.canAccess('printing_settings'))
            _buildSettingItem(context, l10n.translate('printing_settings'), Icons.print_rounded, '/printing_settings'),
            if (userProvider.canAccess('designer'))
            _buildSettingItem(
              context,
              l10n.translate('designer'),
              Icons.design_services_outlined,
              '/ticket_designer',
              color: Colors.indigo,
            ),
            if (userProvider.canAccess('templates'))
            _buildSettingItem(
              context,
              l10n.translate('templates'),
              Icons.list_alt_outlined,
              '/templates',
              color: Colors.deepPurple,
            ),
          ]),

          _buildSettingsGroup(context, l10n.isArabic ? 'الشاشة والإدخال' : 'Screen & input', [
            _buildSettingItem(
              context,
              context.watch<L10nProvider>().isArabic ? 'اختيار الأقسام المعروضة' : 'Choose the sections shown',
              Icons.dashboard_customize_outlined,
              null,
              color: Colors.teal,
              subtitle: context.watch<L10nProvider>().isArabic ? 'أخفِ الأقسام التي لا تستخدمها' : "Hide the sections you don't use",
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MenuSetupScreen())),
            ),
            _buildSettingItem(
              context,
              l10n.translate('keyboard'),
              Icons.keyboard_outlined,
              null,
              color: Colors.blueGrey.shade800,
              onTap: () => _showKeyboardOptions(context),
            ),
             if (userProvider.canAccess('tv_setup'))
             _buildSettingItem(
              context,
              l10n.translate('tv_setup_short'),
              Icons.tv_outlined,
              '/tv_setup',
              color: Colors.blue.shade800,
            ),
          ]),

          _buildSettingsGroup(context, l10n.isArabic ? 'النظام' : 'System', [
            if (userProvider.canAccess('system_settings'))
            _buildSettingItem(
              context,
              l10n.translate('system_settings'),
              Icons.settings_applications_outlined,
              null,
              color: Colors.blueGrey,
              onTap: () => _showSystemSettingsDialog(context, l10n),
            ),
            if (userProvider.canAccess('backup'))
            _buildSettingItem(
              context,
              l10n.translate('backup'),
              Icons.backup_outlined,
              null,
              color: Colors.blueGrey.shade600,
              onTap: () => _showBackupDialog(context, l10n),
            ),
            _buildSettingItem(
              context,
              l10n.isArabic ? 'شهادة الاتصال الآمن (HTTPS)' : 'Secure connection certificate (HTTPS)',
              Icons.verified_user_outlined,
              null,
              color: Colors.green.shade700,
              subtitle: l10n.isArabic
                  ? 'تنزيل الشهادة وتثبيتها ليفتح النظام بالقفل الآمن'
                  : 'Download and install it so the system opens securely',
              onTap: () => HttpsSetup.open(),
            ),
            if (userProvider.canAccess('logs'))
            _buildSettingItem(
              context,
              l10n.translate('logs'),
              Icons.history_edu_outlined,
              '/logs',
              color: Colors.blueGrey,
            ),
          ]),

          _buildSettingsGroup(context, context.watch<L10nProvider>().isArabic ? 'الإصدار والتحديثات' : 'App Version & Updates', [
            Consumer<UpdateProvider>(
              builder: (context, update, child) {
                final ar = context.watch<L10nProvider>().isArabic;
                return ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: (update.hasUpdate ? Colors.red : Colors.blue).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      update.hasUpdate ? Icons.system_update_alt : Icons.info_outline, 
                      color: update.hasUpdate ? Colors.red : Colors.blue, 
                      size: 22
                    ),
                  ),
                  title: Text(
                    update.hasUpdate 
                      ? (ar ? 'يتوفر تحديث: ${update.availableUpdate?.version}' : 'New Update Available: ${update.availableUpdate?.version}')
                      : (ar ? 'إصدار التطبيق: ${update.currentVersion?.version ?? '-'}' : 'App Version: ${update.currentVersion?.version ?? 'Unknown'}'),
                    style: TextStyle(
                      fontSize: 15, 
                      fontWeight: update.hasUpdate ? FontWeight.bold : FontWeight.normal
                    ),
                  ),
                  subtitle: Text(
                    update.status == UpdateStatus.downloading 
                      ? '${ar ? 'جارٍ التحميل' : 'Downloading'}: ${(update.downloadProgress * 100).toInt()}%'
                      : update.status == UpdateStatus.downloaded
                        ? (ar ? 'تم التحميل، جاهز للتثبيت' : 'Update downloaded, ready to install')
                        : update.hasUpdate
                          ? (ar ? 'اضغط لعرض الجديد والتحديث' : 'Tap to see what\'s new')
                          : (update.status == UpdateStatus.checking
                              ? (ar ? 'جارٍ البحث عن تحديث...' : 'Checking for updates...')
                              : update.status == UpdateStatus.error
                                ? (ar ? 'تعذر الوصول لسيرفر التحديثات' : "Couldn't reach the update server")
                                : (ar ? 'التطبيق محدّث. اضغط للبحث عن تحديث' : 'Your app is up to date. Tap to check')),
                    style: TextStyle(
                      fontSize: 12, 
                      color: (update.hasUpdate || update.status == UpdateStatus.downloading) ? Colors.red.shade700 : Colors.grey
                    ),
                  ),
                  trailing: (update.status == UpdateStatus.checking || update.status == UpdateStatus.installing)
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : update.status == UpdateStatus.downloading
                      ? SizedBox(width: 24, height: 24, child: CircularProgressIndicator(value: update.downloadProgress, strokeWidth: 2))
                      : const Icon(Icons.chevron_right, size: 20, color: Colors.grey),
                  onTap: () {
                    if (update.hasUpdate) {
                      if (Platform.isAndroid) {
                        showUpdateSheet(context);
                      } else {
                        _showUpdateDetailsDialog(context, update);
                      }
                    } else {
                      update.checkForUpdate();
                    }
                  },
                  onLongPress: Platform.isAndroid ? () => _editUpdateMirror(context) : null,
                );
              },
            ),
            if (Platform.isAndroid) const _EditionTile(),
          ]),

          const SizedBox(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: () => _confirmLogout(context, l10n, userProvider),
              icon: const Icon(Icons.logout),
              label: Text(l10n.translate('logout')),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red,
                side: const BorderSide(color: Colors.red),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 48),
        ],
      ),
    );
  }

  /// Renders a user's avatar from clinic-system — same `Image.network` + auth-header approach as
  /// `_avatarImage` in `profile_screen.dart`.
  Widget _profileHeaderAvatar(String? path) {
    if (path == null) {
      return const Icon(Icons.person, size: 35, color: Colors.blue);
    }
    if (!ClinicSystemApiService.isRemoteFileRef(path)) {
      // Local-only accounts (the super-admin) store their picture on-device instead of on the
      // clinic-system server — see PermissionProvider.updateProfileImage.
      final file = File(path);
      if (!file.existsSync()) return const Icon(Icons.person, size: 35, color: Colors.blue);
      return Image.file(file, width: 70, height: 70, fit: BoxFit.cover);
    }
    final api = ClinicSystemApiService();
    return Image.network(
      api.absoluteFileUrl(path),
      width: 70,
      height: 70,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : const CircularProgressIndicator(strokeWidth: 2),
      errorBuilder: (context, error, stackTrace) => const Icon(Icons.person, size: 35, color: Colors.blue),
      headers: api.fileAuthHeaders,
    );
  }

  Widget _buildProfileHeader(BuildContext context, dynamic user, L10nProvider l10n, PermissionProvider userProvider) {
    return Container(
      color: AppTheme.palette.card,
      padding: const EdgeInsets.all(16),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const ProfileScreen())),
        child: Row(
          children: [
            CircleAvatar(
              radius: 35,
              backgroundColor: Colors.blue.shade50,
              child: ClipOval(child: _profileHeaderAvatar(user.profileImage as String?)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.username,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  Text(
                    userProvider.getRoleName(),
                    style: TextStyle(color: AppTheme.palette.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsGroup(BuildContext context, String title, List<Widget> items) {
    // While searching, a group keeps the items whose name matches; other rows (the update and
    // edition tiles) stay only when the group's own name matches. An empty group isn't shown.
    final shown = items.where((w) => w is _MenuItem ? (_matches(w.title) || _matches(title)) : _matches(title)).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14, // Slightly increased for readability
              fontWeight: FontWeight.bold,
              color: AppTheme.palette.textMuted, // Darker for better contrast
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppTheme.palette.card,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(AppTheme.palette.isDark ? 0 : 0.04), blurRadius: 10, offset: const Offset(0, 3))],
          ),
          child: Column(children: [
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 64, color: AppTheme.palette.border),
              shown[i],
            ],
          ]),
        ),
      ],
    );
  }

  /// One-tap shortcuts to what people change most: language, theme, notifications, their account.
  Widget _buildQuickRow(BuildContext context, L10nProvider l10n) {
    Widget button(IconData icon, String label, Color color, VoidCallback onTap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: color.withOpacity(0.12), shape: BoxShape.circle),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(height: 6),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        );
    return Container(
      color: AppTheme.palette.card,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Row(children: [
        button(Icons.language, l10n.translate('language'), Colors.teal,
            () => showDialog(context: context, builder: (context) => const LanguageSettingsDialog())),
        button(Icons.palette_outlined, l10n.translate('theme'), Colors.purple, () => _showThemeDialog(context, l10n)),
        button(Icons.notifications_active_outlined, l10n.isArabic ? 'الإشعارات' : 'Alerts', Colors.orange.shade800,
            () => Navigator.push(context, MaterialPageRoute(builder: (context) => const NotificationSettingsScreen()))),
        button(Icons.person_outline, l10n.isArabic ? 'حسابي' : 'My account', Colors.blue,
            () => Navigator.push(context, MaterialPageRoute(builder: (context) => const ProfileScreen()))),
      ]),
    );
  }

  Future<void> _confirmLogout(BuildContext context, L10nProvider l10n, PermissionProvider userProvider) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('logout')),
        content: Text(l10n.isArabic ? 'هل تريد تسجيل الخروج من هذا الجهاز؟' : 'Log out of this device?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.translate('cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.translate('logout')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await userProvider.logout();
    if (context.mounted) Navigator.of(context).pushReplacementNamed('/login');
  }

  Widget _buildSettingItem(
    BuildContext context,
    String title,
    IconData icon,
    String? route, {
    Color? color,
    VoidCallback? onTap,
    String? subtitle,
  }) {
    return _MenuItem(title: title, child: ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: (color ?? Colors.blue).withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: color ?? Colors.blue, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.normal),
      ),
      subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      trailing: const Icon(Icons.chevron_right, size: 20, color: Colors.grey),
      onTap: onTap ?? () {
        if (route != null) {
          Navigator.pushNamed(context, route);
        }
      },
    ));
  }

  void _showKeyboardOptions(BuildContext context) async {
    final l10n = context.read<L10nProvider>();
    const gboardPackage = 'com.google.android.inputmethod.latin';
    // Only meaningful on Android — Gboard ships no handwriting mode on iOS at all (checked below).
    final isGboardInstalled = Platform.isAndroid ? await SystemService().isAppInstalled(gboardPackage) : true;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (Platform.isAndroid && !isGboardInstalled)
              ListTile(
                leading: const Icon(Icons.download, color: Colors.red),
                title: Text(l10n.translate('keyboard_install_gboard'), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                subtitle: Text(l10n.translate('keyboard_install_gboard_desc')),
                onTap: () {
                   Navigator.pop(ctx);
                   SystemService().openPlayStore(gboardPackage);
                },
              ),
            ListTile(
              leading: const Icon(Icons.settings),
              title: Text(l10n.translate('keyboard_settings')),
              subtitle: Text(l10n.translate(Platform.isIOS ? 'keyboard_settings_desc_ios' : 'keyboard_settings_desc_android')),
              onTap: () {
                 Navigator.pop(ctx);
                 SystemService().openKeyboardSettings();
              },
            ),
            ListTile(
              leading: const Icon(Icons.keyboard),
              title: Text(l10n.translate('keyboard_switch_input')),
              subtitle: Text(l10n.translate(Platform.isIOS ? 'keyboard_switch_input_desc_ios' : 'keyboard_switch_input_desc')),
              // iOS has no external picker to open — switching keyboards mid-typing is done from
              // the keyboard itself (the globe key), which the subtitle above already explains.
              onTap: Platform.isIOS
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      SystemService().openInputMethodPicker();
                    },
            ),
             ListTile(
              leading: const Icon(Icons.help_outline, color: Colors.blue),
              title: Text(l10n.translate(Platform.isIOS ? 'keyboard_handwriting_help_ios' : 'keyboard_handwriting_help')),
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
    final l10n = context.read<L10nProvider>();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('keyboard_handwriting_dialog_title')),
        content: SingleChildScrollView(
          child: Platform.isIOS
              ? Text(l10n.translate('keyboard_handwriting_ios_body'))
              // Android body: this device's own confirmed working recipe (Gboard genuinely
              // supports Arabic handwriting here), kept verbatim rather than generalized.
              : const Column(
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
            child: Text(l10n.translate('close')),
          ),
          ElevatedButton(
             onPressed: () {
               Navigator.pop(ctx);
               if (Platform.isIOS) {
                 SystemService().searchAppStore('handwriting keyboard');
               } else {
                 SystemService().openPlayStore('com.google.android.inputmethod.latin');
               }
             },
             child: Text(l10n.translate(Platform.isIOS ? 'keyboard_search_app_store' : 'check_for_updates')),
          ),
        ],
      ),
    );
  }

  void _showBackupDialog(BuildContext context, L10nProvider l10n) {
    context.read<BackupProvider>().fetchBackups();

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
              const SizedBox(height: 12),
              Consumer<BackupProvider>(
                builder: (context, backup, child) {
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.withOpacity(0.2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_queue, color: Colors.blue),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                backup.googleAccount ?? 'Google Drive: Not Connected',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: backup.googleAccount != null ? Colors.blue : AppTheme.palette.textMuted,
                                ),
                              ),
                              if (backup.googleAccount == null)
                                const Text(
                                  'Login to enable cloud backups',
                                  style: TextStyle(fontSize: 11, color: Colors.grey),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => backup.signInGoogle(),
                          child: Text(backup.googleAccount != null ? 'Switch' : 'Login'),
                        ),
                      ],
                    ),
                  );
                },
              ),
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
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: backup.availableBackups.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, index) {
                        final item = backup.availableBackups[index];
                        return ListTile(
                          leading: Icon(
                            item.isLocal ? Icons.smartphone : Icons.cloud_done,
                            color: item.isLocal ? Colors.green : Colors.orange,
                          ),
                          title: Text(
                            item.date.toString().split('.')[0],
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(item.isLocal ? l10n.translate('local') : l10n.translate('remote')),
                          trailing: IconButton(
                            icon: const Icon(Icons.restore),
                            tooltip: l10n.translate('restore'),
                            onPressed: context.read<PermissionProvider>().canModifyData ? () => _confirmRestore(context, item, l10n) : null,
                          ),
                        );
                      },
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
                onPressed: backup.isLoading || !context.read<PermissionProvider>().canModifyData
                  ? null
                  : () async {
                      final success = await backup.createBackup();
                      if (ctx.mounted) {
                        backup.fetchBackups();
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

  void _confirmRestore(BuildContext context, dynamic item, L10nProvider l10n) {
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
              final success = await context.read<BackupProvider>().restoreBackup(item);

              if (context.mounted) {
                 ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(success ? 'Restore successful' : 'Restore failed'),
                      backgroundColor: success ? Colors.green : Colors.red,
                    ),
                 );
              }
            },
            child: Text(l10n.translate('restore'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showThemeDialog(BuildContext context, L10nProvider l10n) {
    showAppearanceSheet(context);
  }

  void _showSystemSettingsDialog(BuildContext context, L10nProvider l10n) {
    final nameController = TextEditingController(text: l10n.clinicName);
    final currencyController = TextEditingController(text: l10n.currencySymbol);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('system_settings')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(labelText: l10n.translate('clinic_name')),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: currencyController,
                decoration: InputDecoration(labelText: l10n.translate('currency')),
              ),
              const SizedBox(height: 24),
              const Divider(),
              Text(l10n.translate('language'), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              
              // Refactored Language Selector: Dropdown with Flags
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.palette.border),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: l10n.locale.languageCode,
                    isExpanded: true,
                    items: const [
                       DropdownMenuItem(
                        value: 'en',
                        child: Row(
                          children: [
                            Text('🇺🇸', style: TextStyle(fontSize: 20)),
                            SizedBox(width: 12),
                            Text('English'),
                          ],
                        ),
                      ),
                       DropdownMenuItem(
                        value: 'ar',
                        child: Row(
                          children: [
                            Text('🇮🇶', style: TextStyle(fontSize: 20)),
                            SizedBox(width: 12),
                            Text('العربية'),
                          ],
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        l10n.setLocale(Locale(val));
                        Navigator.pop(ctx);
                        // Re-open dialog to reflect language change if needed, or just close
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              // 1. Update L10nProvider (General Settings)
              l10n.setClinicName(nameController.text);
              l10n.setCurrencySymbol(currencyController.text);

              // 2. Update ClinicProvider (Detailed Info) - Solving persistence conflict
              context.read<ClinicProvider>().updateInfo(
                name: nameController.text,
              );

              Navigator.pop(ctx);
            } : null,
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
  }

  /// The clinic's own update server (tried before GitHub). Long-press the version row to change it.
  Future<void> _editUpdateMirror(BuildContext context) async {
    final ar = context.read<L10nProvider>().isArabic;
    final c = TextEditingController(text: await ApkUpdateFeed.savedMirror() ?? '');
    if (!context.mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(ar ? 'سيرفر التحديثات' : 'Update server'),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: 'http://1.2.3.4/azo-updates/latest.json',
            helperText: ar ? 'اتركه فارغًا لاستخدام الافتراضي' : 'Leave empty for the default',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ar ? 'حفظ' : 'Save')),
        ],
      ),
    );
    if (saved != true || !context.mounted) return;
    await ApkUpdateFeed.setMirror(c.text);
    if (context.mounted) await context.read<UpdateProvider>().checkForUpdate();
  }

  void _showUpdateDetailsDialog(BuildContext context, UpdateProvider update) {
    final version = update.availableUpdate;
    if (version == null) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.system_update, color: Colors.blue),
            const SizedBox(width: 12),
            const Text('New Update Ready'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Version: ${version.version}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Size: ${version.formattedFileSize}'),
            const SizedBox(height: 16),
            const Text('What\'s New:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(8),
              width: double.maxFinite,
              decoration: BoxDecoration(
                color: AppTheme.palette.cardAlt,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(version.releaseNotes),
            ),
            if (version.isMandatory) ...[
              const SizedBox(height: 16),
              const Row(
                children: [
                  Icon(Icons.warning, color: Colors.red, size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This is a mandatory update required for continued operation.',
                      style: TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          if (!version.isMandatory && update.status != UpdateStatus.downloading && update.status != UpdateStatus.installing)
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
          if (update.status == UpdateStatus.downloading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                   LinearProgressIndicator(value: update.downloadProgress),
                   const SizedBox(height: 4),
                   Text('${(update.downloadProgress * 100).toInt()}% downloaded', style: const TextStyle(fontSize: 10)),
                ],
              ),
            )
          else
            ElevatedButton(
              onPressed: update.status == UpdateStatus.installing 
                ? null 
                : () {
                  if (update.status == UpdateStatus.downloaded) {
                    update.installUpdate();
                  } else {
                    update.downloadUpdate();
                  }
                },
              child: Text(update.status == UpdateStatus.downloaded ? 'Install & Restart' : 'Download & Update'),
            ),
        ],
      ),
    );
  }
}

/// Which edition this device has (clinic only, or clinic + server), and a way to change it.
/// Moving to the edition with the server needs the system settings permission.
/// A menu row with the name the menu's search matches against.
class _MenuItem extends StatelessWidget {
  final String title;
  final Widget child;
  const _MenuItem({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

class _EditionTile extends StatefulWidget {
  const _EditionTile();

  @override
  State<_EditionTile> createState() => _EditionTileState();
}

/// This device's edition. The server is its own app now (Clinic Host, with its own updates), so
/// the only edition left to move to is «عيادة فقط»; a device that still carries the bundled
/// server is offered to move that server to its own app first.
class _EditionTileState extends State<_EditionTile> {
  String? _installed;
  bool _moved = false;
  bool _serverApp = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final installed = await AppEdition.current();
    final moved = await AppEdition.serverMoved();
    final serverApp = await AppEdition.serverAppInstalled();
    if (mounted) setState(() {
      _installed = installed;
      _moved = moved;
      _serverApp = serverApp;
    });
  }

  bool get _bundledServer => _installed == AppEdition.server && !_moved;

  Future<void> _openServer(BuildContext context, bool ar) async {
    // The bundled server's screen installs the server app and moves everything to it.
    final ok = _bundledServer
        ? (_serverApp ? await AppEdition.openServerApp(move: true) : await AppEdition.openBundledServer())
        : await AppEdition.openServerApp();
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ar
            ? 'ثبّت تطبيق السيرفر «Clinic Host» من صفحة إصدارات السيرفر (azo-clinic-host-android).'
            : 'Install the Clinic Host server app from the server releases (azo-clinic-host-android).'),
      ));
    }
    await _load();
  }

  Future<void> _pick(BuildContext context, bool ar) async {
    final update = context.read<UpdateProvider>();
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(ar ? 'نسخة التطبيق على هذا الجهاز' : 'App edition on this device'),
        children: [
          ListTile(
            leading: const Icon(Icons.phone_android),
            title: Text(AppEdition.label(AppEdition.clinic, ar)),
            subtitle: Text(_bundledServer
                ? (ar ? 'انقل السيرفر إلى تطبيقه أولاً، وإلا توقف مع التحديث' : 'Move the server to its own app first, or it stops with the update')
                : (ar ? 'لكل الأجهزة' : 'For every device')),
            enabled: !_bundledServer,
            trailing: _installed == AppEdition.clinic ? const Icon(Icons.check, color: Colors.green) : null,
            onTap: () => Navigator.pop(ctx, AppEdition.clinic),
          ),
          ListTile(
            leading: const Icon(Icons.dns),
            title: Text(ar ? 'سيرفر العيادة: تطبيق مستقل' : 'Clinic server: its own app'),
            subtitle: Text(_bundledServer
                ? (ar ? 'السيرفر ما زال داخل هذا التطبيق. اضغط لنقله إلى تطبيق «Clinic Host» بكل بياناته' : 'The server is still inside this app. Tap to move it, with all its data, to the Clinic Host app')
                : (ar ? 'السيرفر تطبيق «Clinic Host» منفصل له تحديثاته الخاصة. اضغط لفتحه' : 'The server is the separate Clinic Host app, with its own updates. Tap to open it')),
            onTap: () => Navigator.pop(ctx, 'server-app'),
          ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    if (picked == 'server-app') return _openServer(context, ar);
    await update.switchEdition(picked);
    if (!context.mounted) return;
    if (update.hasUpdate) {
      showUpdateSheet(context);
    } else if (picked != _installed) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ar ? 'تعذر الوصول لهذه النسخة الآن. حاول لاحقاً.' : "Couldn't reach that edition now. Try again later."),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    final target = context.watch<UpdateProvider>().targetEdition;
    final installed = _installed;
    final String subtitle;
    if (_bundledServer) {
      subtitle = ar ? 'السيرفر صار تطبيقاً مستقلاً: اضغط لنقله إليه' : 'The server is its own app now: tap to move it';
    } else if (target != null && installed != null && target != installed) {
      subtitle = ar ? 'التحديث القادم يحوّله إلى: ${AppEdition.label(target, ar)}' : 'Next update moves it to: ${AppEdition.label(target, ar)}';
    } else {
      subtitle = ar ? 'اضغط للتفاصيل' : 'Tap for details';
    }
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.teal.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
        child: Icon(_bundledServer ? Icons.dns : Icons.phone_android, color: _bundledServer ? Colors.orange : Colors.teal, size: 22),
      ),
      title: Text('${ar ? 'نسخة التطبيق' : 'Edition'}: ${installed == null ? '-' : AppEdition.label(installed, ar)}'),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 12, color: _bundledServer ? Colors.orange : Colors.grey)),
      trailing: const Icon(Icons.chevron_right, size: 20, color: Colors.grey),
      onTap: () => _pick(context, ar),
    );
  }
}
