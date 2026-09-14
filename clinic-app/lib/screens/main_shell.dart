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
      bottomNavigationBar: _buildFooter(context, availableScreens),
    );
  }

  /// Same permission-driven item list as before (still 2-7 items depending on
  /// role) — only the visuals changed: the active tab gets a rounded pill
  /// (icon + label) instead of the stock `BottomNavigationBar`'s
  /// label-under-icon look for every item.
  Widget _buildFooter(BuildContext context, List<Map<String, dynamic>> availableScreens) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 16, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(availableScreens.length, (index) {
              final item = availableScreens[index];
              final isSelected = index == _currentIndex;
              return GestureDetector(
                onTap: () => _onTabTapped(index),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: EdgeInsets.symmetric(horizontal: isSelected ? 16 : 10, vertical: 10),
                  decoration: BoxDecoration(
                    color: isSelected ? Theme.of(context).primaryColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isSelected ? item['activeIcon'] as IconData : item['icon'] as IconData,
                        color: isSelected ? Colors.white : Colors.grey,
                        size: 24,
                      ),
                      if (isSelected) ...[
                        const SizedBox(width: 8),
                        Text(
                          item['label'] as String,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
