import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:intl/intl.dart';
import '../providers/ticket_provider.dart';
import '../providers/printer_provider.dart';
import '../models/ticket_element.dart';
import '../models/ticket_template.dart';
import '../providers/l10n_provider.dart';

class TicketDesignerScreen extends StatefulWidget {
  const TicketDesignerScreen({super.key});

  @override
  State<TicketDesignerScreen> createState() => _TicketDesignerScreenState();
}

class _TicketDesignerScreenState extends State<TicketDesignerScreen> {
  final GlobalKey _previewKey = GlobalKey();
  final ImagePicker _picker = ImagePicker();

  Future<String?> _cropImage(String path) async {
    final croppedFile = await ImageCropper().cropImage(
      sourcePath: path,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Image',
          toolbarColor: Colors.blue,
          toolbarWidgetColor: Colors.white,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
        ),
        IOSUiSettings(
          title: 'Crop Image',
        ),
      ],
    );
    return croppedFile?.path;
  }

  Future<void> _showImageDialog(TicketProvider provider, {TicketElement? existing, int? index}) async {
    final l10n = context.read<L10nProvider>();
    TicketAlignment alignment = existing?.alignment ?? TicketAlignment.center;
    bool isFullWidth = existing?.isFullWidth ?? false;
    String? currentImagePath = existing?.data;
    
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? l10n.translate('add_element') : l10n.translate('edit_element')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (currentImagePath != null) ...[
                  Image.file(File(currentImagePath!), height: 100, fit: BoxFit.contain),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.crop),
                        label: const Text('Crop'),
                        onPressed: () async {
                          final cropped = await _cropImage(currentImagePath!);
                          if (cropped != null) {
                            setDialogState(() => currentImagePath = cropped);
                          }
                        },
                      ),
                    ],
                  ),
                ],
                const Divider(),
                Text(l10n.translate('alignment')),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    IconButton(
                      icon: Icon(Icons.format_align_left, color: alignment == TicketAlignment.left ? Colors.blue : null),
                      onPressed: () => setDialogState(() => alignment = TicketAlignment.left),
                    ),
                    IconButton(
                      icon: Icon(Icons.format_align_center, color: alignment == TicketAlignment.center ? Colors.blue : null),
                      onPressed: () => setDialogState(() => alignment = TicketAlignment.center),
                    ),
                    IconButton(
                      icon: Icon(Icons.format_align_right, color: alignment == TicketAlignment.right ? Colors.blue : null),
                      onPressed: () => setDialogState(() => alignment = TicketAlignment.right),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  title: Text(l10n.translate('full_width')),
                  value: isFullWidth,
                  onChanged: (val) => setDialogState(() => isFullWidth = val ?? false),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  icon: const Icon(Icons.photo_library),
                  label: Text(existing == null ? 'Pick Image' : 'Replace Image'),
                  onPressed: () async {
                    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
                    if (image != null) {
                      setDialogState(() => currentImagePath = image.path);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
            ElevatedButton(
              onPressed: currentImagePath == null ? null : () {
                final newElement = TicketElement(
                  id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                  type: TicketElementType.image,
                  data: currentImagePath!,
                  alignment: alignment,
                  isFullWidth: isFullWidth,
                );
                if (existing == null) {
                  provider.addElement(newElement);
                } else if (index != null) {
                  provider.updateElement(index, newElement);
                }
                Navigator.pop(context);
              },
              child: Text(l10n.translate('save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImage(TicketProvider provider) async {
    await _showImageDialog(provider);
  }

  void _addText(TicketProvider provider) {
    _showTextDialog(provider, null);
  }

  void _addDateTime(TicketProvider provider) {
    provider.addElement(TicketElement(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      type: TicketElementType.dateTime,
      data: 'dd/MM/yyyy HH:mm:ss',
    ));
  }

  void _addDivider(TicketProvider provider) {
    provider.addElement(TicketElement(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      type: TicketElementType.divider,
    ));
  }

  void _addQRCode(TicketProvider provider) {
    final l10n = context.read<L10nProvider>();
    final currentTemplate = provider.currentTemplate;
    
    // Default variables for QR code based on template type
    String defaultData = 'sequence';
    if (currentTemplate?.type == TicketTemplateType.hotspot) defaultData = 'username';
    
    provider.addElement(TicketElement(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      type: TicketElementType.qrCode,
      data: defaultData,
    ));
  }

  void _addVariable(TicketProvider provider) {
    final l10n = context.read<L10nProvider>();
    final currentTemplate = provider.currentTemplate;
    
    // Build variable options based on template type
    List<Widget> variableOptions = [];
    
    if (currentTemplate?.type == TicketTemplateType.hotspot) {
      variableOptions = [
        _variableOption(provider, 'username', 'Username'),
        _variableOption(provider, 'password', 'Password'),
        _variableOption(provider, 'sequence', l10n.translate('ticket_number')),
        _variableOption(provider, 'profile', 'Profile'),
        _variableOption(provider, 'comment', 'Comment'),
        _variableOption(provider, 'limit-uptime', 'Uptime Limit'),
      ];
    } else if (currentTemplate?.type == TicketTemplateType.extraction) {
      variableOptions = [
        _variableOption(provider, 'patient', l10n.translate('name')),
        _variableOption(provider, 'tooth_number', 'Tooth Number'),
        _variableOption(provider, 'date', 'Date'),
        _variableOption(provider, 'instructions', 'Instructions'),
        _variableOption(provider, 'medications', l10n.translate('medications')),
        _variableOption(provider, 'followup_date', 'Follow-up Date'),
      ];
    } else if (currentTemplate?.type == TicketTemplateType.instruction) {
      variableOptions = [
        _variableOption(provider, 'patient', l10n.translate('name')),
        _variableOption(provider, 'instruction_title', 'Title'),
        _variableOption(provider, 'instruction_body', 'Instructions'),
        _variableOption(provider, 'doctor_name', 'Doctor Name'),
        _variableOption(provider, 'clinic_name', 'Clinic Name'),
        _variableOption(provider, 'date', 'Date'),
      ];
    } else if (currentTemplate?.type == TicketTemplateType.drugDescription) {
      // Drug description - patient information variables
      variableOptions = [
        _variableOption(provider, 'patient', l10n.translate('name')),
        _variableOption(provider, 'age', l10n.translate('age')),
        _variableOption(provider, 'sex', l10n.translate('sex')),
        _variableOption(provider, 'medications', l10n.translate('medications')),
        _variableOption(provider, 'notes', l10n.translate('notes_hint')),
        _variableOption(provider, 'date', 'Date'),
      ];
    } else if (currentTemplate?.type == TicketTemplateType.queueTicket) {
      variableOptions = [
        _variableOption(provider, 'patient', l10n.translate('name')),
        _variableOption(provider, 'sequence', l10n.translate('ticket_number')),
        _variableOption(provider, 'service', l10n.translate('service_type')),
        _variableOption(provider, 'date', 'Date'),
      ];
    } else if (currentTemplate?.type == TicketTemplateType.prescription) {
      variableOptions = [
        _variableOption(provider, 'prefix', 'Prefix'),
        _variableOption(provider, 'patient', l10n.translate('name')),
        _variableOption(provider, 'suffix', 'Suffix'),
        _variableOption(provider, 'age_sex', 'Age / Sex'),
        _variableOption(provider, 'medications', l10n.translate('medications')),
        _variableOption(provider, 'notes', l10n.translate('notes_hint')),
        _variableOption(provider, 'date', 'Date'),
      ];
    } else if (currentTemplate?.type == TicketTemplateType.treatmentPlan) {
      variableOptions = [
        _variableOption(provider, 'patient', l10n.translate('name')),
        _variableOption(provider, 'doctor', 'Doctor Name'),
        _variableOption(provider, 'treatment_type', 'Treatment Type'),
        _variableOption(provider, 'teeth', 'Teeth'),
        _variableOption(provider, 'services', 'Services List'),
        _variableOption(provider, 'total_cost', 'Total Cost'),
        _variableOption(provider, 'amount_paid', 'Amount Paid'),
        _variableOption(provider, 'amount_remaining', 'Amount Remaining'),
        _variableOption(provider, 'date', 'Date'),
      ];
    } else {
      // Fallback - no variables
      variableOptions = [
        const Padding(
          padding: EdgeInsets.all(16.0),
          child: Text(
            'No variables available for this template type.',
            textAlign: TextAlign.center,
            style: TextStyle(fontStyle: FontStyle.italic),
          ),
        ),
      ];
    }
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('add_variable')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: variableOptions,
          ),
        ),
      ),
    );
  }

  Widget _variableOption(TicketProvider provider, String key, String label) {
    return ListTile(
      title: Text(label),
      onTap: () {
        provider.addElement(TicketElement(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          type: TicketElementType.variable,
          data: key,
        ));
        Navigator.pop(context);
      },
    );
  }

  void _showTextDialog(TicketProvider provider, TicketElement? existing, [int? index]) {
    final controller = TextEditingController(text: existing?.data ?? '');
    TicketAlignment alignment = existing?.alignment ?? TicketAlignment.center;
    bool isBold = existing?.isBold ?? false;
    bool isInverted = existing?.isInverted ?? false;
    bool isUnderlined = existing?.isUnderlined ?? false;
    double fontSize = existing?.fontSize ?? 14.0;
    final prefixController = TextEditingController(text: existing?.prefix ?? '');
    final suffixController = TextEditingController(text: existing?.suffix ?? '');

    final l10n = context.read<L10nProvider>();
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? l10n.translate('add_element') : l10n.translate('edit_element')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (existing == null || existing.type == TicketElementType.text)
                  TextField(
                    controller: controller,
                    decoration: InputDecoration(hintText: l10n.translate('text')),
                    maxLines: null,
                  ),
                if (existing?.type == TicketElementType.variable) ...[
                  TextField(
                    controller: prefixController,
                    decoration: const InputDecoration(hintText: 'Prefix (e.g., "Name: ")'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: suffixController,
                    decoration: const InputDecoration(hintText: 'Suffix (e.g., " (Patient)")'),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    IconButton(
                      icon: Icon(Icons.format_align_left, color: alignment == TicketAlignment.left ? Colors.blue : null),
                      onPressed: () => setDialogState(() => alignment = TicketAlignment.left),
                    ),
                    IconButton(
                      icon: Icon(Icons.format_align_center, color: alignment == TicketAlignment.center ? Colors.blue : null),
                      onPressed: () => setDialogState(() => alignment = TicketAlignment.center),
                    ),
                    IconButton(
                      icon: Icon(Icons.format_align_right, color: alignment == TicketAlignment.right ? Colors.blue : null),
                      onPressed: () => setDialogState(() => alignment = TicketAlignment.right),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(l10n.translate('bold')),
                    Switch(
                      value: isBold,
                      onChanged: (val) => setDialogState(() => isBold = val),
                    ),
                    const Spacer(),
                    Text(l10n.translate('underline')),
                    Switch(
                      value: isUnderlined,
                      onChanged: (val) => setDialogState(() => isUnderlined = val),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(l10n.translate('invert')),
                    Switch(
                      value: isInverted,
                      onChanged: (val) => setDialogState(() => isInverted = val),
                    ),
                    const Spacer(),
                    Text('${l10n.translate('size')}: '),
                  DropdownButton<double>(
                    value: fontSize,
                    items: [10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 24.0, 32.0, 40.0, 48.0, 56.0, 64.0]
                        .map((size) => DropdownMenuItem(value: size, child: Text(size.toInt().toString())))
                          .toList(),
                      onChanged: (val) => setDialogState(() => fontSize = val ?? 14.0),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
            ElevatedButton(
              onPressed: () {
                final newElement = TicketElement(
                  id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                  type: existing?.type ?? TicketElementType.text,
                  data: (existing == null || existing.type == TicketElementType.text) 
                      ? controller.text 
                      : existing.data,
                  alignment: alignment,
                  isBold: isBold,
                  fontSize: fontSize,
                  isInverted: isInverted,
                  isUnderlined: isUnderlined,
                  prefix: prefixController.text,
                  suffix: suffixController.text,
                );
                if (existing == null) {
                  provider.addElement(newElement);
                } else if (index != null) {
                  provider.updateElement(index, newElement);
                }
                Navigator.pop(context);
              },
              child: Text(l10n.translate('save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _printTicket() async {
    try {
      final RenderRepaintBoundary boundary = _previewKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final Uint8List pngBytes = byteData.buffer.asUint8List();
        await context.read<PrinterProvider>().printReceiptImage(pngBytes);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Print error: $e')));
    }
  }

  Widget _buildElementPreview(TicketElement element) {
    TextAlign textAlign;
    switch (element.alignment) {
      case TicketAlignment.left: textAlign = TextAlign.left; break;
      case TicketAlignment.center: textAlign = TextAlign.center; break;
      case TicketAlignment.right: textAlign = TextAlign.right; break;
    }

    switch (element.type) {
      case TicketElementType.text:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: element.isInverted 
              ? BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(2)) 
              : null,
          child: Text(
            element.data,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: element.fontSize,
              fontWeight: element.isBold ? FontWeight.bold : FontWeight.normal,
              decoration: element.isUnderlined ? TextDecoration.underline : null,
              fontFamily: 'monospace',
              color: element.isInverted ? Colors.white : Colors.black,
            ),
          ),
        );
      case TicketElementType.image:
        Alignment alignment;
        switch (element.alignment) {
          case TicketAlignment.left: alignment = Alignment.centerLeft; break;
          case TicketAlignment.center: alignment = Alignment.center; break;
          case TicketAlignment.right: alignment = Alignment.centerRight; break;
        }
        return Container(
          alignment: alignment,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Image.file(
            File(element.data),
            width: element.isFullWidth ? double.infinity : 150,
            fit: element.isFullWidth ? BoxFit.fitWidth : BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(Icons.broken_image, size: 50),
          ),
        );
      case TicketElementType.dateTime:
        final now = DateTime.now();
        final formatted = DateFormat(element.data).format(now);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: element.isInverted 
              ? BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(2)) 
              : null,
          child: Text(
            formatted,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: element.fontSize,
              fontWeight: element.isBold ? FontWeight.bold : FontWeight.normal,
              decoration: element.isUnderlined ? TextDecoration.underline : null,
              fontFamily: 'monospace',
              color: element.isInverted ? Colors.white : Colors.black,
            ),
          ),
        );
      case TicketElementType.divider:
        return const Divider(color: Colors.black, thickness: 1);
      case TicketElementType.variable:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: element.isInverted 
              ? BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(2)) 
              : null,
          child: Text(
            '${element.prefix}{${element.data}}${element.suffix}',
            textAlign: textAlign,
            style: TextStyle(
              fontSize: element.fontSize,
              fontWeight: element.isBold ? FontWeight.bold : FontWeight.normal,
              decoration: element.isUnderlined ? TextDecoration.underline : null,
              color: element.isInverted ? Colors.white : Colors.blue,
              fontFamily: 'monospace',
            ),
          ),
        );
      case TicketElementType.qrCode:
        Alignment alignment;
        switch (element.alignment) {
          case TicketAlignment.left: alignment = Alignment.centerLeft; break;
          case TicketAlignment.center: alignment = Alignment.center; break;
          case TicketAlignment.right: alignment = Alignment.centerRight; break;
        }
        return Container(
          alignment: alignment,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            width: element.isFullWidth ? 150 : 80,
            height: element.isFullWidth ? 150 : 80,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.black),
              color: Colors.white,
            ),
            child: const Center(child: Icon(Icons.qr_code, size: 40)),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ticketProvider = Provider.of<TicketProvider>(context);
    final printerProvider = Provider.of<PrinterProvider>(context);

    final l10n = context.watch<L10nProvider>();

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Expanded(
              child: DropdownButton<String>(
                value: ticketProvider.currentTemplateId,
                isExpanded: true,
                dropdownColor: Theme.of(context).primaryColor,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                underline: Container(),
                items: ticketProvider.templates.values.map((template) {
                  return DropdownMenuItem(
                    value: template.id,
                    child: Row(
                      children: [
                        Icon(_getIconForTemplateType(template.type), size: 16, color: Colors.white),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            template.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (id) {
                  if (id != null) ticketProvider.switchTemplate(id);
                },
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.add),
            tooltip: 'New Template',
            onSelected: (type) => _showNewTemplateDialog(ticketProvider, type),
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'hotspot', child: Row(children: [Icon(Icons.wifi), SizedBox(width: 8), Text('Hotspot Ticket')])),
              const PopupMenuItem(value: 'drug', child: Row(children: [Icon(Icons.medication), SizedBox(width: 8), Text('Drug Description')])),
              const PopupMenuItem(value: 'extraction', child: Row(children: [Icon(Icons.medical_services), SizedBox(width: 8), Text('Extraction Instructions')])),
              const PopupMenuItem(value: 'instruction', child: Row(children: [Icon(Icons.description), SizedBox(width: 8), Text('General Instructions')])),
              const PopupMenuItem(value: 'queue', child: Row(children: [Icon(Icons.queue), SizedBox(width: 8), Text('Queue Ticket')])),
              const PopupMenuItem(value: 'prescription', child: Row(children: [Icon(Icons.receipt_long), SizedBox(width: 8), Text('Prescription')])),
              const PopupMenuItem(value: 'treatmentPlan', child: Row(children: [Icon(Icons.assignment), SizedBox(width: 8), Text('Treatment Plan')])),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Rename Template',
            onPressed: () => _showRenameTemplateDialog(ticketProvider),
          ),
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: 'Duplicate Template',
            onPressed: ticketProvider.currentTemplateId != null
                ? () => ticketProvider.duplicateTemplate(ticketProvider.currentTemplateId!)
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: 'Delete Template',
            onPressed: ticketProvider.templates.length > 1
                ? () => _showDeleteTemplateDialog(ticketProvider)
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep),
            tooltip: l10n.translate('clear_all'),
            onPressed: () {
              showDialog(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(l10n.translate('clear_all')),
                  content: Text(l10n.translate('remove_all_elements')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
                    TextButton(onPressed: () {
                      ticketProvider.clear();
                      Navigator.pop(context);
                    }, child: Text(l10n.translate('clear_all'))),
                  ],
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.print),
            onPressed: printerProvider.isConnected ? _printTicket : null,
          ),
        ],
      ),
      body: Column(
        children: [
          // Preview Section
          Expanded(
            flex: 2,
            child: Center(
              child: Container(
                width: 384, // Standard 58mm dots width
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Colors.grey.shade300),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 10, spreadRadius: 2),
                  ],
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SingleChildScrollView(
                    child: RepaintBoundary(
                      key: _previewKey,
                      child: Container(
                        width: 384, // Keep internal width for rendering consistency
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
                        color: Colors.white,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: ticketProvider.elements.map((e) => _buildElementPreview(e)).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          // Toolbox
          Container(
            height: 60,
            color: Colors.grey.shade100,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ToolButton(icon: Icons.text_fields, label: l10n.translate('text'), onTap: () => _addText(ticketProvider)),
                _ToolButton(icon: Icons.image, label: l10n.translate('image'), onTap: () => _pickImage(ticketProvider)),
                _ToolButton(icon: Icons.access_time, label: l10n.translate('time'), onTap: () => _addDateTime(ticketProvider)),
                _ToolButton(icon: Icons.horizontal_rule, label: l10n.translate('divider'), onTap: () => _addDivider(ticketProvider)),
                _ToolButton(icon: Icons.code, label: l10n.translate('variable'), onTap: () => _addVariable(ticketProvider)),
                _ToolButton(icon: Icons.qr_code, label: 'QR', onTap: () => _addQRCode(ticketProvider)),
              ],
            ),
          ),
          const Divider(height: 1),
          // Designer Section (Reorderable List)
          Expanded(
            flex: 3,
            child: ReorderableListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: ticketProvider.elements.length,
              onReorder: ticketProvider.reorderElements,
              itemBuilder: (context, i) {
                final element = ticketProvider.elements[i];
                return Card(
                  key: Key(element.id),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Icon(_getIconForType(element.type), color: Colors.grey),
                      ),
                    ),
                    title: Text(_getTitleForElement(element), maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(element.type.name.toUpperCase(), style: const TextStyle(fontSize: 10)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (element.type == TicketElementType.text || 
                            element.type == TicketElementType.variable || 
                            element.type == TicketElementType.dateTime)
                          IconButton(
                            icon: const Icon(Icons.edit, size: 20),
                            onPressed: () => _showTextDialog(ticketProvider, element, i),
                          ),
                        if (element.type == TicketElementType.image)
                          IconButton(
                            icon: const Icon(Icons.edit, size: 20),
                            onPressed: () => _showImageDialog(ticketProvider, existing: element, index: i),
                          ),
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                          onPressed: () => ticketProvider.removeElement(i),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  IconData _getIconForType(TicketElementType type) {
    switch (type) {
      case TicketElementType.text: return Icons.text_fields;
      case TicketElementType.image: return Icons.image;
      case TicketElementType.dateTime: return Icons.access_time;
      case TicketElementType.divider: return Icons.horizontal_rule;
      case TicketElementType.variable: return Icons.code;
      case TicketElementType.qrCode: return Icons.qr_code;
    }
  }

  String _getTitleForElement(TicketElement element) {
    final l10n = context.read<L10nProvider>();
    if (element.type == TicketElementType.text) return element.data;
    if (element.type == TicketElementType.image) return l10n.translate('image');
    if (element.type == TicketElementType.dateTime) return l10n.translate('time');
    if (element.type == TicketElementType.variable) return '${l10n.translate('variable')}: ${element.data}';
    return l10n.translate('divider');
  }

  IconData _getIconForTemplateType(TicketTemplateType type) {
    switch (type) {
      case TicketTemplateType.hotspot:
        return Icons.wifi;
      case TicketTemplateType.drugDescription:
        return Icons.medication;
      case TicketTemplateType.extraction:
        return Icons.medical_services;
      case TicketTemplateType.instruction:
        return Icons.description;
      case TicketTemplateType.queueTicket:
        return Icons.queue;
      case TicketTemplateType.prescription:
        return Icons.receipt_long;
      case TicketTemplateType.treatmentPlan:
        return Icons.assignment;
    }
  }

  void _showNewTemplateDialog(TicketProvider provider, String type) {
    final controller = TextEditingController();
    final l10n = context.read<L10nProvider>();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: const Text('New Template'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Template Name',
            hintText: 'e.g., Amoxicillin 500mg',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                TicketTemplateType templateType;
                switch (type) {
                  case 'hotspot':
                    templateType = TicketTemplateType.hotspot;
                    break;
                  case 'drug':
                    templateType = TicketTemplateType.drugDescription;
                    break;
                  case 'extraction':
                    templateType = TicketTemplateType.extraction;
                    break;
                  case 'instruction':
                    templateType = TicketTemplateType.instruction;
                    break;
                  case 'queue':
                    templateType = TicketTemplateType.queueTicket;
                    break;
                  case 'prescription':
                    templateType = TicketTemplateType.prescription;
                    break;
                  case 'treatmentPlan':
                    templateType = TicketTemplateType.treatmentPlan;
                    break;
                  default:
                    templateType = TicketTemplateType.hotspot;
                }
                provider.createTemplate(controller.text, templateType);
                Navigator.pop(context);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showRenameTemplateDialog(TicketProvider provider) {
    if (provider.currentTemplate == null) return;
    
    final controller = TextEditingController(text: provider.currentTemplate!.name);
    final l10n = context.read<L10nProvider>();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: const Text('Rename Template'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Template Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                provider.renameTemplate(provider.currentTemplateId!, controller.text);
                Navigator.pop(context);
              }
            },
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
  }

  void _showDeleteTemplateDialog(TicketProvider provider) {
    if (provider.currentTemplate == null) return;
    
    final l10n = context.read<L10nProvider>();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Template'),
        content: Text('Are you sure you want to delete "${provider.currentTemplate!.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              provider.deleteTemplate(provider.currentTemplateId!);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ToolButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: Colors.blue),
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.blue)),
        ],
      ),
    );
  }
}
