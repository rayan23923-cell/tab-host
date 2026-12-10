import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/laboratory_provider.dart';
import '../../providers/permission_provider.dart';
import '../../providers/l10n_provider.dart';
import '../../providers/patient_provider.dart';
import '../../models/lab_test.dart';
import '../../models/patient.dart';
import '../../models/lab_request.dart';

// Actually UserRole is usually in user.dart or permission_provider. Checking imports from LaboratoryScreen...
 

class LabTestsManagementTab extends StatefulWidget {
  const LabTestsManagementTab({super.key});

  @override
  State<LabTestsManagementTab> createState() => _LabTestsManagementTabState();
}

class _LabTestsManagementTabState extends State<LabTestsManagementTab> with AutomaticKeepAliveClientMixin {
  String? _expandedDept;
  String? _editingTestId;
  final Map<String, TextEditingController> _inlineControllers = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _disposeInlineControllers();
    super.dispose();
  }

  void _disposeInlineControllers() {
    for (var c in _inlineControllers.values) {
      c.dispose();
    }
    _inlineControllers.clear();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Consumer<LaboratoryProvider>(
      builder: (context, provider, child) {
        if (provider.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        final grouped = provider.getTestsByDepartment();
        final permissions = context.watch<PermissionProvider>();
        final l10n = Provider.of<L10nProvider>(context);
        final canEdit = permissions.canAccess('laboratory_edit') || permissions.currentUser?.defaultRole == UserRole.admin;
        final canCreate = permissions.canAccess('laboratory_create') || permissions.currentUser?.defaultRole == UserRole.admin;

        return Scaffold(
          body: Column(
            children: [
              // Filters Header
              Container(
              padding: const EdgeInsets.all(16),
              color: Theme.of(context).cardColor,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        labelText: l10n.translate('search_test_name'),
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) => provider.setSearchQuery(val),
                    ),
                  ),
                  const SizedBox(width: 16),
                  DropdownButton<String>(
                    value: provider.selectedSex,
                    underline: Container(),
                    items: [
                       DropdownMenuItem(value: 'All', child: Text(l10n.translate('desc_all'))),
                       DropdownMenuItem(value: 'Male', child: Text(l10n.translate('desc_male'))),
                       DropdownMenuItem(value: 'Female', child: Text(l10n.translate('desc_female'))),
                    ],
                    onChanged: (val) => provider.setSex(val!),
                  ),
                ],
              ),
            ),
            
            // Collapsible List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: grouped.entries.map((entry) {
                   return _buildDepartmentSection(entry.key, entry.value, canEdit, provider, l10n);
                }).toList(),
              ),
            ),
          ],
          ),
          floatingActionButton: (canCreate && permissions.canModifyData) ? FloatingActionButton(
             onPressed: () => _showAddDialog(context),
             child: const Icon(Icons.add),
             heroTag: 'add_test', // Unique tag to avoid conflicts
          ) : null,
        );
      },
    );
  }

  Widget _buildDepartmentSection(String dept, List<LabTest> tests, bool canEdit, LaboratoryProvider provider, L10nProvider l10n) {
    final permissions = context.read<PermissionProvider>();
    final canModify = permissions.canModifyData;
    
    // Accordion Logic: Force rebuild with Key when expanded state changes to enforce single-expand
    final isExpanded = _expandedDept == dept;
    
    // Check for categories
    final categories = tests.map((t) => t.category).where((c) => c.isNotEmpty).toSet();
    final hasDistincCategories = categories.length > 1;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: ExpansionTile(
        key: Key('$dept$isExpanded'), // Rebuilds when state changes, forcing initiallyExpanded to take effect
        initiallyExpanded: isExpanded,
        onExpansionChanged: (val) {
          if (val) {
            setState(() => _expandedDept = dept);
          } else if (_expandedDept == dept) {
            setState(() => _expandedDept = null);
          }
        },
        title: Row(
          children: [
            Text(
              dept, 
              style: TextStyle(
                fontWeight: FontWeight.bold, 
                fontSize: 18,
                color: _getDeptColor(dept),
              )
            ),
            const Spacer(),
            if (canEdit && canModify) ...[
              IconButton(
                icon: const Icon(Icons.edit, size: 16, color: Colors.grey),
                tooltip: l10n.translate('rename_dept_tooltip'),
                onPressed: () => _showRenameDepartmentDialog(context, dept, provider),
              ),
            ]
          ],
        ),
        children: [
          if (hasDistincCategories)
             ...categories.map((cat) {
               final catTests = tests.where((t) => t.category == cat).toList();
               return Column(
                 crossAxisAlignment: CrossAxisAlignment.start,
                 children: [
                   Container(
                     width: double.infinity,
                     padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                     color: Colors.grey.shade100,
                     child: Text(cat, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo.shade700)),
                   ),
                   LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 800) {
                        return Column(
                          children: catTests.map((t) => _buildMobileTile(t, canEdit, provider)).toList(),
                        );
                      } else {
                        return _buildDesktopTable(catTests, canEdit, provider);
                      }
                    },
                   ),
                 ]
               );
             }).toList()
          else
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 800) {
                   return Column(
                     children: tests.map((t) => _buildMobileTile(t, canEdit, provider)).toList(),
                   );
                } else {
                   return _buildDesktopTable(tests, canEdit, provider);
                }
              },
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopTable(List<LabTest> tests, bool canEdit, LaboratoryProvider provider) {
    final permissions = context.read<PermissionProvider>();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowColor: WidgetStateProperty.all(Colors.grey.shade100),
        columns: [
          DataColumn(label: Text(Provider.of<L10nProvider>(context).translate('test_name_header_full'))),
          DataColumn(label: Text(Provider.of<L10nProvider>(context).translate('sample_header'))),
          DataColumn(label: Text(Provider.of<L10nProvider>(context).translate('input_header'))),
          DataColumn(label: Text(Provider.of<L10nProvider>(context).translate('unit_header'))),
          DataColumn(label: Text(Provider.of<L10nProvider>(context).translate('normal_range_header_full'))),
          DataColumn(label: Text(Provider.of<L10nProvider>(context).translate('actions_header'))),
        ],
        rows: tests.map((test) {
           final isEditing = _editingTestId == test.id;
           return DataRow(
             color: WidgetStateProperty.resolveWith<Color?>((states) {
               if (isEditing) return Colors.blue.withOpacity(0.1);
               return null;
             }),
             cells: [
               DataCell(isEditing ? _buildInlineField(test.id, 'name') : Text(test.name, style: const TextStyle(fontWeight: FontWeight.bold))),
               DataCell(isEditing ? _buildInlineField(test.id, 'sample') : Text(test.sampleType)),
               DataCell(Text('${test.inputType}${test.options != null && test.options!.isNotEmpty ? " (${test.options!.length})" : ""}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
               DataCell(isEditing ? _buildInlineField(test.id, 'unit') : Text(test.unit)),
               DataCell(isEditing 
                 ? _buildInlineField(test.id, 'range') 
                 : Column(
                     crossAxisAlignment: CrossAxisAlignment.start,
                     mainAxisAlignment: MainAxisAlignment.center,
                     children: [
                       Text(test.normalRange),
                       if (test.normalRangeMale != null) Text('${Provider.of<L10nProvider>(context).translate("male_short")} ${test.normalRangeMale}', style: const TextStyle(fontSize: 10, color: Colors.grey)),
                       if (test.normalRangeFemale != null) Text('${Provider.of<L10nProvider>(context).translate("female_short")} ${test.normalRangeFemale}', style: const TextStyle(fontSize: 10, color: Colors.grey)),
                       if (test.panicLow != null || test.panicHigh != null) Text('${Provider.of<L10nProvider>(context).translate("panic_short")} <${test.panicLow}|>${test.panicHigh}', style: const TextStyle(fontSize: 10, color: Colors.red)),
                     ],
                   )
               ),
               DataCell(
                 Row(
                   mainAxisSize: MainAxisSize.min,
                   children: [
                     if (isEditing)
                       IconButton(
                         icon: const Icon(Icons.save, color: Colors.green),
                         onPressed: () => _saveInlineEdit(provider, test),
                       )
                      else if (canEdit && permissions.canModifyData)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.shopping_cart_outlined, size: 18, color: Colors.indigo),
                              onPressed: () => _selectPatientAndCreateLabOrder(context, test, provider),
                              tooltip: Provider.of<L10nProvider>(context).translate('order_btn') ?? 'Order',
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit, size: 18),
                              onPressed: () => _showAddDialog(context, test),
                            ),
                          ],
                        ),
                       
                     if (isEditing)
                        IconButton(
                         icon: const Icon(Icons.cancel, color: Colors.red),
                         onPressed: () => setState(() { _editingTestId = null; _disposeInlineControllers(); }),
                        )
                      else if (canEdit && permissions.canModifyData)
                        IconButton(
                          icon: const Icon(Icons.delete, size: 18, color: Colors.red),
                          onPressed: () => _confirmDelete(context, test),
                        ),
                   ],
                 ),
               ),
             ],
           );
        }).toList(),
      ),
    );
  }

  Widget _buildInlineField(String id, String fieldName) {
    final key = '${id}_$fieldName';
    return SizedBox(
      width: 100,
      child: TextField(
        controller: _inlineControllers[key],
        style: const TextStyle(fontSize: 13),
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.all(4),
          border: UnderlineInputBorder(),
        ),
      ),
    );
  }

  void _startInlineEdit(LabTest test) {
    setState(() {
      _editingTestId = test.id;
      _disposeInlineControllers(); 
      _inlineControllers['${test.id}_name'] = TextEditingController(text: test.name);
      _inlineControllers['${test.id}_sample'] = TextEditingController(text: test.sampleType);
      _inlineControllers['${test.id}_unit'] = TextEditingController(text: test.unit);
      _inlineControllers['${test.id}_range'] = TextEditingController(text: test.normalRange);
      _inlineControllers['${test.id}_reagent'] = TextEditingController(text: test.reagentType);
    });
  }

  void _saveInlineEdit(LaboratoryProvider provider, LabTest original) {
    final id = original.id;
    final newName = _inlineControllers['${id}_name']?.text ?? original.name;
    final newSample = _inlineControllers['${id}_sample']?.text ?? original.sampleType;
    final newUnit = _inlineControllers['${id}_unit']?.text ?? original.unit;
    final newRange = _inlineControllers['${id}_range']?.text ?? original.normalRange;
    final newReagent = _inlineControllers['${id}_reagent']?.text;

    final updated = LabTest(
      id: original.id,
      name: newName,
      department: original.department, 
      category: original.category,
      sampleType: newSample,
      unit: newUnit,
      normalRange: newRange,
      normalRangeMale: original.normalRangeMale,
      normalRangeFemale: original.normalRangeFemale,
      panicLow: original.panicLow,
      panicHigh: original.panicHigh,
      reagentType: newReagent,
      notes: original.notes,
      formula: original.formula,
      inputType: original.inputType,
      options: original.options,
      defaultValue: original.defaultValue,
      abnormalFindings: original.abnormalFindings,
    );

    provider.updateTest(updated);
    setState(() {
      _editingTestId = null;
      _disposeInlineControllers();
    });
  }

  Widget _buildMobileTile(LabTest test, bool canEdit, LaboratoryProvider provider) {
    return ListTile(
      title: Text(test.name, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Column(
         crossAxisAlignment: CrossAxisAlignment.start,
         children: [
           Text('${Provider.of<L10nProvider>(context).translate("range_label")} ${test.normalRange} ${test.unit}'),
           Text('${Provider.of<L10nProvider>(context).translate("type_label")} ${Provider.of<L10nProvider>(context).translate("input_type_${test.inputType}")}${test.options != null ? " (${test.options!.length} ${Provider.of<L10nProvider>(context).translate("opts_suffix")})" : ""}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
           if (test.panicLow != null || test.panicHigh != null)
             Text('${Provider.of<L10nProvider>(context).translate("panic_short")} <${test.panicLow} | >${test.panicHigh}', style: const TextStyle(color: Colors.red, fontSize: 12)),
         ],
      ),
      trailing: (canEdit && context.read<PermissionProvider>().canModifyData) ? Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.shopping_cart_outlined, size: 20, color: Colors.indigo),
            onPressed: () => _selectPatientAndCreateLabOrder(context, test, provider),
          ),
          IconButton(
            icon: const Icon(Icons.edit, size: 20),
            onPressed: () => _showAddDialog(context, test),
          ),
        ],
      ) : null,
      dense: true,
    );
  }

  void _showAddDialog(BuildContext context, [LabTest? test]) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final nameCtrl = TextEditingController(text: test?.name ?? '');
    final deptCtrl = TextEditingController(text: test?.department ?? '');
    final categoryCtrl = TextEditingController(text: test?.category ?? '');
    final sampleCtrl = TextEditingController(text: test?.sampleType ?? '');
    final unitCtrl = TextEditingController(text: test?.unit ?? '');
    final rangeCtrl = TextEditingController(text: test?.normalRange ?? '');
    final rangeMCtrl = TextEditingController(text: test?.normalRangeMale ?? '');
    final rangeFCtrl = TextEditingController(text: test?.normalRangeFemale ?? '');
    final panicLCtrl = TextEditingController(text: test?.panicLow ?? '');
    final panicHCtrl = TextEditingController(text: test?.panicHigh ?? '');
    final reagentCtrl = TextEditingController(text: test?.reagentType ?? '');
    final notesCtrl = TextEditingController(text: test?.notes ?? '');
    
    String inputType = test?.inputType ?? 'text';
    
    final List<TextEditingController> optionControllers = (test?.options ?? []).map((e) => TextEditingController(text: e)).toList();
    if (optionControllers.isEmpty && (inputType == 'dropdown' || inputType == 'range_select' || inputType == 'multi_select')) {
      optionControllers.add(TextEditingController());
    }

    final List<MapEntry<TextEditingController, TextEditingController>> findingControllers = 
        (test?.abnormalFindings?.entries ?? []).map((e) => MapEntry(
          TextEditingController(text: e.key),
          TextEditingController(text: e.value),
        )).toList();
    
    final defaultValCtrl = TextEditingController(text: test?.defaultValue ?? '');

    final key = GlobalKey<FormState>();
    final departments = context.read<LaboratoryProvider>().departments.where((d) => d != 'All').toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 800),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    test != null ? l10n.translate('edit_test_title') : l10n.translate('add_test_title'), 
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 24),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Form(
                        key: key,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextFormField(
                              controller: nameCtrl,
                              decoration: InputDecoration(labelText: l10n.translate('test_name_required'), border: const OutlineInputBorder()),
                              validator: (val) => val == null || val.isEmpty ? l10n.translate('required_field') : null,
                            ),
                            const SizedBox(height: 16),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                return Autocomplete<String>(
                                  optionsBuilder: (TextEditingValue textEditingValue) {
                                    if (textEditingValue.text == '') return departments;
                                    return departments.where((String option) => option.toLowerCase().contains(textEditingValue.text.toLowerCase()));
                                  },
                                  initialValue: TextEditingValue(text: deptCtrl.text),
                                  onSelected: (String selection) => deptCtrl.text = selection,
                                  fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
                                    if (deptCtrl.text.isNotEmpty && textEditingController.text.isEmpty) textEditingController.text = deptCtrl.text;
                                    textEditingController.addListener(() => deptCtrl.text = textEditingController.text);
                                    return TextFormField(
                                      controller: textEditingController,
                                      focusNode: focusNode,
                                      decoration: InputDecoration(
                                         labelText: l10n.translate('dept_label_required'),
                                         hintText: l10n.translate('search_create_new'),
                                         suffixIcon: const Icon(Icons.arrow_drop_down),
                                         border: const OutlineInputBorder(),
                                      ),
                                      validator: (val) => val == null || val.isEmpty ? l10n.translate('required_field') : null,
                                    );
                                  },
                                );
                              }
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: categoryCtrl,
                              decoration: InputDecoration(labelText: l10n.translate('category_subsection'), border: const OutlineInputBorder(), hintText: l10n.translate('eg_physical_exam')),
                            ),
                            const SizedBox(height: 16),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isSmall = constraints.maxWidth < 400;
                                final sField = TextFormField(controller: sampleCtrl, decoration: InputDecoration(labelText: l10n.translate('sample_header'), border: const OutlineInputBorder(), isDense: true));
                                final uField = TextFormField(controller: unitCtrl, decoration: InputDecoration(labelText: l10n.translate('unit_header'), border: const OutlineInputBorder(), isDense: true));
                                return isSmall ? Column(
                                  children: [
                                    sField,
                                    const SizedBox(height: 16),
                                    uField,
                                  ],
                                ) : Row(
                                  children: [
                                    Expanded(child: sField),
                                    const SizedBox(width: 16),
                                    Expanded(child: uField),
                                  ],
                                );
                              }
                            ),
                            const SizedBox(height: 16),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isSmall = constraints.maxWidth < 400;
                                final inputDropdown = DropdownButtonFormField<String>(
                                  value: inputType,
                                  isExpanded: true,
                                  decoration: InputDecoration(labelText: l10n.translate('input_type_label'), border: const OutlineInputBorder(), isDense: true),
                                  items: [
                                    DropdownMenuItem(value: 'text', child: Text(l10n.translate('input_type_text'))),
                                    DropdownMenuItem(value: 'number', child: Text(l10n.translate('input_type_number'))),
                                    DropdownMenuItem(value: 'dropdown', child: Text(l10n.translate('input_type_dropdown'))),
                                    DropdownMenuItem(value: 'range_select', child: Text(l10n.translate('input_type_range'))),
                                    DropdownMenuItem(value: 'multi_select', child: Text(l10n.translate('input_type_multi'))),
                                    DropdownMenuItem(value: 'segment_select', child: Text(l10n.translate('input_type_segmented'))),
                                  ],
                                  onChanged: (val) => setState(() {
                                     inputType = val!;
                                     if ((inputType == 'dropdown' || inputType == 'range_select' || inputType == 'multi_select' || inputType == 'segment_select') && optionControllers.isEmpty) {
                                        optionControllers.add(TextEditingController());
                                     }
                                  }),
                                );
                                final defaultField = TextFormField(controller: defaultValCtrl, decoration: InputDecoration(labelText: l10n.translate('default_value_label'), border: const OutlineInputBorder(), isDense: true));
                                return isSmall ? Column(
                                  children: [
                                    inputDropdown,
                                    const SizedBox(height: 16),
                                    defaultField,
                                  ],
                                ) : Row(
                                  children: [
                                    Expanded(child: inputDropdown),
                                    const SizedBox(width: 16),
                                    Expanded(child: defaultField),
                                  ],
                                );
                              }
                            ),
                            if (inputType == 'dropdown' || inputType == 'range_select' || inputType == 'multi_select' || inputType == 'segment_select') ...[
                              const SizedBox(height: 16),
                              Align(alignment: Alignment.centerLeft, child: Text(l10n.translate('options_label'), style: const TextStyle(fontWeight: FontWeight.bold))),
                              const SizedBox(height: 8),
                              ...optionControllers.asMap().entries.map((entry) {
                                int idx = entry.key;
                                TextEditingController c = entry.value;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: TextFormField(
                                          controller: c,
                                          decoration: InputDecoration(
                                            labelText: l10n.translate('option_n').replaceFirst('{n}', '${idx + 1}'),
                                            border: const OutlineInputBorder(),
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        onPressed: () => setState(() => optionControllers.removeAt(idx)),
                                        tooltip: 'Remove',
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.add),
                                  label: Text(l10n.translate('add_option_btn')),
                                  onPressed: () => setState(() => optionControllers.add(TextEditingController())),
                                ),
                              ),
                            ],
                            const Divider(height: 32),
                            Align(alignment: Alignment.centerLeft, child: Text(l10n.translate('interpretation_findings'), style: const TextStyle(fontWeight: FontWeight.bold))),
                            Text(l10n.translate('findings_desc'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                            const SizedBox(height: 8),
                            ...findingControllers.asMap().entries.map((entry) {
                               int idx = entry.key;
                               var pair = entry.value;
                               return Padding(
                                 padding: const EdgeInsets.only(bottom: 8),
                                 child: LayoutBuilder(
                                   builder: (context, constraints) {
                                     final isSmall = constraints.maxWidth < 450;
                                     final kField = TextFormField(controller: pair.key, decoration: InputDecoration(labelText: l10n.translate('value_label'), border: const OutlineInputBorder(), isDense: true, hintText: l10n.translate('lab_result_hint_red')));
                                     final vField = TextFormField(controller: pair.value, decoration: InputDecoration(labelText: l10n.translate('alert_label'), border: const OutlineInputBorder(), isDense: true, hintText: l10n.translate('lab_result_hint_infection')));
                                     
                                     if (isSmall) {
                                       return Column(
                                         children: [
                                           Row(
                                             children: [
                                               Expanded(child: kField),
                                               const SizedBox(width: 4),
                                               IconButton(
                                                 icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                                 onPressed: () => setState(() => findingControllers.removeAt(idx)),
                                               ),
                                             ],
                                           ),
                                           const SizedBox(height: 8),
                                           vField,
                                           const SizedBox(height: 8),
                                         ],
                                       );
                                     }
                                     return Row(
                                       children: [
                                         Expanded(flex: 1, child: kField),
                                         const SizedBox(width: 8),
                                         Expanded(flex: 2, child: vField),
                                         const SizedBox(width: 4),
                                         IconButton(
                                           icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                           onPressed: () => setState(() => findingControllers.removeAt(idx)),
                                         ),
                                       ],
                                     );
                                   }
                                 ),
                               );
                            }).toList(),
                            Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.add_alert_outlined),
                                  label: Text(l10n.translate('add_finding_btn')),
                                  onPressed: () => setState(() => findingControllers.add(MapEntry(TextEditingController(), TextEditingController()))),
                                ),
                            ),
                            const Divider(height: 32),
                            Text(l10n.translate('reference_ranges_title'), style: const TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                             TextFormField(controller: rangeCtrl, decoration: InputDecoration(labelText: l10n.translate('general_range_label'), border: const OutlineInputBorder())),
                             const SizedBox(height: 16),
                             LayoutBuilder(
                               builder: (context, constraints) {
                                 final isSmall = constraints.maxWidth < 400;
                                 final mField = TextFormField(controller: rangeMCtrl, decoration: InputDecoration(labelText: l10n.translate('male_range_label'), border: const OutlineInputBorder(), isDense: true));
                                 final fField = TextFormField(controller: rangeFCtrl, decoration: InputDecoration(labelText: l10n.translate('female_range_label'), border: const OutlineInputBorder(), isDense: true));
                                 return isSmall ? Column(
                                   children: [
                                     mField,
                                     const SizedBox(height: 16),
                                     fField,
                                   ],
                                 ) : Row(
                                   children: [
                                     Expanded(child: mField),
                                     const SizedBox(width: 16),
                                     Expanded(child: fField),
                                   ],
                                 );
                               }
                             ),
                            const SizedBox(height: 16),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isSmall = constraints.maxWidth < 400;
                                final lField = TextFormField(controller: panicLCtrl, decoration: InputDecoration(labelText: l10n.translate('panic_low_label'), border: const OutlineInputBorder(), isDense: true));
                                final hField = TextFormField(controller: panicHCtrl, decoration: InputDecoration(labelText: l10n.translate('panic_high_label'), border: const OutlineInputBorder(), isDense: true));
                                return isSmall ? Column(
                                  children: [
                                    lField,
                                    const SizedBox(height: 16),
                                    hField,
                                  ],
                                ) : Row(
                                  children: [
                                    Expanded(child: lField),
                                    const SizedBox(width: 16),
                                    Expanded(child: hField),
                                  ],
                                );
                              }
                            ),
                            const Divider(height: 32),
                            TextFormField(controller: reagentCtrl, decoration: InputDecoration(labelText: l10n.translate('reagent_label'), border: const OutlineInputBorder())),
                            const SizedBox(height: 16),
                            TextFormField(controller: notesCtrl, decoration: InputDecoration(labelText: l10n.translate('notes'), border: const OutlineInputBorder()), maxLines: 2),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
                      const SizedBox(width: 16),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16)),
                        onPressed: context.read<PermissionProvider>().canModifyData ? () {
                          if (key.currentState!.validate()) {
                            final findingsMap = <String, String>{};
                            for (var pair in findingControllers) {
                              if (pair.key.text.isNotEmpty && pair.value.text.isNotEmpty) {
                                findingsMap[pair.key.text] = pair.value.text;
                              }
                            }

                            final newTest = LabTest(
                              id: test?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                              name: nameCtrl.text,
                              department: deptCtrl.text,
                              category: categoryCtrl.text,
                              sampleType: sampleCtrl.text,
                              unit: unitCtrl.text,
                              normalRange: rangeCtrl.text,
                              normalRangeMale: rangeMCtrl.text.isEmpty ? null : rangeMCtrl.text,
                              normalRangeFemale: rangeFCtrl.text.isEmpty ? null : rangeFCtrl.text,
                              panicLow: panicLCtrl.text.isEmpty ? null : panicLCtrl.text,
                              panicHigh: panicHCtrl.text.isEmpty ? null : panicHCtrl.text,
                              reagentType: reagentCtrl.text.isEmpty ? null : reagentCtrl.text,
                              notes: notesCtrl.text.isEmpty ? null : notesCtrl.text,
                              inputType: inputType,
                              defaultValue: defaultValCtrl.text.isEmpty ? null : defaultValCtrl.text,
                              options: optionControllers.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList(),
                              abnormalFindings: findingsMap,
                            );

                            if (test != null) {
                              context.read<LaboratoryProvider>().updateTest(newTest);
                            } else {
                              context.read<LaboratoryProvider>().addTest(newTest);
                            }
                            Navigator.pop(ctx);
                          }
                        } : null,
                        child: Text(l10n.translate('save_test_btn')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }
      ),
    ).then((_) {
       for (var c in optionControllers) {
         c.dispose();
       }
       for (var p in findingControllers) {
         p.key.dispose();
         p.value.dispose();
       }
    });
  }

  void _showRenameDepartmentDialog(BuildContext context, String currentName, LaboratoryProvider provider) {
    final controller = TextEditingController(text: currentName);
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('rename_dept_title')),
        content: TextField(
           controller: controller,
           decoration: InputDecoration(labelText: l10n.translate('new_dept_name_label')),
           autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (controller.text.isNotEmpty && controller.text != currentName) {
                 provider.renameDepartment(currentName, controller.text);
                 Navigator.pop(ctx);
              }
            } : null,
            child: Text(l10n.translate('rename_btn')),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteDepartment(BuildContext context, String deptName, LaboratoryProvider provider) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('delete_dept_title')),
        content: Text(l10n.translate('delete_dept_content').replaceFirst('{dept}', deptName)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          TextButton(
           onPressed: context.read<PermissionProvider>().canModifyData ? () {
               provider.deleteDepartment(deptName);
               Navigator.pop(ctx);
             } : null, 
             child: Text(l10n.translate('delete_all_btn'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, LabTest test) async {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('confirm_delete_title')),
        content: Text(l10n.translate('delete_test_confirm').replaceFirst('{test}', test.name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.translate('cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (sure == true && context.mounted) {
      context.read<LaboratoryProvider>().deleteTest(test.id);
    }
  }

  Color _getDeptColor(String dept) {
    if (dept.toLowerCase().contains('hemat')) return Colors.red.shade700;
    if (dept.toLowerCase().contains('chem')) return Colors.blue.shade700;
    if (dept.toLowerCase().contains('horm')) return Colors.purple.shade700;
    return Colors.teal.shade700;
  }

  Future<void> _selectPatientAndCreateLabOrder(BuildContext context, LabTest test, LaboratoryProvider provider) async {
    final l10n = context.read<L10nProvider>();
    final patientProvider = context.read<PatientProvider>();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('xr_select_patient') ?? 'Select Patient'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_search, color: Colors.indigo),
              title: Text(l10n.translate('xr_registered_patient') ?? 'Registered Patient'),
              onTap: () async {
                Navigator.pop(context);
                final Patient? selected = await showSearch<Patient?>(
                  context: context,
                  delegate: _PatientSearchDelegate(patientProvider, l10n),
                );
                if (selected != null) {
                  _executeLabOrder(context, test, selected.id, selected.name);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt_1, color: Colors.orange),
              title: Text(l10n.translate('xr_external_patient') ?? 'External Patient'),
              onTap: () {
                Navigator.pop(context);
                _showExternalPatientDialog(context, test);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showExternalPatientDialog(BuildContext context, LabTest test) {
    final l10n = context.read<L10nProvider>();
    final TextEditingController nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('xr_external_patient_name') ?? 'External Patient Name'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            hintText: l10n.translate('xr_enter_name') ?? 'Enter full name...',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel') ?? 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameController.text.trim().isEmpty) return;
              Navigator.pop(context);
              _executeLabOrder(context, test, 'external', nameController.text.trim());
            },
            child: Text(l10n.translate('confirm') ?? 'Confirm'),
          ),
        ],
      ),
    );
  }

  void _executeLabOrder(BuildContext context, LabTest test, String patientId, String patientName) {
    final labProvider = context.read<LaboratoryProvider>();
    final permissionProvider = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();

    final request = LabRequest(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientId: patientId,
      patientName: patientName,
      testIds: [test.id],
      groupName: test.name,
      results: {},
      date: DateTime.now(),
      status: 'pending',
      requestedByDoctorId: permissionProvider.currentUser?.id,
      requestedByDoctorName: permissionProvider.currentUser?.username,
      totalPrice: 0.0, // Individual tests might not have prices in the model, or need to be handled
    );

    labProvider.addRequest(request);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.translate('lab_order_success') ?? 'Lab order created for $patientName'),
        backgroundColor: Colors.green,
      ),
    );
  }
}

class _PatientSearchDelegate extends SearchDelegate<Patient?> {
  final PatientProvider patientProvider;
  final L10nProvider l10n;

  _PatientSearchDelegate(this.patientProvider, this.l10n);

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () => query = '',
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildList();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildList();
  }

  Widget _buildList() {
    final results = patientProvider.patients
        .where((p) => p.name.toLowerCase().contains(query.toLowerCase()) || 
                     p.phone.contains(query))
        .toList();

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final patient = results[index];
        return ListTile(
          title: Text(patient.name),
          subtitle: Text(patient.phone),
          onTap: () => close(context, patient),
        );
      },
    );
  }
}
