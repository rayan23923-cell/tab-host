import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';

import 'laboratory/lab_requests_tab.dart';
import 'laboratory/lab_tests_management_tab.dart';
import 'laboratory/lab_groups_tab.dart';
import 'laboratory/lab_calculators_tab.dart';
import '../providers/l10n_provider.dart';
import 'package:intl/intl.dart';
import '../providers/laboratory_provider.dart';
import '../widgets/health_beauty_loading.dart';

class LaboratoryScreen extends StatefulWidget {
  const LaboratoryScreen({super.key});

  @override
  State<LaboratoryScreen> createState() => _LaboratoryScreenState();
}

class _LaboratoryScreenState extends State<LaboratoryScreen> {

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context);
    final permissions = Provider.of<PermissionProvider>(context);
    final labProvider = Provider.of<LaboratoryProvider>(context);

    if (labProvider.isLoading) {
      return const HealthBeautyLoading();
    }

    final allTabs = [
      {'title': l10n.translate('lab_requests'), 'icon': Icons.playlist_add_check, 'perm': 'lab_tabs_requests', 'widget': const LabRequestsTab()},
      {'title': l10n.translate('lab_catalog'), 'icon': Icons.science, 'perm': 'lab_tabs_catalog', 'widget': const LabTestsManagementTab()},
      {'title': l10n.translate('lab_groups'), 'icon': Icons.folder_shared, 'perm': 'lab_tabs_groups', 'widget': const LabGroupsTab(isOffer: false)},
      {'title': l10n.translate('lab_offers'), 'icon': Icons.discount, 'perm': 'lab_tabs_offers', 'widget': const LabGroupsTab(isOffer: true)},
      {'title': l10n.translate('lab_calculators'), 'icon': Icons.calculate_outlined, 'perm': 'lab_tabs_calculators', 'widget': const LabCalculatorsTab()},
    ];

    final availableTabs = allTabs.where((tab) {
      if (!permissions.canAccess('laboratory')) return false;
      return permissions.canAccess(tab['perm'] as String);
    }).toList();

    if (availableTabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.translate('laboratory'))),
        body: Center(child: Text(l10n.translate('access_denied'))),
      );
    }

    return DefaultTabController(
      key: ValueKey(availableTabs.length),
      length: availableTabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            labProvider.filterDate != null 
              ? DateFormat('yyyy-MM-dd').format(labProvider.filterDate!)
              : l10n.translate('laboratory'), 
            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)
          ),
          backgroundColor: Colors.teal.shade700,
          iconTheme: const IconThemeData(color: Colors.white),
          bottom: TabBar(
            isScrollable: true,
            indicatorColor: Colors.tealAccent,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.teal.shade100,
            tabs: availableTabs.map((t) => Tab(
              text: t['title'] as String,
              icon: Icon(t['icon'] as IconData),
            )).toList(),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.calendar_month),
              onPressed: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: labProvider.filterDate ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (date != null) labProvider.setFilterDate(date);
              },
            ),
            IconButton(
              icon: const Icon(Icons.today),
              onPressed: () => labProvider.setFilterDate(DateTime.now()),
            ),
            if (labProvider.filterDate != null)
              IconButton(
                icon: const Icon(Icons.filter_list_off),
                onPressed: () => labProvider.setFilterDate(null),
              ),
            IconButton(
              icon: const Icon(Icons.info_outline),
              onPressed: () => _showLegend(context),
            ),
          ],
        ),
        body: TabBarView(
          children: availableTabs.map((t) => t['widget'] as Widget).toList(),
        ),
      ),
    );
  }

  void _showLegend(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('department_legend')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildLegendItem(l10n.translate('hematology'), Colors.red.shade700),
            _buildLegendItem(l10n.translate('chemistry'), Colors.blue.shade700),
            _buildLegendItem(l10n.translate('hormones'), Colors.purple.shade700),
            _buildLegendItem(l10n.translate('others'), Colors.teal.shade700),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('close'))),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(width: 16, height: 16, color: color),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }
}

