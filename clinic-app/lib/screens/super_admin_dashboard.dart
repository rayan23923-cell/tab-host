import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/clinic_management_provider.dart';
import '../providers/permission_provider.dart';
import '../models/clinic.dart';
import 'clinic_creation_screen.dart';
import 'package:intl/intl.dart';

class SuperAdminDashboard extends StatefulWidget {
  const SuperAdminDashboard({super.key});

  @override
  State<SuperAdminDashboard> createState() => _SuperAdminDashboardState();
}

class _SuperAdminDashboardState extends State<SuperAdminDashboard> {
  @override
  void initState() {
    super.initState();
    // Auto-sync on load to ensure we see all clinics
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClinicManagementProvider>().syncWithCloud();
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<PermissionProvider>().currentUser;
    
    return Scaffold(
      appBar: AppBar(
        title: const Text('Super Admin - Clinic Management'),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync with Cloud',
            onPressed: () async {
              final provider = context.read<ClinicManagementProvider>();
              final result = await provider.syncWithCloud();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(result)),
                );
              }
            },
          ),
          PopupMenuButton<String>(
            icon: CircleAvatar(
              backgroundColor: Colors.white,
              child: Text(
                currentUser?.username.substring(0, 1).toUpperCase() ?? 'S',
                style: const TextStyle(color: Colors.deepPurple, fontWeight: FontWeight.bold),
              ),
            ),
            onSelected: (value) {
              if (value == 'admins') {
                Navigator.pushNamed(context, '/super_admin_management');
              } else if (value == 'updates') {
                Navigator.pushNamed(context, '/update_upload');
              } else if (value == 'logout') {
                _logout(context);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      currentUser?.username ?? 'Super Admin',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    Text(
                      currentUser?.email ?? '',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                    const Divider(),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'admins',
                child: Row(
                  children: [
                    Icon(Icons.admin_panel_settings, color: Colors.deepPurple),
                    SizedBox(width: 8),
                    Text('Manage Admins'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'updates',
                child: Row(
                  children: [
                    Icon(Icons.system_update, color: Colors.deepPurple),
                    SizedBox(width: 8),
                    Text('Publish Update'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, color: Colors.red),
                    SizedBox(width: 8),
                    Text('Logout'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Consumer<ClinicManagementProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final clinics = provider.clinics;

          if (clinics.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.business, size: 80, color: Colors.grey.shade400),
                  const SizedBox(height: 16),
                  Text(
                    'No clinics yet',
                    style: TextStyle(fontSize: 18, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () => _navigateToCreateClinic(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Create First Clinic'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.deepPurple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: clinics.length,
            itemBuilder: (context, index) {
              final clinic = clinics[index];
              return _buildClinicCard(context, clinic, provider);
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _navigateToCreateClinic(context),
        icon: const Icon(Icons.add),
        label: const Text('New Clinic'),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
      ),
    );
  }

  Widget _buildClinicCard(BuildContext context, Clinic clinic, ClinicManagementProvider provider) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: clinic.isActive ? Colors.green.shade50 : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.business,
                    color: clinic.isActive ? Colors.green : Colors.red,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        clinic.name,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        clinic.adminEmail,
                        style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: clinic.isActive ? Colors.green : Colors.red,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    clinic.isActive ? 'ACTIVE' : 'INACTIVE',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            if (clinic.address.isNotEmpty || clinic.phone.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              if (clinic.address.isNotEmpty)
                Row(
                  children: [
                    Icon(Icons.location_on, size: 16, color: Colors.grey.shade600),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(clinic.address, style: TextStyle(color: Colors.grey.shade700)),
                    ),
                  ],
                ),
              if (clinic.phone.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.phone, size: 16, color: Colors.grey.shade600),
                    const SizedBox(width: 8),
                    Text(clinic.phone, style: TextStyle(color: Colors.grey.shade700)),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 12),
            // Timestamps
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(Icons.calendar_today, size: 14, color: Colors.grey.shade600),
                      const SizedBox(width: 8),
                      Text(
                        'Created: ${DateFormat('MMM dd, yyyy HH:mm').format(clinic.createdAt)}',
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: clinic.isActive ? () {
                      context.read<PermissionProvider>().enterClinic(clinic);
                    } : null,
                    icon: const Icon(Icons.settings_remote, size: 18),
                    label: const Text('Control'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.deepPurple,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _navigateToEditClinic(context, clinic),
                    icon: const Icon(Icons.edit, size: 18),
                    label: const Text('Edit'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      if (clinic.isActive) {
                        provider.deactivateClinic(clinic.id);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${clinic.name} deactivated')),
                        );
                      } else {
                        provider.activateClinic(clinic.id);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${clinic.name} activated')),
                        );
                      }
                    },
                    icon: Icon(clinic.isActive ? Icons.block : Icons.check_circle, size: 18),
                    label: Text(clinic.isActive ? 'Deactivate' : 'Activate'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: clinic.isActive ? Colors.red : Colors.green,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _navigateToCreateClinic(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ClinicCreationScreen()),
    );
  }

  void _navigateToEditClinic(BuildContext context, Clinic clinic) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => ClinicCreationScreen(clinic: clinic)),
    );
  }

  void _logout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<PermissionProvider>().logout();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
  }
}
