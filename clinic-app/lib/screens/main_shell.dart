import 'package:flutter/material.dart';
import 'dashboard_screen.dart';
import 'settings_screen.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../widgets/clinic_archive_banner.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    debugPrint('AZO: MainShell initState');
  }

  // X-Ray, Pharmacy, Laboratory, Cosmetic and Accountant used to each claim a permanent bottom
  // nav slot, which crowded the bar (5+ tabs, truncated labels) for any role holding several of
  // those permissions. They're reached from the Dashboard's "Clinical Services"/"Financial
  // Management" grids instead now — this bar stays fixed at Dashboard + Settings.
  List<Map<String, dynamic>> _getAvailableScreens(PermissionProvider permissions, L10nProvider l10n) {
    return [
      {
        'screen': const DashboardScreen(),
        'icon': Icons.home_outlined,
        'activeIcon': Icons.home,
        'label': l10n.translate('dashboard'),
      },
      {
        'screen': const SettingsScreen(),
        'icon': Icons.settings_outlined,
        'activeIcon': Icons.settings,
        'label': l10n.translate('settings'),
      },
    ];
  }

  void _onTabTapped(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final l10n = context.watch<L10nProvider>();
    final availableScreens = _getAvailableScreens(permissions, l10n);
    
    // Safety check for index
    if (_currentIndex >= availableScreens.length) {
      _currentIndex = 0;
    }

    return Scaffold(
      body: Column(
        children: [
          const ClinicArchiveBanner(),
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: availableScreens.map<Widget>((s) => s['screen'] as Widget).toList(),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Colors.grey.shade200, width: 0.5)),
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: _onTabTapped,
          type: BottomNavigationBarType.fixed,
          showSelectedLabels: true,
          showUnselectedLabels: true,
          selectedItemColor: Theme.of(context).primaryColor,
          unselectedItemColor: Colors.grey,
          iconSize: 26,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
          unselectedLabelStyle: const TextStyle(fontSize: 11),
          items: availableScreens.map<BottomNavigationBarItem>((s) {
            return BottomNavigationBarItem(
              icon: Icon(s['icon'] as IconData),
              activeIcon: Icon(s['activeIcon'] as IconData),
              label: s['label'] as String,
            );
          }).toList(),
        ),
      ),
    );
  }
}
