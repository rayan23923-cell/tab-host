import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'dart:typed_data';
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
import '../widgets/ticket_renderer.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../providers/patient_provider.dart';
import '../models/ticket_template.dart';
import '../providers/clinic_provider.dart';
import '../models/prescription.dart';
import '../models/drug.dart';
import '../models/patient.dart';
import '../providers/pharmacy_provider.dart';
import '../data/pharmacy_data.dart';

import '../services/google_drive_service.dart';
import '../utils/pdf_utils.dart';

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
  final GlobalKey _printKey = GlobalKey();
  final GoogleDriveService _driveService = GoogleDriveService();
  Map<String, String>? _currentPrintData;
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
                                    instructions: d['usage_ar'].toString(),
                                  ));
                                  processedNames.add(fullName.toLowerCase());
                                }
                              }

                              return suggestions;
                            },
                            optionsViewBuilder: (context, onSelected, options) {
                              return Align(
                                alignment: Alignment.topLeft,
                                child: Material(
                                  elevation: 4,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxHeight: 300, maxWidth: constraints.maxWidth),
                                    child: ListView.builder(
                                      padding: EdgeInsets.zero,
                                      shrinkWrap: true,
                                      itemCount: options.length,
                                      itemBuilder: (context, index) {
                                        final drug = options.elementAt(index);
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
                              prescriptionProvider.toggleDrug(selection);
                              _autocompleteController?.clear();
                              // We keep focus so user can search again immediately
                            },
                            fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                              _autocompleteController = controller;
                              return TextField(
                                controller: controller,
                                focusNode: focusNode,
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
                                onSubmitted: (val) {
                                  // Optional: Handle submit
                                },
                              );
                            },
                          );
                        }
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
                              subtitle: Text(drug.instructions),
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
                                        },
                                        itemBuilder: (ctx) => [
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
                
                // Notes Field
                TextField(
                  decoration: InputDecoration(
                    labelText: l10n.translate('notes_hint'),
                    alignLabelWithHint: true,
                    border: const OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  onChanged: (val) => prescriptionProvider.setNotes(val),
                  controller: TextEditingController(text: prescriptionProvider.notes)
                    ..selection = TextSelection.fromPosition(
                      TextPosition(offset: prescriptionProvider.notes.length),
                    ),
                ),
                
                const SizedBox(height: 100), // Space for FAB
              ],
            ),
          ),

          // Hidden Renderer for Printing
          if (_currentPrintData != null)
            Positioned(
              left: -1000,
              top: 0,
              child: Opacity(
                opacity: 0.01,
                child: RepaintBoundary(
                  key: _printKey,
                  child: Material(
                    color: Colors.white,
                    child: TicketRenderer(
                      template: (prescriptionProvider.selectedTemplateId != null 
                        ? ticketProvider.templates[prescriptionProvider.selectedTemplateId] 
                        : ticketProvider.getEffectiveTemplate(TicketTemplateType.prescription)) ?? ticketProvider.getEffectiveTemplate(TicketTemplateType.prescription)!,
                      data: _currentPrintData!,
                      headerImageId: context.read<PermissionProvider>().currentUser?.preferences['presc_header_image'],
                      footerImageId: context.read<PermissionProvider>().currentUser?.preferences['presc_footer_image'],
                      headerText: context.read<PermissionProvider>().currentUser?.preferences['presc_header_text'],
                      footerText: context.read<PermissionProvider>().currentUser?.preferences['presc_footer_text'],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      ),
      floatingActionButton: FloatingActionButton.extended(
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
                    suggestions.add(Drug(id: d['code'].toString(), name: name, category: d['type'].toString(), instructions: d['usage_ar'].toString()));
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
                          } else if (controller.text.isNotEmpty) {
                             // Create custom drug/note
                             final customDrug = Drug(
                               id: DateTime.now().millisecondsSinceEpoch.toString(),
                               name: controller.text,
                               instructions: '',
                               category: 'Custom',
                             );
                             prescriptionProvider.insertDrug(insertIndex, customDrug);
                          }
                          Navigator.pop(ctx);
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
               if (tempSelectedDrug != null) {
                  prescriptionProvider.insertDrug(insertIndex, tempSelectedDrug!);
               } else if (currentText.isNotEmpty) {
                   final customDrug = Drug(
                     id: DateTime.now().millisecondsSinceEpoch.toString(),
                     name: currentText,
                     instructions: '',
                     category: 'Custom',
                   );
                   prescriptionProvider.insertDrug(insertIndex, customDrug);
               }
               Navigator.pop(ctx);
            },
            child: Text(l10n.translate('add')),
          ),
        ],
      ),
    );
  }

  Future<void> _printPrescription() async {
    final ticketProvider = context.read<TicketProvider>();
    final prescriptionProvider = context.read<PrescriptionProvider>();
    final historyProvider = context.read<PrescriptionHistoryProvider>();
    final printerProvider = context.read<PrinterProvider>();
    final clinicProvider = context.read<ClinicProvider>();
    
    // Validate data
    if (prescriptionProvider.patientName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter patient name')));
      return;
    }

    final paperType = prescriptionProvider.overridePaperType ?? clinicProvider.prescriptionPaperType;

    if (paperType == 'Thermal') {
      if (ticketProvider.elements.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please design a ticket first in the Designer!')),
        );
        return;
      }
      if (!printerProvider.isConnected) {
        final connect = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Printer Disconnected'),
            content: const Text('A thermal printer is required but not connected. Would you like to connect one now?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Go to Settings')),
            ],
          ),
        );
        if (connect == true) {
          if (mounted) Navigator.pushNamed(context, '/printer');
        }
        return;
      }
    }

    setState(() => _isPrinting = true);

    try {
      final String generatedId = DateTime.now().millisecondsSinceEpoch.toString();
      if (paperType == 'Thermal') {
        await _printThermal(prescriptionProvider, ticketProvider, historyProvider, printerProvider, generatedId);
      } else {
        await _printPdf(prescriptionProvider, historyProvider, clinicProvider, paperType, generatedId);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      setState(() {
        _isPrinting = false;
        _currentPrintData = null;
      });
    }
  }

  Future<void> _printThermal(
    PrescriptionProvider prescriptionProvider,
    TicketProvider ticketProvider,
    PrescriptionHistoryProvider historyProvider,
    PrinterProvider printerProvider,
    String prescriptionId,
  ) async {
    setState(() {
      final printData = prescriptionProvider.getPrintData();
      _currentPrintData = {
        ...printData,
        'id': prescriptionId,
        'prefix': prescriptionProvider.prefix,
        'patient': '${prescriptionProvider.prefix} ${prescriptionProvider.patientName} ${prescriptionProvider.suffix}'.trim(),
        'suffix': prescriptionProvider.suffix,
        'age_sex': '${prescriptionProvider.age} / ${prescriptionProvider.sex}',
        'medications_list': prescriptionProvider.selectedDrugs.map((d) => '• ${d.name}\n  (${d.instructions})').join('\n\n'),
        'notes': prescriptionProvider.notes,
        'date': DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()),
      };
    });

    await Future.delayed(const Duration(milliseconds: 600));
    final RenderRepaintBoundary boundary = _printKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    
    int retries = 0;
    while (boundary.debugNeedsPaint && retries < 15) {
      await Future.delayed(const Duration(milliseconds: 100));
      retries++;
    }

    final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    
    if (byteData != null) {
      final Uint8List pngBytes = byteData.buffer.asUint8List();
      _saveToHistory(prescriptionProvider, historyProvider, prescriptionId);
      await printerProvider.printReceiptImage(pngBytes);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sent to thermal printer!')));
    }
  }



  Future<void> _printPdf(
    PrescriptionProvider prescriptionProvider,
    PrescriptionHistoryProvider historyProvider,
    ClinicProvider clinic,
    String paperType,
    String prescriptionId,
  ) async {
    final l10n = context.read<L10nProvider>();
    final isArabic = l10n.locale.languageCode == 'ar';
    
    final pdf = pw.Document();
    final theme = await PdfUtils.getPdfTheme();
    final format = paperType == 'A4' ? PdfPageFormat.a4 : PdfPageFormat.a5;
    
    final logoImage = clinic.logoPath != null && File(clinic.logoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.logoPath!).readAsBytesSync())
        : null;

    final headerLogo = clinic.headerLogoPath != null && File(clinic.headerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.headerLogoPath!).readAsBytesSync())
        : null;

    final footerLogo = clinic.footerLogoPath != null && File(clinic.footerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.footerLogoPath!).readAsBytesSync())
        : null;

    final user = context.read<PermissionProvider>().currentUser;
    final doctorHeaderImageId = user?.preferences['presc_header_image'];
    final doctorFooterImageId = user?.preferences['presc_footer_image'];

    pw.MemoryImage? doctorHeaderImage;
    if (doctorHeaderImageId != null) {
      try {
        final bytes = await _driveService.downloadFileBytes(doctorHeaderImageId);
        if (bytes != null) doctorHeaderImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error downloading doctor header image: $e');
      }
    }

    pw.MemoryImage? doctorFooterImage;
    if (doctorFooterImageId != null) {
      try {
        final bytes = await _driveService.downloadFileBytes(doctorFooterImageId);
        if (bytes != null) doctorFooterImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error downloading doctor footer image: $e');
      }
    }

    String _substitute(
    String text, {
    required PrescriptionProvider prescriptionProvider,
    required ClinicProvider clinic,
    required String doctor,
  }) {
    if (text.isEmpty) return '';
    
    final date = DateFormat('yyyy-MM-dd').format(DateTime.now());
    
    return text
        .replaceAll('{\$doctor_name}', doctor)
        .replaceAll('{\$patient_name}', prescriptionProvider.patientName)
        .replaceAll('{\$clinic_name}', clinic.name)
        .replaceAll('{\$date}', date);
  }

    pdf.addPage(
      pw.MultiPage( // Changed to MultiPage for better content handling
        pageFormat: format,
        margin: const pw.EdgeInsets.all(20), // Standard margin for content
        theme: theme,
        // Always ltr: PdfUtils.reshape() already reverses Arabic runs itself for an ltr
        // container (see its doc comment) — pairing that with an rtl page direction here
        // double-reverses the text, which is what made Arabic PDFs render backwards.
        textDirection: pw.TextDirection.ltr,
        header: (pw.Context context) => PdfUtils.buildHeader(
          clinicName: clinic.name,
          clinicAddress: clinic.address,
          clinicPhone: clinic.phone,
          logo: doctorHeaderImage ?? headerLogo,
          isArabic: isArabic,
          barcodeData: 'AZO:PRESC:$prescriptionId',
          headerText: _substitute(
            user?.preferences['presc_header_text'] ?? '',
            prescriptionProvider: prescriptionProvider,
            clinic: clinic,
            doctor: user?.username ?? '',
          ),
        ),
        footer: (pw.Context context) => PdfUtils.buildFooter(
          pageNumber: context.pageNumber,
          totalPages: context.pagesCount,
          isArabic: isArabic,
          footerImage: doctorFooterImage ?? footerLogo,
          footerText: _substitute(
            user?.preferences['presc_footer_text'] ?? '',
            prescriptionProvider: prescriptionProvider,
            clinic: clinic,
            doctor: user?.username ?? '',
          ),
        ),
        build: (pw.Context context) {
          final userPrefStyle = user?.preferences['presc_style'] ?? clinic.prescriptionTemplate;

          List<pw.Widget> mainContent;
          switch (userPrefStyle) {
            case 'Modern': 
              mainContent = _buildModernPdfContent(prescriptionProvider, clinic, logoImage, isArabic, paperType, prescriptionId); 
              break;
            case 'Minimal': 
              mainContent = _buildMinimalPdfContent(prescriptionProvider, clinic, logoImage, isArabic, paperType, prescriptionId); 
              break;
            default: 
              mainContent = _buildStandardPdfContent(prescriptionProvider, clinic, logoImage, isArabic, paperType, prescriptionId); 
              break;
          }

          return mainContent;
        },
      ),
    );

    try {
      _saveToHistory(prescriptionProvider, historyProvider, prescriptionId);
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => pdf.save(),
        name: 'Prescription_${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      debugPrint('Error printing PDF: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error printing PDF: $e')),
        );
      }
    }
  }

  List<pw.Widget> _buildStandardPdfContent(PrescriptionProvider p, ClinicProvider c, pw.MemoryImage? logo, bool isArabic, String paperType, String id) {
    return [
      _buildPrescriptionBanner(p, isArabic, id),
      pw.SizedBox(height: 20),
      _buildMedicationsTable(p, isArabic, paperType),
      if (p.notes.isNotEmpty) ...[
          pw.SizedBox(height: 20),
          pw.Text(isArabic ? PdfUtils.reshape('ملاحظات:') : 'Notes:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
          pw.Text(PdfUtils.reshape(p.notes, reverse: isArabic), style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic)),
      ],
      pw.Spacer(),
      pw.Align(
        alignment: isArabic ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
        child: pw.Text(isArabic ? PdfUtils.reshape('توقيع الطبيب: ________________') : 'Doctor Signature: ________________', style: const pw.TextStyle(fontSize: 10)),
      ),
    ];
  }

  List<pw.Widget> _buildModernPdfContent(PrescriptionProvider p, ClinicProvider c, pw.MemoryImage? logo, bool isArabic, String paperType, String id) {
    return [
      _buildPrescriptionBanner(p, isArabic, id),
      pw.SizedBox(height: 20),
      _buildMedicationsTable(p, isArabic, paperType),
      if (p.notes.isNotEmpty) ...[
          pw.SizedBox(height: 20),
          pw.Text(isArabic ? PdfUtils.reshape('ملاحظات:') : 'Notes:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
          pw.Text(PdfUtils.reshape(p.notes, reverse: isArabic), style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic)),
      ],
      pw.Spacer(),
      pw.Align(
        alignment: isArabic ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
        child: pw.Text(isArabic ? PdfUtils.reshape('توقيع الطبيب: ________________') : 'Doctor Signature: ________________', style: const pw.TextStyle(fontSize: 10)),
      ),
    ];
  }

  pw.Widget _buildPrescriptionBanner(PrescriptionProvider p, bool isArabic, String id) {
    final accentColor = PdfColors.blue900;
    return pw.Container(
      color: accentColor,
      padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                PdfUtils.reshape(isArabic ? 'وصفة طبية' : 'PRESCRIPTION', reverse: isArabic), 
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.white)
              ),
              pw.Text(
                PdfUtils.reshape('ID: ${PdfUtils.safeGetEnd(id, 8)}', reverse: isArabic), 
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.blue100)
              ),
            ]
          ),
          pw.Column(
            crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.start : pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                PdfUtils.reshape(isArabic ? 'المريض: ${p.patientName.toUpperCase()}' : 'PATIENT: ${p.patientName.toUpperCase()}', reverse: isArabic), 
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 13)
              ),
              pw.Text(
                '${p.age} / ${p.sex} | ${DateFormat('dd MMM yyyy').format(DateTime.now()).toUpperCase()}', 
                style: const pw.TextStyle(color: PdfColors.blue100, fontSize: 10)
              ),
            ]
          ),
        ],
      ),
    );
  }

  pw.Widget _buildMedicationsTable(PrescriptionProvider p, bool isArabic, String paperType) {
    final accentColor = PdfColors.blue900;
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.blue100, width: 0.5),
      columnWidths: {
        0: const pw.FixedColumnWidth(30),
        1: const pw.FlexColumnWidth(),
      },
      children: [
        // Header
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.blue50),
          children: [
            _pCell('#', isHeader: true, isArabic: isArabic),
            _pCell(isArabic ? 'الدواء والإرشادات' : 'Medication & Instructions', isHeader: true, isArabic: isArabic),
          ]
        ),
        // Rows
        ...p.selectedDrugs.asMap().entries.map((entry) {
          final idx = entry.key;
          final d = entry.value;
          return pw.TableRow(
            decoration: pw.BoxDecoration(
              color: idx % 2 == 0 ? PdfColors.white : PdfColors.blue50,
            ),
            children: [
              _pCell('${idx + 1}', isArabic: isArabic),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: pw.Column(
                  crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(PdfUtils.reshape(d.name, reverse: isArabic), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    pw.Text(PdfUtils.reshape(d.instructions, reverse: isArabic), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
                  ],
                ),
              ),
            ]
          );
        }).toList()
      ]
    );
  }

  pw.Widget _pCell(String text, {bool isHeader = false, bool isBold = false, bool isArabic = false}) {
    final accentColor = PdfColors.blue900;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontWeight: (isHeader || isBold) ? pw.FontWeight.bold : pw.FontWeight.normal,
          fontSize: isHeader ? 11 : 10,
          color: isHeader ? accentColor : (isBold ? PdfColors.black : PdfColors.grey900),
        ),
        textAlign: isArabic ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
  }

  List<pw.Widget> _buildMinimalPdfContent(PrescriptionProvider p, ClinicProvider c, pw.MemoryImage? logo, bool isArabic, String paperType, String id) {
    return [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(PdfUtils.reshape(c.name, reverse: isArabic), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Text('ID: $id', style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
          ],
        ),
        pw.Text(DateFormat('yyyy-MM-dd').format(DateTime.now()), style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 15),
        pw.Text(PdfUtils.reshape(isArabic ? 'إلى: ${p.patientName} (${p.age} / ${p.sex})' : 'To: ${p.patientName} (${p.age} / ${p.sex})', reverse: isArabic), style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 15),
        pw.Divider(),
        pw.Container(
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
          padding: const pw.EdgeInsets.all(5),
          child: pw.Column(
            children: p.selectedDrugs.map((d) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Column(
                crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    children: [
                      pw.Bullet(),
                      pw.SizedBox(width: 5),
                      pw.Text(PdfUtils.reshape(d.name, reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
                    ],
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(left: 15),
                    child: pw.Text(PdfUtils.reshape(d.instructions, reverse: isArabic), style: const pw.TextStyle(fontSize: 9)),
                  ),
                ],
              ),
            )).toList(),
          ),
        ),
        pw.Divider(),
        if (p.notes.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text(PdfUtils.reshape(p.notes, reverse: isArabic), style: const pw.TextStyle(fontSize: 9)),
        ],
    ];
  }

  pw.Widget _buildPdfHeader(ClinicProvider clinic, pw.MemoryImage? logo, bool isArabic) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        if (logo != null) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 10), child: pw.Image(logo, width: 70, height: 70)),
        pw.Text(PdfUtils.reshape(clinic.name, reverse: isArabic), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
        pw.Text(PdfUtils.reshape(clinic.address, reverse: isArabic), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
        pw.Text(PdfUtils.reshape('Phone: ${clinic.phone}  |  Email: ${clinic.email}', reverse: isArabic), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
        pw.SizedBox(height: 5),
        pw.Divider(thickness: 1.5, color: PdfColors.blue900),
        pw.SizedBox(height: 10),
      ],
    );
  }

  pw.Widget _buildPdfFooter(ClinicProvider clinic, pw.MemoryImage? footer, bool isArabic, String paperType, pw.Context context) {
    return pw.Column(
      children: [
        pw.Divider(thickness: 0.5, color: PdfColors.grey400),
        if (footer != null)
           pw.Container(
             height: 50,
             width: double.infinity,
             alignment: pw.Alignment.center,
             child: pw.Image(footer, fit: pw.BoxFit.contain),
           ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
             pw.Row(
              children: [
                if (clinic.facebook.isNotEmpty) _socialIcon(clinic.facebook, isArabic),
                if (clinic.instagram.isNotEmpty) _socialIcon(clinic.instagram, isArabic),
              ]
            ),
            pw.Text('Page ${context.pageNumber} of ${context.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
            pw.Text(DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          ],
        )
      ],
    );
  }

  pw.Widget _socialIcon(String data, bool isArabic) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10),
      child: pw.Text(data, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
    );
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
