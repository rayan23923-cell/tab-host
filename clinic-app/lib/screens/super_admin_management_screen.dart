import 'package:flutter/material.dart';
import '../models/clinic_user.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../providers/permission_provider.dart';
import '../widgets/health_beauty_loading.dart';
import 'package:provider/provider.dart';

class SuperAdminManagementScreen extends StatefulWidget {
  const SuperAdminManagementScreen({super.key});

  @override
  State<SuperAdminManagementScreen> createState() => _SuperAdminManagementScreenState();
}

class _SuperAdminManagementScreenState extends State<SuperAdminManagementScreen> {
  final FirestoreService _firestore = FirestoreService();
  final AuthService _auth = AuthService();
  List<ClinicUser> _superAdmins = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSuperAdmins();
  }

  Future<void> _loadSuperAdmins() async {
    setState(() => _isLoading = true);
    final admins = await _firestore.getSuperAdmins();
    setState(() {
      _superAdmins = admins;
      _isLoading = false;
    });
  }

  void _showAddAdminDialog() {
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    final nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: const Text('Add Platform Admin'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Username (Display Name)'),
            ),
            TextField(
              controller: emailController,
              decoration: const InputDecoration(labelText: 'Email (Firebase Auth)'),
              keyboardType: TextInputType.emailAddress,
            ),
            TextField(
              controller: passwordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (emailController.text.isEmpty || passwordController.text.isEmpty) return;
              
              Navigator.pop(context);
              setState(() => _isLoading = true);
              
              try {
                // 1. Create Firebase User
                final cred = await _auth.signUp(emailController.text, passwordController.text);
                if (cred != null && cred.user != null) {
                  // 2. Create Firestore Profile
                  final newUser = ClinicUser(
                    id: cred.user!.uid,
                    username: nameController.text.isNotEmpty ? nameController.text : 'superadmin',
                    email: emailController.text,
                    password: passwordController.text,
                    defaultRole: UserRole.admin,
                    isSuperAdmin: true,
                    permissions: PermissionProvider.allFeatures,
                  );
                  await _firestore.saveUserProfile(newUser);
                  await _loadSuperAdmins();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Superadmin created successfully!')),
                    );
                  }
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
                  );
                }
              } finally {
                if (mounted) setState(() => _isLoading = false);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showEditAdminDialog(ClinicUser admin) {
    final nameController = TextEditingController(text: admin.username);
    final passwordController = TextEditingController(text: admin.password);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text('Edit ${admin.username}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            TextField(
              controller: passwordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
            const SizedBox(height: 8),
            const Text(
              'Note: Email cannot be changed here as it is tied to Firebase Auth.',
              style: TextStyle(fontSize: 10, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final updatedUser = admin.copyWith(
                username: nameController.text,
                password: passwordController.text,
              );
              
              Navigator.pop(context);
              setState(() => _isLoading = true);
              
              try {
                await _firestore.saveUserProfile(updatedUser);
                await _loadSuperAdmins();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Profile updated successfully!')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
                  );
                }
              } finally {
                if (mounted) setState(() => _isLoading = false);
              }
            },
            child: const Text('Save Changes'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteAdmin(ClinicUser admin) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Deletion'),
        content: Text('Are you sure you want to delete the platform administrator "${admin.username}"? This action will remove their access profile but will NOT delete their Firebase Auth account.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                await _firestore.deleteUserProfile(admin.id);
                await _loadSuperAdmins();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Administrator profile deleted.')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
                  );
                }
              } finally {
                if (mounted) setState(() => _isLoading = false);
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Platform Administrators'),
        actions: [
           IconButton(
             icon: const Icon(Icons.refresh),
             onPressed: _loadSuperAdmins,
           ),
        ],
      ),
      body: _isLoading
          ? const HealthBeautyLoading(message: 'Loading administrators...')
          : _superAdmins.isEmpty
              ? const Center(child: Text('No other superadmins found.'))
              : ListView.builder(
                  itemCount: _superAdmins.length,
                  itemBuilder: (context, index) {
                    final admin = _superAdmins[index];
                    final isMaster = admin.username == 'superadmin';
                    
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: isMaster ? Colors.orange : Colors.deepPurple,
                        child: Icon(isMaster ? Icons.star : Icons.person, color: Colors.white),
                      ),
                      title: Text(admin.username),
                      subtitle: Text(admin.email),
                      trailing: isMaster 
                        ? const Icon(Icons.lock, size: 20, color: Colors.grey)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit, color: Colors.blue),
                                onPressed: () => _showEditAdminDialog(admin),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete, color: Colors.red),
                                onPressed: () => _confirmDeleteAdmin(admin),
                              ),
                            ],
                          ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddAdminDialog,
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      ),
    );
  }
}
