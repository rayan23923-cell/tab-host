import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/update_admin_provider.dart';
import '../providers/l10n_provider.dart';
import '../theme/app_theme.dart';
import 'dart:io';

class UpdateUploadScreen extends StatefulWidget {
  const UpdateUploadScreen({super.key});

  @override
  State<UpdateUploadScreen> createState() => _UpdateUploadScreenState();
}

class _UpdateUploadScreenState extends State<UpdateUploadScreen> {
  final _versionController = TextEditingController();
  final _buildController = TextEditingController();
  final _notesController = TextEditingController();

  @override
  void dispose() {
    _versionController.dispose();
    _buildController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final provider = context.watch<UpdateAdminProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Publish New Update'),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (provider.errorMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red),
                    const SizedBox(width: 8),
                    Expanded(child: Text(provider.errorMessage!, style: const TextStyle(color: Colors.red))),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => provider.resetMessages(),
                    ),
                  ],
                ),
              ),
            
            if (provider.successMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline, color: Colors.green),
                    const SizedBox(width: 8),
                    Expanded(child: Text(provider.successMessage!, style: const TextStyle(color: Colors.green))),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => provider.resetMessages(),
                    ),
                  ],
                ),
              ),

            const Text('Update File', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            InkWell(
              onTap: provider.isUploading ? null : () => provider.pickFile(),
              child: Container(
                width: double.maxFinite,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300, style: BorderStyle.solid),
                ),
                child: Column(
                  children: [
                    Icon(provider.selectedFile == null ? Icons.upload_file : Icons.check_circle, 
                         size: 48, 
                         color: provider.selectedFile == null ? Colors.grey : Colors.green),
                    const SizedBox(height: 12),
                    Text(
                      provider.selectedFile == null 
                          ? 'Select Installer (.exe, .msix, .apk)' 
                          : provider.selectedFile!.path.split(Platform.pathSeparator).last,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: provider.selectedFile == null ? Colors.grey.shade700 : Colors.black,
                        fontWeight: provider.selectedFile == null ? FontWeight.normal : FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 24),
            const Text('Version Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 16),
            
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _versionController,
                    decoration: const InputDecoration(
                      labelText: 'Version Name (e.g. 1.0.5)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: provider.setVersion,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _buildController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Build Number (e.g. 5)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) => provider.setBuildNumber(int.tryParse(val) ?? 0),
                  ),
                ),
              ],
            ),
            
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: provider.platform,
              decoration: const InputDecoration(
                labelText: 'Target Platform',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'windows', child: Text('Windows (.exe/.msix)')),
                DropdownMenuItem(value: 'android', child: Text('Android (.apk)')),
              ],
              onChanged: (val) { if (val != null) provider.setPlatform(val); },
            ),
            
            const SizedBox(height: 16),
            SwitchListTile(
              title: const Text('Mandatory Update'),
              subtitle: const Text('Users will be forced to update before continuing'),
              value: provider.isMandatory,
              onChanged: provider.setIsMandatory,
            ),
            
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Release Notes',
                hintText: '- Improved performance\n- Fixed bug with printing...',
                border: OutlineInputBorder(),
              ),
              onChanged: provider.setReleaseNotes,
            ),
            
            const SizedBox(height: 32),
            if (provider.isUploading)
              Center(
                child: Column(
                  children: [
                    LinearProgressIndicator(value: provider.uploadProgress),
                    const SizedBox(height: 8),
                    Text('${(provider.uploadProgress * 100).toInt()}% Uploading to Google Drive...'),
                  ],
                ),
              )
            else
              SizedBox(
                width: double.maxFinite,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: provider.selectedFile == null 
                      ? null 
                      : () => provider.uploadAndPublish(),
                  icon: const Icon(Icons.cloud_upload),
                  label: const Text('PUBLISH UPDATE', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }
}
