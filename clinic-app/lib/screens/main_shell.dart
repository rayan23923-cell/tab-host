import 'package:flutter/material.dart';
import 'dashboard_screen.dart';
import 'appointments_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'pharmacy_screen.dart';
import 'laboratory_screen.dart';
import 'xray_screen.dart';
import 'cosmetic_screen.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../widgets/clinic_archive_banner.dart';
import 'accountant_screen.dart';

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

  List<Map<String, dynamic>> _getAvailableScreens(PermissionProvider permissions, L10nProvider l10n) {
    return [
      {
        'screen': const DashboardScreen(),
        'icon': Icons.home_outlined,
        'activeIcon': Icons.home,
        'label': l10n.translate('dashboard'),
      },
      if (permissions.canAccess('x_ray'))
        {
          'screen': const XRayScreen(),
          'icon': Icons.document_scanner_outlined,
          'activeIcon': Icons.document_scanner,
          'label': l10n.translate('x_ray'),
        },
      if (permissions.canAccess('pharmacy'))
        {
          'screen': const PharmacyScreen(),
          'icon': Icons.local_pharmacy_outlined,
          'activeIcon': Icons.local_pharmacy,
          'label': l10n.translate('pharmacy'),
        },
      if (permissions.canAccess('laboratory'))
        {
          'screen': const LaboratoryScreen(),
          'icon': Icons.biotech_outlined,
          'activeIcon': Icons.biotech,
          'label': l10n.translate('laboratory'),
        },
      if (permissions.canAccess('cosmetic'))
      {
        'screen': const CosmeticScreen(),
        'icon': Icons.spa_outlined,
        'activeIcon': Icons.spa,
        'label': l10n.translate('cosmetic'),
      },
      if (permissions.canAccess('expenses'))
        {
          'screen': const AccountantScreen(),
          'icon': Icons.account_balance_wallet_outlined,
          'activeIcon': Icons.account_balance_wallet,
          'label': l10n.translate('accountant') ?? 'Accountant',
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
