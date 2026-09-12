import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/patient_provider.dart';
import '../providers/l10n_provider.dart';

class ArchivedPatientsScreen extends StatelessWidget {
  const ArchivedPatientsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final patientProvider = context.watch<PatientProvider>();
    final archivedPatients = patientProvider.archivedPatients;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Archived Patients'),
      ),
      body: archivedPatients.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.archive_outlined, size: 64, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  const Text('No archived patients', style: TextStyle(color: Colors.grey)),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: archivedPatients.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final patient = archivedPatients[index];
                return Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.orange[100],
                      child: Text(patient.name[0].toUpperCase(), 
                          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange)),
                    ),
                    title: Text(patient.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${patient.age} • ${l10n.translate(patient.sex.toLowerCase())}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.unarchive, color: Colors.teal),
                          onPressed: () => _confirmRestore(context, patientProvider, patient.id, patient.name),
                          tooltip: 'Restore Patient',
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_forever, color: Colors.red),
                          onPressed: () => _confirmPermanentDelete(context, patientProvider, patient.id, patient.name),
                          tooltip: 'Delete Permanently',
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  void _confirmRestore(BuildContext context, PatientProvider provider, String id, String name) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore Patient'),
        content: Text('Do you want to restore $name to the main list?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              provider.restorePatient(id);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name restored')));
            },
            child: const Text('Restore'),
          ),
        ],
      ),
    );
  }

  void _confirmPermanentDelete(BuildContext context, PatientProvider provider, String id, String name) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Permanently'),
        content: Text('Are you sure you want to permanently delete $name? This action cannot be undone and all data will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              provider.hardDeletePatient(id);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name deleted permanently')));
            },
            child: const Text('Delete Permanently', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}
