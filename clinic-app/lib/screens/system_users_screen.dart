import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/clinic_user.dart';
import 'role_templates_screen.dart';

class SystemUsersScreen extends StatefulWidget {
  const SystemUsersScreen({super.key});

  @override
  State<SystemUsersScreen> createState() => _SystemUsersScreenState();
}

class _SystemUsersScreenState extends State<SystemUsersScreen> {
  @override
  void initState() {
    super.initState();
    // Pull accounts added on other devices and send any still waiting on this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PermissionProvider>().refreshUsersFromServer();
    });
  }

  String _addUserMessage(String code, bool ar) {
    switch (code) {
      case kUserSavedOffline:
        return ar
            ? 'لا يوجد اتصال بالسيرفر، حُفظ المستخدم على هذا الجهاز وسيُرسل تلقائياً عند عودة الاتصال'
            : 'No server connection; the user is saved on this device and will be sent automatically';
      case 'USERNAME_TAKEN':
        return ar ? 'اسم المستخدم مستخدم مسبقاً، اختر اسماً آخر' : 'This username is already in use';
      case 'EMAIL_TAKEN':
        return ar ? 'البريد الإلكتروني مستخدم مسبقاً' : 'This email is already in use';
      default:
        return ar ? 'لم يُحفظ المستخدم في السيرفر ($code)' : 'The server did not save the user ($code)';
    }
  }

  void _showUserDialog([ClinicUser? user]) {
    final permissions = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();
    final isEditing = user != null;
    
    final nameController = TextEditingController(text: user?.username);
    final emailController = TextEditingController(text: user?.email);
    final passController = TextEditingController(text: user?.password);
    UserRole selectedRole = user?.defaultRole ?? UserRole.reception;
    List<String> selectedPermissions = user != null ? List.from(user.permissions) : permissions.getDefaultPermissions(selectedRole);
    bool obscurePassword = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(isEditing ? 'Edit User' : 'Add User'),
          content: SizedBox(
            width: MediaQuery.of(context).size.width * 0.9,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'Username'),
                    enabled: !isEditing,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: emailController,
                    decoration: const InputDecoration(labelText: 'Email'),
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: passController,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      suffixIcon: IconButton(
                        icon: Icon(obscurePassword ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => obscurePassword = !obscurePassword),
                      ),
                    ),
                    obscureText: obscurePassword,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<UserRole>(
                    value: selectedRole,
                    decoration: const InputDecoration(labelText: 'Default Role'),
                    items: UserRole.values.map((role) {
                      return DropdownMenuItem(
                        value: role,
                        child: Text(l10n.translate(role.toString().split('.').last)),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() {
                          selectedRole = val;
                          if (val == UserRole.admin) {
                            selectedPermissions = List.from(PermissionProvider.allFeatures);
                          } else {
                            // Reset permissions to defaults for this role
                            selectedPermissions = permissions.getDefaultPermissions(val);
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          selectedRole == UserRole.admin 
                            ? 'Admin Permissions (Full Access)' 
                            : 'Custom Permissions',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                      if (selectedRole != UserRole.admin) ...[
                        TextButton(
                          onPressed: () => setState(() => selectedPermissions = List.from(PermissionProvider.allFeatures)),
                          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                          child: const Text('All', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton(
                          onPressed: () => setState(() => selectedPermissions = []),
                          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                          child: const Text('Clear', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ],
                  ),
                  const Divider(),
                  SizedBox(
                    height: 300,
                    child: ListView(
                      shrinkWrap: true,
                      children: PermissionProvider.allFeatures.map((feature) {
                        return CheckboxListTile(
                          title: Text(
                            feature.replaceAll('_', ' ').toUpperCase(),
                            style: const TextStyle(fontSize: 13),
                          ),
                          value: selectedPermissions.contains(feature),
                          onChanged: selectedRole == UserRole.admin ? null : (val) {
                            setState(() {
                              if (val == true) {
                                selectedPermissions.add(feature);
                              } else {
                                selectedPermissions.remove(feature);
                              }
                            });
                          },
                          controlAffinity: ListTileControlAffinity.leading,
                          dense: true,
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (nameController.text.isEmpty || passController.text.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Username and password are required')),
                  );
                  return;
                }
                
                final newUser = ClinicUser(
                  id: isEditing ? user!.id : DateTime.now().millisecondsSinceEpoch.toString(),
                  username: nameController.text,
                  email: emailController.text,
                  password: passController.text,
                  defaultRole: selectedRole,
                  permissions: selectedPermissions,
                  clinicId: permissions.currentUser?.clinicId ?? 'main_clinic',
                );

                if (isEditing) {
                  permissions.updateUser(newUser);
                  debugPrint('Updated user: ${newUser.username} with ${newUser.permissions.length} permissions');
                } else {
                  final messenger = ScaffoldMessenger.of(this.context);
                  final ar = l10n.isArabic;
                  permissions.addUser(newUser).then((code) {
                    final text = code == null
                        ? (ar ? 'تم حفظ المستخدم في السيرفر' : 'User saved on the server')
                        : _addUserMessage(code, ar);
                    messenger.showSnackBar(SnackBar(content: Text(text)));
                  });
                  debugPrint('Added user: ${newUser.username} with ${newUser.permissions.length} permissions');
                }

                Navigator.pop(ctx);
              } : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissionProvider = context.watch<PermissionProvider>();
    // Filter out SuperAdmins from the list
    final users = permissionProvider.users.where((u) => !u.isSuperAdmin).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('system_users')),
        actions: [
          IconButton(
            icon: const Icon(Icons.admin_panel_settings),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const RoleTemplatesScreen(),
                ),
              );
            },
            tooltip: 'Role Templates',
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: permissionProvider.canModifyData ? () => _showUserDialog() : null,
          ),
        ],
      ),
      body: users.isEmpty
          ? const Center(child: Text('No users found'))
          : ListView.builder(
              itemCount: users.length,
              itemBuilder: (context, index) {
                final user = users[index];
                final isCurrent = permissionProvider.currentUser?.id == user.id;
                
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isCurrent ? Colors.green : null,
                    child: Text(user.username[0].toUpperCase()),
                  ),
                  title: Text(user.username),
                  subtitle: Text('${l10n.translate(user.defaultRole.toString().split('.').last)} (${user.permissions.length} permissions)'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit),
                        onPressed: permissionProvider.canModifyData ? () => _showUserDialog(user) : null,
                      ),
                      if (!isCurrent)
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: permissionProvider.canModifyData ? () => permissionProvider.deleteUser(user.id) : null,
                        ),
                    ],
                  ),

                );
              },
            ),
    );
  }
}
