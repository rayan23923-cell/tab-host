import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import '../providers/drug_catalog_provider.dart';
import '../providers/prescription_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/prescription_history_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/printer_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../models/ticket_template.dart';
import '../providers/clinic_provider.dart';
import '../models/prescription.dart';
import '../models/drug.dart';
import '../models/patient.dart';
import '../providers/pharmacy_provider.dart';
import '../data/pharmacy_data.dart';

import '../services/prescription_printer.dart';
import '../widgets/custom_drug_sheet.dart';
import '../widgets/full_screen_text_editor.dart';
import '../widgets/ready_prescriptions_section.dart';

class PrescriptionScreen extends StatefulWidget {
  final String? patientName;
  final String? age;
  final String? sex;
  final String? patientId;

  const PrescriptionScreen({
    super.key,
    this.patientName,
    this.age,
    this.sex,
    this.patientId,
  });

  @override
  State<PrescriptionScreen> createState() => _PrescriptionScreenState();
}

class _PrescriptionScreenState extends State<PrescriptionScreen> {
  bool _isPrinting = false;
  ui.TextDirection _inputDirection = ui.TextDirection.ltr; // Default LTR
  // Internal controller for Autocomplete to allow clearing it
  TextEditingController? _autocompleteController;
  final TextEditingController _drugSearchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<PrescriptionProvider>();
      if (widget.patientName != null) provider.setPatientName(widget.patientName!);
      if (widget.age != null) provider.setAge(widget.age!);
      if (widget.sex != null) provider.setSex(widget.sex!);
      if (widget.patientId != null) provider.setPatientId(widget.patientId!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final catalogProvider = Provider.of<DrugCatalogProvider>(context);
    final prescriptionProvider = Provider.of<PrescriptionProvider>(context);
    final ticketProvider = Provider.of<TicketProvider>(context);
    final printerProvider = Provider.of<PrinterProvider>(context);
    final clinicProvider = Provider.of<ClinicProvider>(context);
    final pharmacyProvider = Provider.of<PharmacyProvider>(context);
    final paperType = prescriptionProvider.overridePaperType ?? clinicProvider.prescriptionPaperType;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('new_prescription')),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => _showTemplateSelectionModal(context),
            tooltip: 'Print Settings / Templates',
          ),
          IconButton(
            icon: const Icon(Icons.clear_all),
            onPressed: context.watch<PermissionProvider>().canModifyData ? () => prescriptionProvider.clear() : null,
            tooltip: l10n.translate('clear_all'),
          ),
          IconButton(
            icon: Icon(_inputDirection == ui.TextDirection.rtl ? Icons.format_textdirection_r_to_l : Icons.format_textdirection_l_to_r),
            tooltip: 'Switch Input Direction / Language',
            onPressed: () {
               setState(() {
                 _inputDirection = _inputDirection == ui.TextDirection.rtl ? ui.TextDirection.ltr : ui.TextDirection.rtl;
               });
            },
          ),
        ],
      ),
      body: Directionality(
        textDirection: _inputDirection,
        child: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Patient Basic Info
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        TextField(
                          decoration: InputDecoration(
                            labelText: l10n.translate('name'),
                            prefixIcon: const Icon(Icons.person),
                          ),
                          onChanged: (val) => prescriptionProvider.setPatientName(val),
                          controller: TextEditingController(text: prescriptionProvider.patientName)
                            ..selection = TextSelection.fromPosition(
                              TextPosition(offset: prescriptionProvider.patientName.length),
                            ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                decoration: InputDecoration(
                                  labelText: l10n.translate('age'),
                                  prefixIcon: const Icon(Icons.cake, size: 20),
                                  contentPadding: EdgeInsets.zero,
                                ),
                                keyboardType: TextInputType.number,
                                controller: TextEditingController(text: prescriptionProvider.age)
                                  ..selection = TextSelection.fromPosition(
                                    TextPosition(offset: prescriptionProvider.age.length),
                                  ),
                                onChanged: (val) => prescriptionProvider.setAge(val),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                decoration: InputDecoration(
                                  labelText: l10n.translate('sex'),
                                  prefixIcon: const Icon(Icons.wc, size: 20),
                                  contentPadding: EdgeInsets.zero,
                                ),
                                style: const TextStyle(fontSize: 14, color: Colors.black),
                                value: prescriptionProvider.sex,
                                items: ['Male', 'Female']
                                    .map((s) => DropdownMenuItem(value: s, child: Text(l10n.translate(s.toLowerCase()))))
                                    .toList(),
                                onChanged: (val) => prescriptionProvider.setSex(val ?? 'Male'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // One tap adds the usual drugs for a diagnosis, each still editable below.
                ReadyPrescriptionsSection(
                  isArabic: l10n.isArabic,
                  canModify: context.watch<PermissionProvider>().canModifyData,
                  patientAllergies: _patientAllergies(),
                ),
                const SizedBox(height: 16),
                
                // Drug Selection (Searchable Dropdown/Autocomplete)
                Text(l10n.translate('medications'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return Autocomplete<Drug>(
                            displayStringForOption: (drug) => drug.name,
                            optionsBuilder: (TextEditingValue textEditingValue) {
                              if (textEditingValue.text == '') {
                                return const Iterable<Drug>.empty();
                              }
                              final query = textEditingValue.text.toLowerCase();
                              
                              final List<Drug> suggestions = [];
                              final Set<String> processedNames = {};

                              // 1. Existing Catalog
                              final catalogMatches = catalogProvider.drugs.where((drug) {
                                return drug.name.toLowerCase().contains(query);
                              });
                              for (var d in catalogMatches) {
                                if (!processedNames.contains(d.name.toLowerCase())) {
                                  suggestions.add(d);
                                  processedNames.add(d.name.toLowerCase());
                                }
                              }

                              // 2. Pharmacy Inventory
                              final inventoryMatches = pharmacyProvider.drugs.where((drug) {
                                return drug.name.toLowerCase().contains(query) || (drug.code?.toLowerCase().contains(query) ?? false);
                              });
                              for (var d in inventoryMatches) {
                                final strength = d.strength != null && d.strength!.isNotEmpty ? ' ${d.strength}' : '';
                                final form = d.formCategory.isNotEmpty ? ' ${d.formCategory}' : '';
                                final fullName = '${d.name}$form$strength'.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

                                if (!processedNames.contains(fullName.toLowerCase())) {
                                  suggestions.add(Drug(
                                    id: d.id,
                                    name: fullName,
                                    category: d.category,
                                    instructions: d.usageAr ?? '',
                                  ));
                                  processedNames.add(fullName.toLowerCase());
                                }
                              }

                              // 3. National Catalog (Master List)
                              final masterMatches = PharmacyData.fullCatalog.where((drug) {
                                final name = drug['name'].toString().toLowerCase();
                                final code = drug['code'].toString().toLowerCase();
                                return name.contains(query) || code.contains(query);
                              });
                              for (var d in masterMatches) {
                                final name = d['name'].toString();
                                final form = d['form'] != null ? ' ${d['form']}' : '';
                                final strength = d['strength'] != null ? ' ${d['strength']}' : '';
                                final fullName = '$name$form$strength'.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

                                if (!processedNames.contains(fullName.toLowerCase())) {
                                  suggestions.add(Drug(
                                    id: d['code'].toString(),
                                    name: fullName,
                                    category: d['type'].toString(),
                                    instructions: d['usage_ar']?.toString() ?? '',
                                  ));
                                  processedNames.add(fullName.toLowerCase());
                                }
                              }

                              // 4. Not in any list: offer to add it with form + dosing suggestions.
                              final typed = textEditingValue.text.trim();
                              if (typed.isNotEmpty && !processedNames.contains(typed.toLowerCase())) {
                                suggestions.add(Drug(id: _customOptionId, name: typed));
                              }

                              return suggestions;
                            },
                            optionsViewBuilder: (context, onSelected, options) {
                              return Align(
                                alignment: Alignment.topLeft,
                                child: Material(
                                  elevation: 4,
                                  child: ConstrainedBox(
                                    // With the keyboard up only part of the screen is visible; keep the list short
                                    // enough to fit there instead of running under the keyboard.
                                    constraints: BoxConstraints(
                                      maxHeight: MediaQuery.viewInsetsOf(context).bottom > 0
                                          ? ((MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom) * 0.4).clamp(120.0, 300.0)
                                          : 300,
                                      maxWidth: constraints.maxWidth,
                                    ),
                                    child: ListView.builder(
                                      padding: EdgeInsets.zero,
                                      shrinkWrap: true,
                                      itemCount: options.length,
                                      itemBuilder: (context, index) {
                                        final drug = options.elementAt(index);
                                        if (drug.id == _customOptionId) {
                                          return _customOptionTile(drug.name, l10n.isArabic, () => onSelected(drug));
                                        }
                                        // Find stock info
                                        final inventory = pharmacyProvider.drugs;
                                        final invDrug = inventory.any((d) => d.name.toLowerCase() == drug.name.toLowerCase())
                                          ? inventory.firstWhere((d) => d.name.toLowerCase() == drug.name.toLowerCase())
                                          : inventory.any((d) => d.code == drug.id)
                                            ? inventory.firstWhere((d) => d.code == drug.id)
                                            : null;

                                        final hasStock = invDrug != null && invDrug.quantity > 0;
                                        final quantity = invDrug?.quantity ?? 0;

                                        return ListTile(
                                          title: Text(drug.name),
                                          subtitle: Text(drug.category),
                                          trailing: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: hasStock ? Colors.green[50] : Colors.red[50],
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              hasStock ? 'In Pharmacy' : 'External / Not in Stock',
                                              style: TextStyle(
                                                color: hasStock ? Colors.green[800] : Colors.red[800],
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          onTap: () => onSelected(drug),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              );
                            },
                            onSelected: (Drug selection) {
                              if (!context.read<PermissionProvider>().canModifyData) return;
                              if (selection.id == _customOptionId) {
                                _autocompleteController?.clear();
                                _addCustomDrug(selection.name);
                                return;
                              }
                              prescriptionProvider.toggleDrug(selection);
                              _autocompleteController?.clear();
                              // We keep focus so user can search again immediately
                            },
                            fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                              _autocompleteController = controller;
                              return TextField(
                                controller: controller,
                                focusNode: focusNode,
                                // Leave room under the field for the suggestions list, so it isn't
                                // drawn underneath the keyboard.
                                scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 300),
                                decoration: InputDecoration(
                                  hintText: '${l10n.translate('drug_search_hint')}...',
                                  prefixIcon: const Icon(Icons.search),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  filled: true,
                                  fillColor: Colors.grey[100],
                                  suffixIcon: IconButton(
                                    icon: const Icon(Icons.clear, size: 20),
                                    onPressed: () => controller.clear(),
                                  ),
                                ),
                                // Enter picks the first suggestion, or opens "add new drug" when nothing matches.
                                onSubmitted: (_) => onFieldSubmitted(),
                              );
                            },
                          );
                        }
                      ),
                    ),
                    const SizedBox(width: 8),
                    // A drug that isn't in any list: name it, pick its form and dosing.
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.teal.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.add_box_outlined, color: Colors.teal),
                        tooltip: l10n.isArabic ? 'إضافة دواء غير موجود بالقائمة' : 'Add a drug that is not in the list',
                        onPressed: context.watch<PermissionProvider>().canModifyData
                            ? () {
                                final typed = _autocompleteController?.text.trim() ?? '';
                                _autocompleteController?.clear();
                                _addCustomDrug(typed);
                              }
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.blue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.grid_view, color: Colors.blue),
                        tooltip: l10n.translate('drug_catalog'),
                        onPressed: () => _showCategoryDrugModal(context),
                      ),
                    ),
                  ],
                ),
                
                const SizedBox(height: 16),
                
                // Selected Drugs List
                if (prescriptionProvider.selectedDrugs.isNotEmpty)
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: prescriptionProvider.selectedDrugs.length,
                    itemBuilder: (context, index) {
                      final drug = prescriptionProvider.selectedDrugs[index];
                      final conflicts = _checkSafetyConflicts(drug);
                      
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        elevation: conflicts.isNotEmpty ? 4 : 1,
                        shape: conflicts.isNotEmpty 
                          ? RoundedRectangleBorder(
                              side: const BorderSide(color: Colors.orange, width: 2),
                              borderRadius: BorderRadius.circular(12),
                            )
                          : null,
                        child: Column(
                          children: [
                            ListTile(
                              isThreeLine: true,
                              title: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(child: Text(drug.name.replaceAll(RegExp(r'[\r\n]+'), ' '), style: const TextStyle(fontWeight: FontWeight.bold))),
                                  const SizedBox(width: 8),
                                  Builder(
                                    builder: (context) {
                                      final inventory = context.read<PharmacyProvider>().drugs;
                                      final inStock = inventory.any((d) => d.name.toLowerCase() == drug.name.toLowerCase()) ||
                                                      inventory.any((d) => d.code == drug.id);
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: inStock ? Colors.green[50] : Colors.amber[50],
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: inStock ? Colors.green[200]! : Colors.amber[200]!),
                                        ),
                                        child: Text(
                                          inStock ? 'In Pharmacy' : 'External',
                                          style: TextStyle(
                                            color: inStock ? Colors.green[800] : Colors.amber[800],
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                              subtitle: drug.instructions.trim().isEmpty
                                  ? Text(
                                      l10n.isArabic ? 'اضغط لإضافة الجرعة ومرات الأخذ' : 'Tap to add dose and how often',
                                      style: TextStyle(color: Colors.blue[700], fontStyle: FontStyle.italic),
                                    )
                                  : Text(drug.instructions),
                              onTap: context.read<PermissionProvider>().canModifyData ? () => _editDrugDose(index, drug) : null,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.remove_circle, color: Colors.red),
                                        onPressed: context.read<PermissionProvider>().canModifyData ? () => prescriptionProvider.toggleDrug(drug) : null,
                                        tooltip: 'Remove',
                                      ),
                                      PopupMenuButton<String>(
                                        icon: const Icon(Icons.more_vert),
                                        onSelected: (val) {
                                          if (val == 'up') prescriptionProvider.moveDrugUp(index);
                                          if (val == 'down') prescriptionProvider.moveDrugDown(index);
                                          if (val == 'insert') _showSmartInsertDialog(context, index + 1);
                                          if (val == 'dose') _editDrugDose(index, drug);
                                        },
                                        itemBuilder: (ctx) => [
                                          PopupMenuItem(
                                            value: 'dose',
                                            enabled: context.read<PermissionProvider>().canModifyData,
                                            child: Row(children: [const Icon(Icons.edit_note, size: 18), const SizedBox(width: 8), Text(l10n.isArabic ? 'الجرعة ومرات الأخذ' : 'Dose & frequency')]),
                                          ),
                                          PopupMenuItem(
                                            value: 'up',
                                            enabled: index > 0 && context.read<PermissionProvider>().canModifyData,
                                            child: const Row(children: [Icon(Icons.arrow_upward, size: 18), SizedBox(width: 8), Text('Move Up')]),
                                          ),
                                          PopupMenuItem(
                                            value: 'down',
                                            enabled: index < prescriptionProvider.selectedDrugs.length - 1 && context.read<PermissionProvider>().canModifyData,
                                            child: const Row(children: [Icon(Icons.arrow_downward, size: 18), SizedBox(width: 8), Text('Move Down')]),
                                          ),
                                          const PopupMenuDivider(),
                                          PopupMenuItem(
                                            value: 'insert',
                                            enabled: context.read<PermissionProvider>().canModifyData,
                                            child: const Row(children: [Icon(Icons.add_circle_outline, color: Colors.blue, size: 18), SizedBox(width: 8), Text('Insert Below')]),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                            ),
                            if (conflicts.isNotEmpty)
                              Container(
                                color: Colors.orange.withOpacity(0.1),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                child: Column(
                                  children: conflicts.map((msg) => Row(
                                    children: [
                                      const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 16),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(msg, style: TextStyle(color: Colors.orange[900], fontSize: 12, fontWeight: FontWeight.bold))),
                                    ],
                                  )).toList(),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                
                const SizedBox(height: 16),
                
                // Notes Field. Grows with the text (3 to 8 lines) and keeps a generous margin
                // above the keyboard; the expand button opens a full-screen editor for long notes.
                Builder(builder: (context) {
                  final notesController = TextEditingController(text: prescriptionProvider.notes)
                    ..selection = TextSelection.fromPosition(
                      TextPosition(offset: prescriptionProvider.notes.length),
                    );
                  return TextField(
                    decoration: InputDecoration(
                      labelText: l10n.translate('notes_hint'),
                      alignLabelWithHint: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: ExpandEditorButton(
                        controller: notesController,
                        title: l10n.translate('notes_hint'),
                        enabled: context.read<PermissionProvider>().canModifyData,
                        onSaved: prescriptionProvider.setNotes,
                      ),
                    ),
                    minLines: 3,
                    maxLines: 8,
                    keyboardType: TextInputType.multiline,
                    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
                    onChanged: (val) => prescriptionProvider.setNotes(val),
                    controller: notesController,
                  );
                }),
                
                const SizedBox(height: 100), // Space for FAB
              ],
            ),
          ),

        ],
      ),
      ),
      // While the keyboard is up the print button would float right over the field being typed
      // in (notes sit at the bottom), so it steps aside until the keyboard closes.
      floatingActionButton: MediaQuery.viewInsetsOf(context).bottom > 0 ? null : FloatingActionButton.extended(
        onPressed: (prescriptionProvider.selectedDrugs.isEmpty || _isPrinting || !context.read<PermissionProvider>().canModifyData)
            ? null
            : () => _printPrescription(),
        icon: _isPrinting 
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : const Icon(Icons.print),
        label: Text(_isPrinting ? l10n.translate('printing') : l10n.translate('print_save')),
        backgroundColor: prescriptionProvider.selectedDrugs.isEmpty
            ? Colors.grey
            : Colors.blue,
      ),
    );
  }

  void _showTemplateSelectionModal(BuildContext context) {
    final ticketProvider = context.read<TicketProvider>();
    final prescriptionProvider = context.read<PrescriptionProvider>();
    final l10n = context.read<L10nProvider>();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => Consumer<PrescriptionProvider>(
        builder: (context, prescriptionProvider, child) => Container(
          padding: const EdgeInsets.all(20),
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Select Print Template', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
              const Divider(),
              const SizedBox(height: 10),
              const Text('Paper Type / Output Mode:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(
                children: ['Thermal', 'A4', 'A5'].map((type) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(type),
                    selected: (prescriptionProvider.overridePaperType ?? context.read<ClinicProvider>().prescriptionPaperType) == type,
                    onSelected: (selected) {
                      if (selected) {
                        prescriptionProvider.setOverridePaperType(type);
                        context.read<ClinicProvider>().setPrescriptionPaperType(type);
                      }
                    },
                  ),
                )).toList(),
              ),
              const SizedBox(height: 16),
              const Text('Thermal Design Template:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Choose the thermal design to use for this prescription:', style: TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  children: [
                    ...TicketTemplateType.values.where((type) => 
                      type == TicketTemplateType.prescription || 
                      type == TicketTemplateType.drugDescription || 
                      type == TicketTemplateType.instruction || 
                      type == TicketTemplateType.extraction
                    ).map((type) {
                      final templates = ticketProvider.getTemplatesByType(type);
                      if (templates.isEmpty) return const SizedBox.shrink();
                      
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              TicketTemplate.getTypeDisplayName(type),
                              style: TextStyle(color: Colors.blue[800], fontWeight: FontWeight.bold),
                            ),
                          ),
                          ...templates.map((t) => ListTile(
                            title: Text(t.name),
                            selected: prescriptionProvider.selectedTemplateId == t.id || 
                                     (prescriptionProvider.selectedTemplateId == null && t.type == TicketTemplateType.prescription),
                            trailing: (prescriptionProvider.selectedTemplateId == t.id || 
                                      (prescriptionProvider.selectedTemplateId == null && t.type == TicketTemplateType.prescription))
                              ? const Icon(Icons.check_circle, color: Colors.blue)
                              : null,
                            onTap: () {
                              prescriptionProvider.setSelectedTemplateId(t.id);
                              context.read<ClinicProvider>().setPrescriptionTemplate(t.name); // Using standard/modern names if applicable
                            },
                          )),
                          const Divider(),
                        ],
                      );
                    }).toList(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _patientAllergies() {
    final id = context.read<PrescriptionProvider>().patientId;
    if (id == null) return '';
    return Provider.of<PatientProvider>(context, listen: false).getPatientById(id)?.allergies ?? '';
  }

  List<String> _checkSafetyConflicts(Drug drug) {
    final List<String> conflicts = [];
    final l10n = context.read<L10nProvider>();
    final prescriptionProvider = context.read<PrescriptionProvider>();
    
    if (prescriptionProvider.patientId == null) return conflicts;
    
    final patient = Provider.of<PatientProvider>(context, listen: false).getPatientById(prescriptionProvider.patientId!);
    if (patient == null) return conflicts;

    // Allergy check
    if (drug.allergyTags.isNotEmpty) {
      final patientAllergies = patient.allergies.toLowerCase();
      for (final tag in drug.allergyTags) {
        if (patientAllergies.contains(tag.toLowerCase())) {
          conflicts.add(l10n.translate('allergy_warning_msg'));
          break;
        }
      }
    }

    // Pregnancy check
    if (drug.isPregnancyWarning && patient.isPregnant) {
      conflicts.add(l10n.translate('pregnancy_warning_msg'));
    }

    return conflicts;
  }

  void _showCategoryDrugModal(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    final catalogProvider = context.read<DrugCatalogProvider>();
    final drugsByCategory = catalogProvider.drugsByCategory;
    
    // Initially collapse all categories or expand the first one?
    // Let's start with all collapsed for a cleaner view as per "easy to collapse recollapse"
    final Set<String> expandedCategories = {};
    int listVersion = 0;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final prescriptionProvider = context.watch<PrescriptionProvider>();
          
          void toggleAll(bool expand) {
            setModalState(() {
              listVersion++;
              if (expand) {
                expandedCategories.addAll(drugsByCategory.keys);
              } else {
                expandedCategories.clear();
              }
            });
          }

          return Container(
            height: MediaQuery.of(context).size.height * 0.85,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              children: [
                // Header with Controls
                Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 16.0, 8.0, 8.0),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(l10n.translate('drug_catalog'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Controls for Collapse/Expand All
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton.icon(
                            onPressed: () => toggleAll(true),
                            icon: const Icon(Icons.unfold_more, size: 18),
                            label: const Text('Expand All'),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          ),
                          const SizedBox(width: 8),
                          TextButton.icon(
                            onPressed: () => toggleAll(false),
                            icon: const Icon(Icons.unfold_less, size: 18),
                            label: const Text('Collapse All'),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                
                // Content
                Expanded(
                  child: ListView.builder(
                    itemCount: drugsByCategory.keys.length,
                    itemBuilder: (context, categoryIndex) {
                      final category = drugsByCategory.keys.elementAt(categoryIndex);
                      final drugs = drugsByCategory[category]!;
                      final isExpanded = expandedCategories.contains(category);
                      
                      // Calculate selected count for subtitle
                      final selectedCount = drugs.where((d) => prescriptionProvider.isSelected(d.id)).length;
                      
                      return ExpansionTile(
                        key: Key('${category}_$listVersion'), // Force rebuild on "Expand/Collapse All"
                        initiallyExpanded: isExpanded,
                        onExpansionChanged: (expanded) {
                           setModalState(() {
                             if (expanded) {
                               expandedCategories.add(category);
                             } else {
                               expandedCategories.remove(category);
                             }
                           });
                        },
                        title: Text(
                          category, 
                          style: TextStyle(
                            color: Colors.blue[800], 
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          )
                        ),
                        subtitle: selectedCount > 0 
                          ? Text('$selectedCount selected', style: const TextStyle(color: Colors.green, fontSize: 12)) 
                          : null,
                        backgroundColor: Colors.grey[50],
                        children: drugs.map((drug) {
                          final isSelected = prescriptionProvider.isSelected(drug.id);
                          final conflicts = _checkSafetyConflicts(drug);
                          
                          return CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                            isThreeLine: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(drug.name, style: TextStyle(
                              color: conflicts.isNotEmpty ? Colors.orange[900] : null,
                              fontWeight: conflicts.isNotEmpty ? FontWeight.bold : null,
                            )),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(drug.instructions, style: const TextStyle(fontSize: 12)),
                                if (conflicts.isNotEmpty)
                                  Row(
                                    children: [
                                      const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 14),
                                      const SizedBox(width: 4),
                                      Text(l10n.translate('attention'), style: const TextStyle(color: Colors.orange, fontSize: 11, fontWeight: FontWeight.bold)),
                                    ],
                                  ),
                              ],
                            ),
                            value: isSelected,
                            activeColor: Colors.blue,
                            onChanged: (val) {
                              prescriptionProvider.toggleDrug(drug);
                              setModalState(() {}); // Refresh local checkbox state
                            },
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
                
                // Done Button
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(l10n.translate('save')),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showSmartInsertDialog(BuildContext context, int insertIndex) {
    final catalogProvider = context.read<DrugCatalogProvider>();
    final prescriptionProvider = context.read<PrescriptionProvider>();
    final pharmacyProvider = context.read<PharmacyProvider>();
    final l10n = context.read<L10nProvider>();
    
    Drug? tempSelectedDrug;
    String currentText = '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('add_drug_or_note')),
        content: SizedBox(
          width: double.maxFinite,
          child: Directionality(
            textDirection: _inputDirection,
            child: Autocomplete<Drug>(
              displayStringForOption: (drug) => drug.name,
              optionsBuilder: (TextEditingValue textEditingValue) {
                if (textEditingValue.text == '') {
                  return const Iterable<Drug>.empty();
                }
                final query = textEditingValue.text.toLowerCase();
                final List<Drug> suggestions = [];
                final Set<String> processedNames = {};

                // 1. Catalog
                catalogProvider.drugs.where((d) => d.name.toLowerCase().contains(query)).forEach((d) {
                  if (!processedNames.contains(d.name.toLowerCase())) {
                    suggestions.add(d);
                    processedNames.add(d.name.toLowerCase());
                  }
                });

                // 2. Inventory
                pharmacyProvider.drugs.where((d) => d.name.toLowerCase().contains(query) || (d.code?.toLowerCase().contains(query) ?? false)).forEach((d) {
                  if (!processedNames.contains(d.name.toLowerCase())) {
                    suggestions.add(Drug(id: d.id, name: d.name, category: d.category, instructions: d.usageAr ?? ''));
                    processedNames.add(d.name.toLowerCase());
                  }
                });

                // 3. National
                PharmacyData.fullCatalog.where((d) {
                  final name = d['name'].toString().toLowerCase();
                  final code = d['code'].toString().toLowerCase();
                  return name.contains(query) || code.contains(query);
                }).forEach((d) {
                  final name = d['name'].toString();
                  if (!processedNames.contains(name.toLowerCase())) {
                    suggestions.add(Drug(id: d['code'].toString(), name: name, category: d['type'].toString(), instructions: d['usage_ar']?.toString() ?? ''));
                    processedNames.add(name.toLowerCase());
                  }
                });

                return suggestions;
              },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 250, maxWidth: 400),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (context, index) {
                          final drug = options.elementAt(index);
                          final inventory = pharmacyProvider.drugs;
                          final invDrug = inventory.any((d) => d.name.toLowerCase() == drug.name.toLowerCase())
                            ? inventory.firstWhere((d) => d.name.toLowerCase() == drug.name.toLowerCase())
                            : inventory.any((d) => d.code == drug.id)
                              ? inventory.firstWhere((d) => d.code == drug.id)
                              : null;

                          final hasStock = invDrug != null && invDrug.quantity > 0;

                          return ListTile(
                            title: Text(drug.name),
                            subtitle: Text(drug.category),
                            trailing: Text(
                              hasStock ? 'In Pharmacy' : 'External',
                              style: TextStyle(color: hasStock ? Colors.green : Colors.red, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                            onTap: () => onSelected(drug),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
              onSelected: (Drug selection) {
                tempSelectedDrug = selection;
                currentText = selection.name;
              },
              fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                return TextField(
                  controller: controller,
                  focusNode: focusNode,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: l10n.translate('drug_search_hint'),
                    hintText: 'Enter drug name or custom note...',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                       icon: const Icon(Icons.add_box, color: Colors.blue),
                       tooltip: 'Add to List',
                       onPressed: () {
                          // Quick add via icon
                          if (tempSelectedDrug != null) {
                            prescriptionProvider.insertDrug(insertIndex, tempSelectedDrug!);
                            Navigator.pop(ctx);
                          } else if (controller.text.trim().isNotEmpty) {
                            Navigator.pop(ctx);
                            _addCustomDrug(controller.text, insertIndex: insertIndex);
                          } else {
                            Navigator.pop(ctx);
                          }
                       },
                    ),
                  ),
                  onChanged: (val) {
                    currentText = val;
                    tempSelectedDrug = null; // Clear selection if typing continues
                  },
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: () {
               Navigator.pop(ctx);
               if (tempSelectedDrug != null) {
                  prescriptionProvider.insertDrug(insertIndex, tempSelectedDrug!);
               } else if (currentText.trim().isNotEmpty) {
                  _addCustomDrug(currentText, insertIndex: insertIndex);
               }
            },
            child: Text(l10n.translate('add')),
          ),
        ],
      ),
    );
  }

  static const String _customOptionId = '__add_custom_drug__';

  Widget _customOptionTile(String typed, bool isArabic, VoidCallback onTap) {
    return ListTile(
      leading: const Icon(Icons.add_circle, color: Colors.blue),
      title: Text(isArabic ? 'إضافة «$typed» (غير موجود بالقائمة)' : 'Add "$typed" (not in the list)',
          style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(isArabic ? 'اختر النوع (شراب، حبوب...) ومرات الأخذ' : 'Pick the form (syrup, tablets...) and how often'),
      onTap: onTap,
    );
  }

  /// A drug that isn't in the catalog, the pharmacy or the national list: ask for its form and
  /// dosing with one-tap suggestions, then put it on the prescription.
  Future<void> _addCustomDrug(String typed, {int? insertIndex}) async {
    final isArabic = context.read<L10nProvider>().isArabic;
    final result = await showCustomDrugSheet(context, initialName: typed, isArabic: isArabic);
    if (result == null || !mounted) return;
    final provider = context.read<PrescriptionProvider>();
    if (insertIndex != null) {
      provider.insertDrug(insertIndex, result.drug);
    } else {
      provider.toggleDrug(result.drug);
    }
    if (result.saveToCatalog) {
      await context.read<DrugCatalogProvider>().addDrug(result.drug);
    }
  }

  Future<void> _editDrugDose(int index, Drug drug) async {
    final isArabic = context.read<L10nProvider>().isArabic;
    final result = await showCustomDrugSheet(context, initialName: drug.name, isArabic: isArabic, existing: drug);
    if (result == null || !mounted) return;
    context.read<PrescriptionProvider>().replaceDrug(index, result.drug);
  }

  /// The prescription saved by the last "Print & Save", so printing the same prescription again
  /// (say, after turning the printer on) doesn't put a second copy in the history.
  String? _savedSignature;
  String? _savedId;

  Future<void> _printPrescription() async {
    final prescriptionProvider = context.read<PrescriptionProvider>();
    final historyProvider = context.read<PrescriptionHistoryProvider>();
    final isArabic = context.read<L10nProvider>().isArabic;

    if (prescriptionProvider.patientName.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isArabic ? 'اكتب اسم المريض أولاً' : 'Please enter the patient name')),
      );
      return;
    }

    setState(() => _isPrinting = true);
    try {
      final signature = [
        prescriptionProvider.patientName,
        prescriptionProvider.age,
        prescriptionProvider.sex,
        prescriptionProvider.notes,
        ...prescriptionProvider.selectedDrugs.map((d) => '${d.id}|${d.instructions}'),
      ].join('\u0001');
      if (signature != _savedSignature || _savedId == null) {
        _savedId = DateTime.now().millisecondsSinceEpoch.toString();
        _saveToHistory(prescriptionProvider, historyProvider, _savedId!);
        _savedSignature = signature;
      }

      final info = PrescriptionPrinter.buildInfo(
        context,
        id: _savedId!,
        patientName: '${prescriptionProvider.prefix} ${prescriptionProvider.patientName} ${prescriptionProvider.suffix}'.trim(),
        age: prescriptionProvider.age,
        sex: prescriptionProvider.sex,
        notes: prescriptionProvider.notes,
        date: DateTime.now(),
        drugs: List.of(prescriptionProvider.selectedDrugs),
      );
      await PrescriptionPrinter.printPrescription(
        context,
        info,
        paperType: prescriptionProvider.overridePaperType,
        templateId: prescriptionProvider.selectedTemplateId,
      );
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  void _saveToHistory(PrescriptionProvider p, PrescriptionHistoryProvider h, String id) {
    final newPrescription = Prescription(
      id: id,
      patientName: p.patientName,
      age: p.age,
      sex: p.sex,
      notes: p.notes,
      date: DateTime.now(),
      drugs: List.from(p.selectedDrugs),
      patientId: p.patientId,
      prefix: p.prefix,
      suffix: p.suffix,
      requestedByDoctorId: context.read<PermissionProvider>().currentUser?.id,
      requestedByDoctorName: context.read<PermissionProvider>().currentUser?.username,
    );
    h.addPrescription(newPrescription);
  }
}
