import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../screens/profile_screen.dart';
import '../screens/settings_dialog.dart';
import 'dashboard_widgets.dart';

/// App-wide side navigation — replaces the old per-screen `endDrawer` (clinic info only, opened
/// from a single briefcase icon) with one persistent drawer covering everything a user needs to
/// jump to regardless of which screen they're on: their own profile/photo, language, and clinic
/// branding info (the merged-in old sidebar), plus logout. Deliberately short: anything already
/// one tap away via the bottom nav (Dashboard, Settings) has no separate entry here.
class MainDrawer extends StatelessWidget {
  const MainDrawer({super.key});

  Widget _avatar(ClinicSystemApiService api, String? path) {
    if (path == null) {
      return const Icon(Icons.person, size: 32, color: Colors.white);
    }
    if (!ClinicSystemApiService.isRemoteFileRef(path)) {
      // Local-only accounts (the super-admin) store their picture on-device instead of on the
      // clinic-system server — see PermissionProvider.updateProfileImage.
      final file = File(path);
      if (!file.existsSync()) return const Icon(Icons.person, size: 32, color: Colors.white);
      return Image.file(file, width: 64, height: 64, fit: BoxFit.cover);
    }
    return Image.network(
      api.absoluteFileUrl(path),
      width: 64,
      height: 64,
      fit: BoxFit.cover,
      headers: api.fileAuthHeaders,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : const CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
      errorBuilder: (context, error, stackTrace) => const Icon(Icons.person, size: 32, color: Colors.white),
    );
  }

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final l10n = context.watch<L10nProvider>();
    final user = permissions.currentUser;
    final api = ClinicSystemApiService();

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              color: DashTheme.primary,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: InkWell(
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const ProfileScreen()));
                },
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: Colors.white24,
                      child: ClipOval(child: _avatar(api, user?.profileImage)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.username ?? 'Guest',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            permissions.getRoleName(),
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white70),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  ListTile(
                    leading: const Icon(Icons.language, color: DashTheme.textDark),
                    title: Text(l10n.translate('language')),
                    trailing: Text(
                      l10n.locale.languageCode.toUpperCase(),
                      style: const TextStyle(color: DashTheme.textMuted, fontWeight: FontWeight.bold),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      showDialog(context: context, builder: (context) => const LanguageSettingsDialog());
                    },
                  ),
                  if (permissions.canAccess('clinic_info'))
                    ListTile(
                      leading: const Icon(Icons.business_center_outlined, color: DashTheme.textDark),
                      title: Text(l10n.translate('clinic_info')),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.pushNamed(context, '/clinic_info');
                      },
                    ),
                  const Divider(height: 24),
                  ListTile(
                    leading: const Icon(Icons.logout, color: Colors.red),
                    title: Text(l10n.translate('logout'), style: const TextStyle(color: Colors.red)),
                    onTap: () {
                      Navigator.pop(context);
                      permissions.logout().then((_) => Navigator.of(context).pushReplacementNamed('/login'));
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
