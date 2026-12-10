import 'package:flutter/material.dart';
import '../../providers/cosmetic_provider.dart';
import '../../providers/l10n_provider.dart';
import '../../models/cosmetic_service.dart';
import 'laser_machine_dialogs.dart';
import 'dynamic_list_input.dart';
import 'package:provider/provider.dart';
import '../../providers/permission_provider.dart';

class LaserSettingsTab extends StatelessWidget {
  const LaserSettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CosmeticProvider>();
    final l10n = context.read<L10nProvider>();
    final settings = provider.allMachineSettings;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add Machine'),
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _showAddMachineDialog(context) : null,
          ),
        ),
        Expanded(
          child: ListView(
            children: settings.entries.map((e) {
              final controller = TextEditingController(text: e.value.maxStrokes.toString());
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: ExpansionTile(
                  title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${l10n.translate('status_${e.value.status.name}')} • ${e.value.defaultRoom}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit, size: 20),
                        onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditMachineDialog(context, e.key, e.value) : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                        onPressed: context.read<PermissionProvider>().canModifyData ? () => _confirmDeleteMachine(context, e.key) : null,
                      ),
                    ],
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(l10n.translate('max_strokes_label'))),
                              SizedBox(
                                width: 100,
                                child: TextField(
                                  controller: controller,
                                  enabled: context.read<PermissionProvider>().canModifyData,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(suffixText: ' pts'),
                                  onSubmitted: (val) {
                                    final limit = int.tryParse(val);
                                    if (limit != null) {
                                      final m = e.value;
                                      provider.setMachineSettings(LaserMachine(
                                        name: m.name,
                                        defaultRoom: m.defaultRoom,
                                        wavelengths: m.wavelengths,
                                        supportedSpotSizes: m.supportedSpotSizes,
                                        maxStrokes: limit,
                                        status: m.status,
                                      ));
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<MachineStatus>(
                            value: e.value.status,
                            decoration: InputDecoration(labelText: l10n.translate('status_label')),
                            items: MachineStatus.values.map((s) => DropdownMenuItem(
                              value: s, 
                              child: Text(l10n.translate('status_${s.name}')),
                            )).toList(),
                            onChanged: context.read<PermissionProvider>().canModifyData ? (s) {
                              if (s != null) provider.setMachineStatus(e.key, s);
                            } : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  void _showAddMachineDialog(BuildContext context) {
    final provider = context.read<CosmeticProvider>();
    final nameController = TextEditingController();
    final roomController = TextEditingController(text: 'Room 1');
    final maxStrokesController = TextEditingController(text: '5000');
    
    List<String> wavelengths = ['755nm', '1064nm'];
    List<double> spotSizes = [14.0, 16.0, 18.0];

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add New Laser Machine'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Machine Name'),
                autofocus: true,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: roomController,
                decoration: const InputDecoration(labelText: 'Default Room'),
              ),
              const SizedBox(height: 16),
              DynamicListInput<String>(
                label: 'Wavelengths',
                initialValues: wavelengths,
                onChanged: (val) => wavelengths = val,
              ),
              const SizedBox(height: 16),
              DynamicListInput<double>(
                label: 'Spot Sizes',
                initialValues: spotSizes,
                isNumber: true,
                onChanged: (val) => spotSizes = val,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: maxStrokesController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Max Strokes'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (nameController.text.isEmpty) return;
              try {
                final maxStrokes = int.tryParse(maxStrokesController.text) ?? 5000;

                provider.addLaserMachine(LaserMachine(
                  name: nameController.text,
                  defaultRoom: roomController.text,
                  wavelengths: wavelengths,
                  supportedSpotSizes: spotSizes,
                  maxStrokes: maxStrokes,
                ));
                Navigator.pop(context);
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                );
              }
            } : null,
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void _showEditMachineDialog(BuildContext context, String oldName, LaserMachine machine) {
    final provider = context.read<CosmeticProvider>();
    final nameController = TextEditingController(text: machine.name);
    final roomController = TextEditingController(text: machine.defaultRoom);
    final maxStrokesController = TextEditingController(text: machine.maxStrokes.toString());
    
    List<String> wavelengths = List.from(machine.wavelengths);
    List<double> spotSizes = List.from(machine.supportedSpotSizes);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Laser Machine'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Machine Name'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: roomController,
                decoration: const InputDecoration(labelText: 'Default Room'),
              ),
              const SizedBox(height: 16),
              DynamicListInput<String>(
                label: 'Wavelengths',
                initialValues: wavelengths,
                onChanged: (val) => wavelengths = val,
              ),
              const SizedBox(height: 16),
              DynamicListInput<double>(
                label: 'Spot Sizes',
                initialValues: spotSizes,
                isNumber: true,
                onChanged: (val) => spotSizes = val,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: maxStrokesController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Max Strokes'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (nameController.text.isEmpty) return;
              try {
                final maxStrokes = int.tryParse(maxStrokesController.text) ?? machine.maxStrokes;

                provider.updateLaserMachine(oldName, LaserMachine(
                  name: nameController.text,
                  defaultRoom: roomController.text,
                  wavelengths: wavelengths,
                  supportedSpotSizes: spotSizes,
                  maxStrokes: maxStrokes,
                  status: machine.status,
                ));
                Navigator.pop(context);
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                );
              }
            } : null,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteMachine(BuildContext context, String machineName) {
    final provider = context.read<CosmeticProvider>();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Machine'),
        content: Text('Are you sure you want to delete "$machineName"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              provider.removeLaserMachine(machineName);
              Navigator.pop(context);
            } : null,
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class ListSettingsTab extends StatelessWidget {
  final CosmeticServiceType type;
  const ListSettingsTab({super.key, required this.type});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CosmeticProvider>();
    final l10n = context.read<L10nProvider>();
    
    List<String> items;
    String addLabel;
    String hintText;
    Function(List<String>) onUpdate;

    switch (type) {
      case CosmeticServiceType.botox:
        items = provider.botoxBrands;
        addLabel = l10n.translate('add_brand_btn');
        hintText = l10n.translate('brand_name_hint');
        onUpdate = provider.setBotoxBrands;
        break;
      case CosmeticServiceType.filler:
        items = provider.fillerBrands;
        addLabel = l10n.translate('add_brand_btn');
        hintText = l10n.translate('brand_name_hint');
        onUpdate = provider.setFillerBrands;
        break;
      case CosmeticServiceType.skinCare:
        items = provider.skinCareTreatments;
        addLabel = l10n.translate('add_treatment_btn');
        hintText = l10n.translate('treatment_name_hint');
        onUpdate = provider.setSkinCareTreatments;
        break;
      default:
        items = [];
        addLabel = '';
        hintText = '';
        onUpdate = (_) {};
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: Text(addLabel),
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _showAddItemDialog(context, hintText, items, onUpdate) : null,
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return ListTile(
                title: Text(item),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: context.read<PermissionProvider>().canModifyData ? () {
                    final newList = List<String>.from(items)..removeAt(index);
                    onUpdate(newList);
                  } : null,
                ),
              );
            },
          ),
        ),
        if (type == CosmeticServiceType.skinCare) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: Text(l10n.translate('add_serum_btn')),
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showAddItemDialog(context, l10n.translate('serum_name_hint'), provider.skinCareSerums, provider.setSkinCareSerums) : null,
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: provider.skinCareSerums.length,
              itemBuilder: (context, index) {
                final item = provider.skinCareSerums[index];
                return ListTile(
                  title: Text(item),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: context.read<PermissionProvider>().canModifyData ? () {
                      final newList = List<String>.from(provider.skinCareSerums)..removeAt(index);
                      provider.setSkinCareSerums(newList);
                    } : null,
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  void _showAddItemDialog(BuildContext context, String hint, List<String> currentItems, Function(List<String>) onUpdate) {
    final controller = TextEditingController();
    final l10n = context.read<L10nProvider>();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text(hint),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (controller.text.isNotEmpty) {
                final newList = List<String>.from(currentItems)..add(controller.text);
                onUpdate(newList);
                Navigator.pop(context);
              }
            } : null,
            child: Text(l10n.translate('add')),
          ),
        ],
      ),
    );
  }
}
