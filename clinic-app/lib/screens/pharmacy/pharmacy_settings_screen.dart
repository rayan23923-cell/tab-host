import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../pharmacy_screen.dart';
import '../printer_screen.dart';
import 'ph_strings.dart';

/// Reference lists and tools that used to be separate tabs: categories, dosage forms, boxes,
/// suppliers, label designer and printer.
class PharmacySettingsScreen extends StatelessWidget {
  const PharmacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final pharmacy = context.read<PharmacyProvider>();

    Widget wrap(String title, Widget body) => Scaffold(appBar: AppBar(title: Text(title)), body: body);

    final items = <(String, IconData, String, WidgetBuilder)>[
      ('pharmacy_tabs_drug_cats', Icons.category, 'set_drug_cats',
          (_) => DrugCategoryManagementTab(isStandalone: true, pharmacy: pharmacy)),
      ('pharmacy_tabs_form_cats', Icons.medication, 'set_form_cats',
          (_) => FormCategoryManagementTab(isStandalone: true, pharmacy: pharmacy)),
      ('pharmacy_tabs_boxes', Icons.inbox, 'set_boxes', (ctx) => wrap(ph(ctx, 'set_boxes'), const BoxManagementTab())),
      ('pharmacy_tabs_suppliers', Icons.business, 'set_suppliers',
          (_) => SupplierManagementTab(isStandalone: true, pharmacy: pharmacy)),
      ('pharmacy_tabs_label', Icons.label, 'set_labels', (ctx) => wrap(ph(ctx, 'set_labels'), const LabelStudioTab())),
      ('pharmacy', Icons.print, 'set_printer', (_) => const PrinterScreen()),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'settings'))),
      body: ListView(
        children: [
          for (final (perm, icon, label, builder) in items)
            if (permissions.canAccess(perm))
              ListTile(
                leading: Icon(icon, color: Colors.teal),
                title: Text(ph(context, label)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: builder)),
              ),
        ],
      ),
    );
  }
}
