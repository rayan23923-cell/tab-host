import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/permission_provider.dart';
import '../services/google_drive_service.dart';
import '../services/auth_service.dart';
import '../models/clinic_user.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final GoogleDriveService _driveService = GoogleDriveService();
  bool _isUploading = false;

  Future<void> _pickAndUploadAvatar(BuildContext context) async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery, imageQuality: 50);

    if (image == null) return;

    setState(() => _isUploading = true);

    try {
      final signedIn = await _driveService.signIn();
      if (!signedIn) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please sign in to Google Drive to upload avatar')),
          );
        }
        setState(() => _isUploading = false);
        return;
      }

      final fileId = await _driveService.uploadFile(File(image.path));
      if (fileId != null && mounted) {
        final provider = context.read<PermissionProvider>();
        if (provider.currentUser != null) {
          await provider.updateProfileImage(provider.currentUser!.id, fileId);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Profile picture updated!')),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userProvider = context.watch<PermissionProvider>();
    final user = userProvider.currentUser;

    if (user == null) {
      return const Scaffold(body: Center(child: Text('Not logged in')));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('User Profile'),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline),
            tooltip: 'Switch Role (Debug)',
            onPressed: () => _showRoleSelection(context),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            Center(
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 80,
                    backgroundColor: Colors.blue.shade100,
                    child: ClipOval(
                      child: user.profileImage != null
                          ? CachedNetworkImage(
                              imageUrl: 'https://drive.google.com/uc?id=${user.profileImage}&export=download',
                              width: 160,
                              height: 160,
                              fit: BoxFit.cover,
                              placeholder: (context, url) => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              errorWidget: (context, url, error) {
                                debugPrint('Profile Image Load Error: $error');
                                return const Icon(Icons.person, size: 80, color: Colors.blue);
                              },
                            )
                          : const Icon(Icons.person, size: 80, color: Colors.blue),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: FloatingActionButton.small(
                      heroTag: 'upload_avatar',
                      onPressed: _isUploading ? null : () => _pickAndUploadAvatar(context),
                      child: _isUploading
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.camera_alt),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            _buildInfoCard(context, user),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _showEditProfileDialog(context, user),
                    icon: const Icon(Icons.edit),
                    label: const Text('Edit Profile'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => userProvider.logout().then((_) => Navigator.of(context).pushReplacementNamed('/login')),
                    icon: const Icon(Icons.logout),
                    label: const Text('Log Out'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade50,
                      foregroundColor: Colors.red,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  Widget _buildInfoCard(BuildContext context, ClinicUser user) {
    final auth = context.read<PermissionProvider>();
    final fbUser = AuthService().currentUser;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            _buildInfoRow(Icons.person_outline, 'Username', user.username),
            const Divider(height: 32),
            Row(
              children: [
                Expanded(child: _buildInfoRow(Icons.email_outlined, 'Email', user.email.isEmpty ? 'Not set' : user.email)),
                if (fbUser != null && !fbUser.emailVerified)
                  TextButton.icon(
                    onPressed: () async {
                      try {
                        await fbUser.sendEmailVerification();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Verification email resent! Check your inbox.')),
                          );
                        }
                      } catch (e) {
                         if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed to resend: $e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.send, size: 16),
                    label: const Text('Resend', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            if (fbUser != null && !fbUser.emailVerified)
              Padding(
                padding: const EdgeInsets.only(left: 40, top: 4),
                child: Text(
                  'Your email is not verified in Firebase.',
                  style: TextStyle(color: Colors.orange.shade800, fontSize: 11),
                ),
              ),
            const Divider(height: 32),
            _buildInfoRow(Icons.badge_outlined, 'Role', user.defaultRole.toString().split('.').last.toUpperCase()),
            const Divider(height: 32),
            _buildInfoRow(Icons.language, 'Preferred Language', user.language.toUpperCase()),
            const Divider(height: 32),
            _buildInfoRow(Icons.security, 'Permissions', '${user.permissions.length} active'),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: Colors.blue.shade700),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
              Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ],
          ),
        ),
      ],
    );
  }

  void _showEditProfileDialog(BuildContext context, ClinicUser user) {
    final nameController = TextEditingController(text: user.username);
    final emailController = TextEditingController(text: user.email);
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Edit Profile'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  enabled: !isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: emailController,
                  enabled: !isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Email Address',
                    prefixIcon: Icon(Icons.email),
                  ),
                  keyboardType: TextInputType.emailAddress,
                ),
                if (isSaving) ...[
                  const SizedBox(height: 20),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 8),
                  const Text('Updating...'),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSaving ? null : () async {
                  if (nameController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Username cannot be empty')),
                    );
                    return;
                  }
                  
                  final newEmail = emailController.text.trim();
                  if (newEmail.isNotEmpty && !newEmail.contains('@')) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please enter a valid email address')),
                    );
                    return;
                  }

                  // If email changed, show a confirmation/warning
                  if (newEmail != user.email) {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Change Email?'),
                        content: const Text(
                          'Changing your email will update your login credentials and password recovery address. '
                          'A verification link will be sent to your new email. You must verify it before the change takes effect in Firebase Auth.',
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                  }
                  
                  setDialogState(() => isSaving = true);
                  
                  try {
                    final updatedUser = user.copyWith(
                      username: nameController.text.trim(),
                      email: newEmail,
                    );
                    
                    await context.read<PermissionProvider>().updateUser(updatedUser);
                    
                    if (mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 10),
                          content: Text(newEmail != user.email 
                            ? 'Profile updated! IMPORTANT: Check $newEmail for a verification link to complete the change.' 
                            : 'Profile updated!'),
                          action: SnackBarAction(label: 'OK', onPressed: () {}),
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      setDialogState(() => isSaving = false);
                      String msg = 'Update failed: $e';
                      if (e.toString().contains('requires-recent-login')) {
                        msg = 'Error: Please log out and back in to change your email (security requirement).';
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(msg)),
                      );
                    }
                  }
                },
                child: const Text('Save'),
              ),
            ],
          );
        }
      ),
    );
  }

  void _showRoleSelection(BuildContext context) {
    final permissions = context.read<PermissionProvider>();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select User'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: permissions.users.map((user) {
              return RadioListTile<String>(
                title: Text(user.username),
                subtitle: Text(user.defaultRole.toString().split('.').last.toUpperCase()),
                value: user.id,
                groupValue: permissions.currentUser?.id,
                onChanged: (val) {
                  if (val != null) {
                    permissions.setCurrentUser(user);
                    Navigator.pop(context);
                  }
                },
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}
