import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/notification_control_provider.dart';
import '../providers/l10n_provider.dart';

class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final notificationProvider = context.watch<NotificationControlProvider>();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('notification_settings')),
        elevation: 0,
      ),
      body: ListView(
        children: [
          _buildSectionHeader(l10n.translate('request_notifications')),
          _buildToggle(
            context,
            l10n.translate('lab_requests'),
            notificationProvider.labRequests,
            NotificationControlProvider.keyLabRequests,
          ),
          _buildToggle(
            context,
            l10n.translate('pharmacy_requests'),
            notificationProvider.pharmacyRequests,
            NotificationControlProvider.keyPharmacyRequests,
          ),
          _buildToggle(
            context,
            l10n.translate('xray_requests'),
            notificationProvider.xrayRequests,
            NotificationControlProvider.keyXRayRequests,
          ),
          _buildToggle(
            context,
            l10n.translate('cosmetic_requests'),
            notificationProvider.cosmeticRequests,
            NotificationControlProvider.keyCosmeticRequests,
          ),
          const Divider(),
          _buildSectionHeader(l10n.translate('result_notifications')),
          _buildToggle(
            context,
            l10n.translate('results_ready'),
            notificationProvider.resultsReady,
            NotificationControlProvider.keyResultsReady,
          ),
          const Divider(),
          _buildSectionHeader(l10n.translate('assignment_notifications')),
          _buildToggle(
            context,
            l10n.translate('patient_assigned'),
            notificationProvider.patientAssigned,
            NotificationControlProvider.keyPatientAssigned,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.grey[600],
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildToggle(BuildContext context, String title, bool value, String key) {
    return SwitchListTile(
      title: Text(title),
      value: value,
      onChanged: (bool newValue) {
        context.read<NotificationControlProvider>().updateSetting(key, newValue);
      },
      secondary: _getIconForKey(key),
    );
  }

  Widget _getIconForKey(String key) {
    IconData icon;
    switch (key) {
      case NotificationControlProvider.keyLabRequests:
        icon = Icons.biotech_outlined;
        break;
      case NotificationControlProvider.keyPharmacyRequests:
        icon = Icons.local_pharmacy_outlined;
        break;
      case NotificationControlProvider.keyXRayRequests:
        icon = Icons.visibility_outlined;
        break;
      case NotificationControlProvider.keyCosmeticRequests:
        icon = Icons.face_retouching_natural_outlined;
        break;
      case NotificationControlProvider.keyResultsReady:
        icon = Icons.assignment_turned_in_outlined;
        break;
      case NotificationControlProvider.keyPatientAssigned:
        icon = Icons.person_add_alt_1_outlined;
        break;
      default:
        icon = Icons.notifications_none_outlined;
    }
    return Icon(icon);
  }
}
