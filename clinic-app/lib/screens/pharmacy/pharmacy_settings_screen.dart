import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/l10n_provider.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../printer_screen.dart';
import 'customers_screen.dart';
import 'label_studio_screen.dart';
import 'pharmacy_lists_screen.dart';
import 'ph_strings.dart';

/// Pharmacy settings: reference lists, suppliers, customers, labels, printer, rounding and
/// language.
class PharmacySettingsScreen extends StatelessWidget {
  const PharmacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final pharmacy = context.watch<PharmacyProvider>();
    final l10n = context.watch<L10nProvider>();

    final items = <(String, IconData, String, WidgetBuilder)>[
      ('pharmacy_tabs_drug_cats', Icons.category, 'set_drug_cats', (_) => const PharmacyNameListScreen(kind: PharmacyListKind.drugCategories)),
      ('pharmacy_tabs_form_cats', Icons.medication, 'set_form_cats', (_) => const PharmacyNameListScreen(kind: PharmacyListKind.forms)),
      ('pharmacy_tabs_boxes', Icons.inbox, 'set_boxes', (_) => const PharmacyNameListScreen(kind: PharmacyListKind.boxes)),
      ('pharmacy_tabs_suppliers', Icons.local_shipping, 'set_suppliers', (_) => const PharmacySuppliersScreen()),
      ('pharmacy', Icons.account_balance_wallet, 'customers', (_) => const CustomersScreen()),
      ('pharmacy_tabs_label', Icons.qr_code_2, 'set_labels', (_) => const LabelStudioScreen()),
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
          const Divider(),
          ListTile(
            leading: const Icon(Icons.price_change, color: Colors.teal),
            title: Text(ph(context, 'set_rounding')),
            subtitle: Text(ph(context, 'set_rounding_hint')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 6, children: [
              for (final v in [0, 50, 100, 250, 500, 1000])
                ChoiceChip(
                  label: Text(v == 0 ? ph(context, 'no_rounding') : phMoney(context, v)),
                  selected: pharmacy.roundTo == v,
                  onSelected: permissions.canModifyData ? (_) => pharmacy.setRoundTo(v) : null,
                ),
            ]),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.translate, color: Colors.teal),
            title: Text(ph(context, 'language')),
            trailing: SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'ar', label: Text('العربية')), ButtonSegment(value: 'en', label: Text('English'))],
              selected: {l10n.locale.languageCode},
              onSelectionChanged: (v) => l10n.setLocale(Locale(v.first)),
            ),
          ),
        ],
      ),
    );
  }
}
