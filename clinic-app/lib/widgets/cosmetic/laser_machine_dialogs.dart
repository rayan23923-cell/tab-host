import 'package:flutter/material.dart';
import '../../providers/cosmetic_provider.dart';
import '../../models/cosmetic_service.dart';
import 'package:provider/provider.dart';

class AddMachineDialog extends StatefulWidget {
  const AddMachineDialog({super.key});

  @override
  State<AddMachineDialog> createState() => _AddMachineDialogState();
}

class _AddMachineDialogState extends State<AddMachineDialog> {
  final nameController = TextEditingController();
  final roomController = TextEditingController(text: 'Room 1');
  final maxStrokesController = TextEditingController(text: '5000');
  
  List<TextEditingController> wavelengthControllers = [
    TextEditingController(text: '755nm'),
    TextEditingController(text: '1064nm'),
  ];
  
  List<TextEditingController> spotSizeControllers = [
    TextEditingController(text: '10'),
    TextEditingController(text: '15'),
    TextEditingController(text: '20'),
  ];

  @override
  void dispose() {
    nameController.dispose();
    roomController.dispose();
    maxStrokesController.dispose();
    for (var c in wavelengthControllers) {
      c.dispose();
    }
    for (var c in spotSizeControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _addWavelengthField() {
    setState(() {
      wavelengthControllers.add(TextEditingController());
    });
  }

  void _removeWavelengthField(int index) {
    if (wavelengthControllers.length > 1) {
      setState(() {
        wavelengthControllers[index].dispose();
        wavelengthControllers.removeAt(index);
      });
    }
  }

  void _addSpotSizeField() {
    setState(() {
      spotSizeControllers.add(TextEditingController());
    });
  }

  void _removeSpotSizeField(int index) {
    if (spotSizeControllers.length > 1) {
      setState(() {
        spotSizeControllers[index].dispose();
        spotSizeControllers.removeAt(index);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<CosmeticProvider>();

    return AlertDialog(
      title: const Text('Add New Laser Machine'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Machine Name'),
              autofocus: true,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: roomController,
              decoration: const InputDecoration(labelText: 'Default Room'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Wavelengths', style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add_circle, color: Colors.teal),
                  onPressed: _addWavelengthField,
                  tooltip: 'Add wavelength',
                ),
              ],
            ),
            ...wavelengthControllers.asMap().entries.map((entry) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: entry.value,
                        decoration: InputDecoration(
                          hintText: 'e.g., 755nm',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                      onPressed: () => _removeWavelengthField(entry.key),
                    ),
                  ],
                ),
              );
            }).toList(),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Spot Sizes', style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add_circle, color: Colors.teal),
                  onPressed: _addSpotSizeField,
                  tooltip: 'Add spot size',
                ),
              ],
            ),
            ...spotSizeControllers.asMap().entries.map((entry) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: entry.value,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: 'e.g., 10',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                      onPressed: () => _removeSpotSizeField(entry.key),
                    ),
                  ],
                ),
              );
            }).toList(),
            const SizedBox(height: 12),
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
          onPressed: () {
            if (nameController.text.isEmpty) return;
            try {
              final wavelengths = wavelengthControllers
                  .map((c) => c.text.trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
              final spotSizes = spotSizeControllers
                  .map((c) => double.tryParse(c.text.trim()))
                  .where((e) => e != null)
                  .cast<double>()
                  .toList();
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
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

class EditMachineDialog extends StatefulWidget {
  final String oldName;
  final LaserMachine machine;

  const EditMachineDialog({
    super.key,
    required this.oldName,
    required this.machine,
  });

  @override
  State<EditMachineDialog> createState() => _EditMachineDialogState();
}

class _EditMachineDialogState extends State<EditMachineDialog> {
  late TextEditingController nameController;
  late TextEditingController roomController;
  late TextEditingController maxStrokesController;
  late List<TextEditingController> wavelengthControllers;
  late List<TextEditingController> spotSizeControllers;

  @override
  void initState() {
    super.initState();
    nameController = TextEditingController(text: widget.machine.name);
    roomController = TextEditingController(text: widget.machine.defaultRoom);
    maxStrokesController = TextEditingController(text: widget.machine.maxStrokes.toString());
    
    wavelengthControllers = widget.machine.wavelengths
        .map((w) => TextEditingController(text: w))
        .toList();
    if (wavelengthControllers.isEmpty) {
      wavelengthControllers.add(TextEditingController());
    }
    
    spotSizeControllers = widget.machine.supportedSpotSizes
        .map((s) => TextEditingController(text: s.toString()))
        .toList();
    if (spotSizeControllers.isEmpty) {
      spotSizeControllers.add(TextEditingController());
    }
  }

  @override
  void dispose() {
    nameController.dispose();
    roomController.dispose();
    maxStrokesController.dispose();
    for (var c in wavelengthControllers) {
      c.dispose();
    }
    for (var c in spotSizeControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _addWavelengthField() {
    setState(() {
      wavelengthControllers.add(TextEditingController());
    });
  }

  void _removeWavelengthField(int index) {
    if (wavelengthControllers.length > 1) {
      setState(() {
        wavelengthControllers[index].dispose();
        wavelengthControllers.removeAt(index);
      });
    }
  }

  void _addSpotSizeField() {
    setState(() {
      spotSizeControllers.add(TextEditingController());
    });
  }

  void _removeSpotSizeField(int index) {
    if (spotSizeControllers.length > 1) {
      setState(() {
        spotSizeControllers[index].dispose();
        spotSizeControllers.removeAt(index);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<CosmeticProvider>();

    return AlertDialog(
      title: const Text('Edit Laser Machine'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Machine Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: roomController,
              decoration: const InputDecoration(labelText: 'Default Room'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Wavelengths', style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add_circle, color: Colors.teal),
                  onPressed: _addWavelengthField,
                  tooltip: 'Add wavelength',
                ),
              ],
            ),
            ...wavelengthControllers.asMap().entries.map((entry) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: entry.value,
                        decoration: InputDecoration(
                          hintText: 'e.g., 755nm',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                      onPressed: () => _removeWavelengthField(entry.key),
                    ),
                  ],
                ),
              );
            }).toList(),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Spot Sizes', style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add_circle, color: Colors.teal),
                  onPressed: _addSpotSizeField,
                  tooltip: 'Add spot size',
                ),
              ],
            ),
            ...spotSizeControllers.asMap().entries.map((entry) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: entry.value,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: 'e.g., 10',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                      onPressed: () => _removeSpotSizeField(entry.key),
                    ),
                  ],
                ),
              );
            }).toList(),
            const SizedBox(height: 12),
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
          onPressed: () {
            if (nameController.text.isEmpty) return;
            try {
              final wavelengths = wavelengthControllers
                  .map((c) => c.text.trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
              final spotSizes = spotSizeControllers
                  .map((c) => double.tryParse(c.text.trim()))
                  .where((e) => e != null)
                  .cast<double>()
                  .toList();
              final maxStrokes = int.tryParse(maxStrokesController.text) ?? widget.machine.maxStrokes;

              provider.updateLaserMachine(widget.oldName, LaserMachine(
                name: nameController.text,
                defaultRoom: roomController.text,
                wavelengths: wavelengths,
                supportedSpotSizes: spotSizes,
                maxStrokes: maxStrokes,
                status: widget.machine.status,
              ));
              Navigator.pop(context);
            } catch (e) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
              );
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
