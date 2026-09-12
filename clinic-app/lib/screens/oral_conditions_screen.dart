import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../providers/oral_condition_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/oral_condition.dart';

class OralConditionsScreen extends StatefulWidget {
  const OralConditionsScreen({super.key});

  @override
  State<OralConditionsScreen> createState() => _OralConditionsScreenState();
}

class _OralConditionsScreenState extends State<OralConditionsScreen> {
  final _nameController = TextEditingController();
  final _categoryController = TextEditingController();
  File? _selectedImage;
  bool _isLocked = false;
  final _picker = ImagePicker();

  Future<void> _pickImage(StateSetter setState) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      setState(() {
        _selectedImage = File(image.path);
      });
    }
  }

  void _showAddDialog(BuildContext context) {
    _nameController.clear();
    _categoryController.text = 'Soft Tissue';
    _selectedImage = null;
    _isLocked = false;
    
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Add Oral Condition'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () => _pickImage(setState),
                  child: Container(
                    height: 100,
                    width: 100,
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey),
                    ),
                    child: _selectedImage != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(_selectedImage!, fit: BoxFit.cover),
                          )
                        : const Icon(Icons.add_a_photo, size: 40, color: Colors.grey),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(labelText: 'Condition Name'),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _categoryController,
                  decoration: const InputDecoration(labelText: 'Category (e.g. Soft Tissue, Teeth, Gum)'),
                ),
                const SizedBox(height: 16),
                // Optional: Checkbox to mark as "Cannot Delete" (simulating system items)
                CheckboxListTile(
                  title: const Text('Prevent Deletion (Locked)'),
                  value: _isLocked,
                  onChanged: (val) => setState(() => _isLocked = val ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (_nameController.text.isNotEmpty) {
                  context.read<OralConditionProvider>().addCondition(
                    OralCondition(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      name: _nameController.text,
                      category: _categoryController.text,
                      imagePath: _selectedImage?.path,
                      isLocked: _isLocked,
                    ),
                  );
                  Navigator.pop(context);
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditDialog(BuildContext context, OralCondition condition) {
    _nameController.text = condition.name;
    _categoryController.text = condition.category;
    _selectedImage = condition.imagePath != null ? File(condition.imagePath!) : null;
    _isLocked = condition.isLocked;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Edit Oral Condition'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () => _pickImage(setState),
                  child: Container(
                    height: 100,
                    width: 100,
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey),
                    ),
                    child: _selectedImage != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(_selectedImage!, fit: BoxFit.cover),
                          )
                        : const Icon(Icons.add_a_photo, size: 40, color: Colors.grey),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(labelText: 'Condition Name'),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _categoryController,
                  decoration: const InputDecoration(labelText: 'Category'),
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  title: const Text('Prevent Deletion (Locked)'),
                  value: _isLocked,
                  onChanged: (val) => setState(() => _isLocked = val ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (_nameController.text.isNotEmpty) {
                  context.read<OralConditionProvider>().updateCondition(
                    condition.copyWith(
                      name: _nameController.text,
                      category: _categoryController.text,
                      imagePath: _selectedImage?.path,
                      isLocked: _isLocked,
                    ),
                  );
                  Navigator.pop(context);
                }
              },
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Oral Conditions Catalog'),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync Catalog',
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<OralConditionProvider>().syncConditionsRemote();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Syncing oral catalog...')),
              );
            } : null,
          ),
        ],
      ),
      body: Consumer<OralConditionProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          
          final conditions = provider.conditions;
          
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 1.3,
            ),
            itemCount: conditions.length + 1, // +1 for the "Add" button
            itemBuilder: (context, index) {
              // The last item is the Add button
              if (index == conditions.length) {
                return InkWell(
                  onTap: context.read<PermissionProvider>().canModifyData ? () => _showAddDialog(context) : null,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade400, style: BorderStyle.solid),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_circle_outline, size: 32, color: Colors.blue.shade300),
                        const SizedBox(height: 8),
                        const Text('Add New', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                      ],
                    ),
                  ),
                );
              }

              final condition = conditions[index];
              return Card(
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        condition.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        condition.category,
                        style: TextStyle(color: Colors.grey[600], fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Spacer(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          InkWell(
                            onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditDialog(context, condition) : null,
                            borderRadius: BorderRadius.circular(16),
                            child: const Padding(
                              padding: EdgeInsets.all(4.0),
                              child: Icon(Icons.edit, size: 20, color: Colors.blue),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (condition.isLocked)
                            const Padding(
                              padding: EdgeInsets.all(4.0),
                              child: Icon(Icons.lock, size: 20, color: Colors.grey),
                            )
                          else
                            InkWell(
                              onTap: context.read<PermissionProvider>().canModifyData ? () => provider.deleteCondition(condition.id) : null,
                              borderRadius: BorderRadius.circular(16),
                              child: const Padding(
                                padding: EdgeInsets.all(4.0),
                                child: Icon(Icons.delete, size: 20, color: Colors.red),
                              ),
                            ),
                        ],
                      )
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
