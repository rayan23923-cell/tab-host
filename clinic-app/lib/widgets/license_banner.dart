import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../screens/server_license_screen.dart';
import '../services/server_license.dart';

/// Wraps every screen (from MaterialApp.builder) with a strip when the clinic server's licence needs attention:
/// the trial's last days, the trial over (read-only), or the server stopped from the licensing portal.
/// Tapping it opens the licence screen through [navigatorKey].
class LicenseBannerHost extends StatelessWidget {
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  const LicenseBannerHost({super.key, required this.child, required this.navigatorKey});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: ServerLicense.instance,
      child: Consumer<ServerLicense>(builder: (context, license, _) {
        final show = license.known && license.needsAttention;
        return Column(children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: show ? _Strip(license: license, navigatorKey: navigatorKey) : const SizedBox(width: double.infinity),
          ),
          Expanded(
            child: show ? MediaQuery.removePadding(context: context, removeTop: true, child: child) : child,
          ),
        ]);
      }),
    );
  }
}

class _Strip extends StatelessWidget {
  final ServerLicense license;
  final GlobalKey<NavigatorState> navigatorKey;
  const _Strip({required this.license, required this.navigatorKey});

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    final (Color color, IconData icon, String line) = license.isStopped
        ? (Colors.red.shade800, Icons.block, ar ? 'السيرفر موقوف من إدارة التراخيص' : 'The server was stopped by the licensing administration')
        : license.isExpired
            ? (Colors.orange.shade900, Icons.lock_clock, ar ? 'انتهت الفترة التجريبية: عرض فقط حتى التفعيل' : 'Trial ended: view only until activated')
            : (
                Colors.blue.shade800,
                Icons.hourglass_bottom,
                ar ? 'النسخة التجريبية تنتهي بعد ${license.trialDaysLeft} يوم' : 'The trial ends in ${license.trialDaysLeft} days'
              );
    return Material(
      color: color,
      child: SafeArea(
        bottom: false,
        child: InkWell(
          onTap: () => navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const ServerLicenseScreen())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Row(children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(line, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
              ),
              Text(ar ? 'التفاصيل' : 'Details', style: const TextStyle(color: Colors.white, decoration: TextDecoration.underline)),
            ]),
          ),
        ),
      ),
    );
  }
}
