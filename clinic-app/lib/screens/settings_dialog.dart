import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/cost_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/permission_provider.dart';

class LanguageSettingsDialog extends StatefulWidget {
  const LanguageSettingsDialog({super.key});

  @override
  State<LanguageSettingsDialog> createState() => _LanguageSettingsDialogState();
}

class _LanguageSettingsDialogState extends State<LanguageSettingsDialog> {
  late TextEditingController _currencyController;
  late TextEditingController _nameController;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    final costProvider = Provider.of<CostProvider>(context, listen: false);
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    
    _currencyController = TextEditingController();
    _nameController = TextEditingController(text: l10n.clinicName);
    
    if (costProvider.settingsLoaded) {
      _currencyController.text = costProvider.currency;
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _currencyController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final costProvider = Provider.of<CostProvider>(context);
    final l10n = Provider.of<L10nProvider>(context);

    final permissionProvider = Provider.of<PermissionProvider>(context);

    // Sync if loaded later
    if (costProvider.settingsLoaded && !_initialized) {
      _currencyController.text = costProvider.currency;
      _initialized = true;
    }
    
    // Helper to valid dropdown value
    String validateDropdown(String value, List<String> items) {
      return items.contains(value) ? value : items.first;
    }

    if (!costProvider.settingsLoaded) {
      return const AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Loading settings...'),
          ],
        ),
      );
    }

    return AlertDialog(
      title: Text(l10n.translate('settings')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(l10n.translate('language'), style: const TextStyle(fontWeight: FontWeight.bold)),
              dense: true,
            ),
            ListTile(
              title: const Text('English'),
              leading: Radio<String>(
                value: 'en',
                groupValue: l10n.locale.languageCode,
                onChanged: (val) {
                  if (val != null) {
                    l10n.setLocale(Locale(val));
                    // Update user preference
                    if (permissionProvider.currentUser != null) {
                      permissionProvider.updateUser(
                        permissionProvider.currentUser!.copyWith(language: val)
                      );
                    }
                  }
                },
              ),
            ),
            ListTile(
              title: const Text('العربية (Arabic)'),
              leading: Radio<String>(
                value: 'ar',
                groupValue: l10n.locale.languageCode,
                onChanged: (val) {
                  if (val != null) {
                    l10n.setLocale(Locale(val));
                    // Update user preference
                    if (permissionProvider.currentUser != null) {
                      permissionProvider.updateUser(
                        permissionProvider.currentUser!.copyWith(language: val)
                      );
                    }
                  }
                },
              ),
            ),
            const Divider(),
            ListTile(
              title: Text(l10n.translate('currency'), style: const TextStyle(fontWeight: FontWeight.bold)),
              dense: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'e.g. USD, IQD, €',
                  border: OutlineInputBorder(),
                ),
                controller: _currencyController,
                onChanged: (val) {
                  if (val.isNotEmpty) {
                    costProvider.setCurrency(val);
                  }
                },
              ),
            ),
            const Divider(),
            ListTile(
              title: Text(l10n.translate('clinic_name'), style: const TextStyle(fontWeight: FontWeight.bold)),
              dense: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: InputDecoration(
                  hintText: l10n.translate('clinic_name'),
                  border: const OutlineInputBorder(),
                ),
                controller: _nameController,
                onChanged: (val) {
                  if (val.isNotEmpty) {
                    l10n.setClinicName(val);
                    // Ensure ClinicProvider is also updated to handle cloud sync
                    context.read<ClinicProvider>().updateInfo(name: val);
                  }
                },
              ),
            ),
            const Divider(),
            Consumer<ClinicProvider>(
              builder: (context, clinic, child) => Column(
                children: [
                  SwitchListTile(
                    title: const Text('Show Referral Field', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('Toggle referral doctor in patient records'),
                    value: clinic.showReferralField,
                    onChanged: (val) => clinic.setShowReferralField(val),
                  ),
                  const Divider(),
                  ListTile(
                    title: const Text('Prescription Paper Type', style: TextStyle(fontWeight: FontWeight.bold)),
                    trailing: DropdownButton<String>(
                      value: validateDropdown(clinic.prescriptionPaperType, ['Thermal', 'A4', 'A5']),
                      items: ['Thermal', 'A4', 'A5']
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) clinic.setPrescriptionPaperType(val);
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('Prescription Template', style: TextStyle(fontWeight: FontWeight.bold)),
                    trailing: DropdownButton<String>(
                      value: validateDropdown(clinic.prescriptionTemplate, ['Standard', 'Modern', 'Minimal']),
                      items: ['Standard', 'Modern', 'Minimal']
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) clinic.setPrescriptionTemplate(val);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.translate('save')),
        ),
      ],
    );
  }
}
