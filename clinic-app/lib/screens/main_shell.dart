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
