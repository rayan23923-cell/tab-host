import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/l10n_provider.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../printer_screen.dart';
import 'customers_screen.dart';
import 'label_studio_screen.dart';
import 'import_drugs_screen.dart';
import 'invoice_paste_screen.dart';
import 'pharmacy_lists_screen.dart';
import 'ph_strings.dart';
import 'price_tools_screen.dart';
import 'stock_count_screen.dart';
import 'suppliers_screen.dart';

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
      ('pharmacy_tabs_inventory', Icons.fact_check, 'stock_count', (_) => const StockCountScreen()),
      ('pharmacy_tabs_inventory', Icons.price_change, 'price_tools', (_) => const PriceToolsScreen()),
      ('pharmacy_tabs_inventory', Icons.upload_file, 'import_drugs', (_) => const ImportDrugsScreen()),
      ('pharmacy_tabs_inventory', Icons.data_object, 'inv_title', (_) => const InvoicePasteScreen()),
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
          if (permissions.canModifyData) const _SharedSettingsTiles(),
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

/// The dollar rate and loyalty rules: kept on the server so every device uses the same ones.
class _SharedSettingsTiles extends StatefulWidget {
  const _SharedSettingsTiles();

  @override
  State<_SharedSettingsTiles> createState() => _SharedSettingsTilesState();
}

class _SharedSettingsTilesState extends State<_SharedSettingsTiles> {
  @override
  void initState() {
    super.initState();
    context.read<PharmacyProvider>().fetchSettings().catchError((_) => <String, String>{});
  }

  Future<void> _edit(String key, String title, String? hint) async {
    final pharmacy = context.read<PharmacyProvider>();
    final current = switch (key) {
      'usd_rate' => pharmacy.usdRate,
      'loyalty_per_amount' => pharmacy.loyaltyPerAmount,
      _ => pharmacy.loyaltyPointValue == 0 ? null : pharmacy.loyaltyPointValue,
    };
    final ctrl = TextEditingController(text: current == null ? '' : current.toStringAsFixed(current % 1 == 0 ? 0 : 2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [PhNumberFormatter()],
          decoration: InputDecoration(helperText: hint, helperMaxLines: 3, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await pharmacy.saveSettings({key: ctrl.text.trim()});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.red.shade700, content: Text(phError(context, e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PharmacyProvider>();
    String show(double? v) => v == null || v == 0 ? ph(context, 'not_set') : phMoney(context, v);
    return Column(children: [
      ListTile(
        leading: const Icon(Icons.currency_exchange, color: Colors.teal),
        title: Text(ph(context, 'usd_rate')),
        subtitle: Text(ph(context, 'usd_rate_hint')),
        trailing: Text(show(p.usdRate)),
        onTap: () => _edit('usd_rate', ph(context, 'usd_rate'), ph(context, 'usd_rate_hint')),
      ),
      ListTile(
        leading: const Icon(Icons.stars, color: Colors.teal),
        title: Text(ph(context, 'loyalty_per_amount')),
        subtitle: Text(ph(context, 'loyalty_per_amount_hint')),
        trailing: Text(show(p.loyaltyPerAmount)),
        onTap: () => _edit('loyalty_per_amount', ph(context, 'loyalty_per_amount'), ph(context, 'loyalty_per_amount_hint')),
      ),
      ListTile(
        leading: const Icon(Icons.redeem, color: Colors.teal),
        title: Text(ph(context, 'loyalty_point_value')),
        subtitle: Text(ph(context, 'loyalty_point_value_hint')),
        trailing: Text(show(p.loyaltyPointValue)),
        onTap: () => _edit('loyalty_point_value', ph(context, 'loyalty_point_value'), ph(context, 'loyalty_point_value_hint')),
      ),
    ]);
  }
}
