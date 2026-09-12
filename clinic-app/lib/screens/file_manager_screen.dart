import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../providers/router_provider.dart';
import '../widgets/dicom_viewer_widget.dart';

class FileManagerScreen extends StatelessWidget {
  const FileManagerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('File Manager'),
            Consumer<RouterProvider>(
              builder: (context, provider, child) => Text(
                provider.deviceName ?? 'MikroTik Router',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _pickAndUpload(context),
        child: const Icon(Icons.upload_file),
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<RouterProvider>().refreshData(),
        child: Consumer<RouterProvider>(
          builder: (context, provider, child) {
            final res = provider.resources;
            
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Card(
                      color: Colors.blue.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('System Health', style: TextStyle(fontWeight: FontWeight.bold)),
                                Icon(Icons.speed, color: Colors.blue.shade700),
                              ],
                            ),
                            const Divider(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _buildHealthStat('CPU', '${res?.cpuLoad.toStringAsFixed(0) ?? 0}%'),
                                _buildHealthStat('MEM', '${res != null ? ((res.totalMemory - res.freeMemory) / 1024 / 1024).toStringAsFixed(0) : 0}MB'),
                                _buildHealthStat('HDD', '${res != null ? (res.freeHdd / 1024 / 1024).toStringAsFixed(0) : 0}MB'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (provider.isLoading && provider.files.isEmpty)
                  const SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
                if (provider.files.isEmpty && !provider.isLoading)
                  SliverFillRemaining(
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 100),
                        Center(child: Text('No files found')),
                      ],
                    ),
                  ),
                if (provider.files.isNotEmpty)
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final file = provider.files[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          child: Card(
                            elevation: 4,
                            shadowColor: Colors.black12,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            child: ListTile(
                              leading: const Icon(Icons.insert_drive_file, color: Colors.blue),
                              title: Text(file.name),
                              subtitle: Text('${(file.size / 1024).toStringAsFixed(1)} KB - ${file.creationTime}'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (['.dcm', '.jpg', '.jpeg', '.png'].any((ext) => file.name.toLowerCase().endsWith(ext)))
                                    IconButton(
                                      icon: const Icon(Icons.visibility, color: Colors.blue),
                                      onPressed: () => _previewFile(context, provider, file.name),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.red),
                                    onPressed: () => _showDeleteDialog(context, provider, file.id, file.name),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      childCount: provider.files.length,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _previewFile(BuildContext context, RouterProvider provider, String fileName) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final file = await provider.downloadFile(fileName, fileName);
      if (context.mounted) Navigator.pop(context); // Close loading

      if (file != null && context.mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => DicomViewerWidget(paths: [file.path]),
          ),
        );
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to download file for preview')),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _pickAndUpload(BuildContext context) async {
    final provider = context.read<RouterProvider>();
    final result = await FilePicker.platform.pickFiles();
    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      
      if (context.mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => const Center(child: CircularProgressIndicator()),
        );
      }

      final success = await provider.uploadFile(file);
      
      if (context.mounted) {
        Navigator.pop(context); // Close loading dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(success ? 'Upload successful' : provider.error ?? 'Upload failed')),
        );
      }
    }
  }

  void _showDeleteDialog(BuildContext context, RouterProvider provider, String id, String name) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete File'),
        content: Text('Are you sure you want to delete "$name"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
          TextButton(
            onPressed: () {
              provider.deleteFile(id);
              Navigator.pop(context);
            },
            child: const Text('DELETE', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthStat(String label, String value) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }
}
