import 'package:flutter/material.dart';
import 'dashboard_screen.dart';
import '../widgets/dashboard_widgets.dart' show DashTheme;
import 'settings_screen.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';
import '../widgets/clinic_archive_banner.dart';
import '../widgets/update_banner.dart';
import '../providers/menu_prefs_provider.dart';
import 'menu_setup_screen.dart';
import '../widgets/side_push_menu.dart';
import '../widgets/shell_menu_scope.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final GlobalKey<SidePushMenuState> _settingsMenuKey =
      GlobalKey<SidePushMenuState>();
  bool _isSettingsOpen = false;

  // Extra bottom clearance reserved inside the dashboard's own scroll view so its last
  // content isn't hidden behind the floating footer, which is positioned on top of it
  // rather than pushing it up in normal layout flow.
  static const double _footerClearance = 104.0;

  @override
  void initState() {
    super.initState();
    debugPrint('AZO: MainShell initState');
  }

  // Stable instance-method tear-off (Dart canonicalizes it), so ShellMenuScope's
  // updateShouldNotify doesn't fire on every unrelated MainShell rebuild.
  void _openSettings() {
    _settingsMenuKey.currentState?.openMenu();
  }

  /// First login: ask which home-screen sections to show (once per user on this device). The
  /// "already shown" flag lives in the provider, so a rebuilt shell can't open it a second time.
  void _maybeShowMenuWizard(MenuPrefsProvider menu) {
    if (!menu.claimWizard()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MenuSetupScreen(firstRun: true)));
    });
  }

  @override
  Widget build(BuildContext context) {
    _maybeShowMenuWizard(context.watch<MenuPrefsProvider>());
    final l10n = context.watch<L10nProvider>();

    return PopScope(
      // With the Settings panel open, the system back gesture/button otherwise has nothing in
      // this screen's own Navigator to pop, so it falls through to closing the whole app —
      // exactly like tapping the pushed-aside dashboard does, back should just close the panel.
      canPop: !_isSettingsOpen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSettingsOpen) {
          _settingsMenuKey.currentState?.closeMenu();
        }
      },
      child: Scaffold(
        // The dashboard's own (inner) Scaffold owns the search field and already resizes itself
        // for the keyboard. Leaving this outer Scaffold's default `true` here double-resizes the
        // same keyboard inset: this Stack's height shrinks too, so the floating footer (pinned to
        // its bottom via Positioned) jumps up into the middle of the screen and can end up
        // overlapping the search box that's still up near the top.
        resizeToAvoidBottomInset: false,
        body: SidePushMenu(
          key: _settingsMenuKey,
          menu: const SettingsScreen(),
          onOpenChanged: (open) => setState(() => _isSettingsOpen = open),
          footer: _buildFooter(context, l10n),
          body: ShellMenuScope(
            openSettings: _openSettings,
            child: Container(
              color: DashTheme.background,
              child: Column(
                children: [
                  const ClinicArchiveBanner(),
                  const UpdateBanner(),
                  Expanded(
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        padding: MediaQuery.of(context).padding.copyWith(
                          bottom:
                              MediaQuery.of(context).padding.bottom +
                              _footerClearance,
                        ),
                      ),
                      child: const DashboardScreen(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Floats above the content — margin and full rounding on every side, like
  /// Instagram's bottom bar — instead of sitting flush against the screen edge.
  /// Settings lives only behind the hamburger button and the panel's own edge
  /// swipe now (see [ShellMenuScope]), not as a footer tab.
  Widget _buildFooter(BuildContext context, L10nProvider l10n) {
    final items = [
      (
        icon: Icons.home_outlined,
        activeIcon: Icons.home,
        label: l10n.translate('dashboard'),
        isActive: !_isSettingsOpen,
        onTap: () {
          if (_isSettingsOpen) _settingsMenuKey.currentState?.closeMenu();
        },
      ),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Container(
          decoration: BoxDecoration(
            color: DashTheme.card,
            borderRadius: BorderRadius.circular(28),
            border: DashTheme.cardBorder,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: items.map((item) {
                return GestureDetector(
                  onTap: item.onTap,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: EdgeInsets.symmetric(
                      horizontal: item.isActive ? 16 : 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: item.isActive
                          ? Theme.of(context).primaryColor
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.isActive ? item.activeIcon : item.icon,
                          color: item.isActive ? Theme.of(context).colorScheme.onPrimary : DashTheme.textMuted,
                          size: 24,
                        ),
                        if (item.isActive) ...[
                          const SizedBox(width: 8),
                          Text(
                            item.label,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}
