import 'package:flutter/material.dart';
import '../models/lab_request.dart';
import '../models/lab_test.dart';
import '../providers/laboratory_provider.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';

class LabResultEntryDialog extends StatefulWidget {
  final LabRequest request;
  final LaboratoryProvider provider;

  const LabResultEntryDialog({
    super.key,
    required this.request,
    required this.provider,
  });

  @override
  State<LabResultEntryDialog> createState() => _LabResultEntryDialogState();
}

class _LabResultEntryDialogState extends State<LabResultEntryDialog> {
  final Map<String, dynamic> _results = {}; // dynamic to hold list for multi-select
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _sampleTypeController = TextEditingController();
  
  // Grouped tests
  late Map<String, List<LabTest>> _groupedTests;
  
  // Controllers for text fields to keep cursor position
  final Map<String, TextEditingController> _textControllers = {};

  final List<String> _sampleTypeKeys = [
    'sample_blood',
    'sample_urine',
    'sample_stool',
    'sample_swab',
    'sample_serum',
    'sample_biopsy',
    'sample_semen',
  ];

  @override
  void initState() {
    super.initState();
    _prepareTests();
    _notesController.text = widget.request.technicianNotes ?? '';
    // Defer translation to build or use key
    _sampleTypeController.text = widget.request.sampleType ?? 'Sample: Blood'; 
  }

  void _prepareTests() {
    // 1. Fetch LabTest objects for all IDs in the request
    final List<LabTest> tests = widget.request.testIds.map((tid) {
      return widget.provider.tests.firstWhere(
        (t) => t.id == tid,
        orElse: () => LabTest(id: tid, name: 'Unknown ($tid)', department: 'Unknown'),
      );
    }).toList();

    // 2. Initialize results with existing values or defaults
    for (var test in tests) {
      if (widget.request.results.containsKey(test.id)) {
        _results[test.id] = widget.request.results[test.id]!;
        if (test.inputType == 'text' || test.inputType == 'number') {
           _textControllers[test.id] = TextEditingController(text: widget.request.results[test.id]!);
        }
      } else {
        // Use default value if available
        if (test.defaultValue != null && test.defaultValue!.isNotEmpty) {
          _results[test.id] = test.defaultValue!;
           if (test.inputType == 'text' || test.inputType == 'number') {
             _textControllers[test.id] = TextEditingController(text: test.defaultValue!);
          }
        } else {
           if (test.inputType == 'text' || test.inputType == 'number') {
             _textControllers[test.id] = TextEditingController();
          }
        }
      }
    }

    // 3. Group by Category (for Urine Exam) or Department
    _groupedTests = {};
    for (var test in tests) {
      String key = test.category.isNotEmpty ? test.category : 'General';
      // If department is Urine Examination, we definitely want to group by category
      
      _groupedTests.putIfAbsent(key, () => []).add(test);
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    _sampleTypeController.dispose();
    for (var c in _textControllers.values) c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sort keys to ensure Physical -> Chemical -> Microscopic order if possible
    final sortedKeys = _groupedTests.keys.toList();
    // Custom sort for diagnostic modules
    sortedKeys.sort((a, b) {
      // ... sorting logic ...
      if (a == 'Physical Examination') return -1;
      if (b == 'Physical Examination') return 1;
      if (a == 'Chemical Examination') return -1;
      if (b == 'Chemical Examination') return 1;
      if (a == 'Microscopic Examination') return -1;
      if (b == 'Microscopic Examination') return 1;
      
      // CBC
      if (a == 'Red Blood Cell Indices') return -1;
      if (b == 'Red Blood Cell Indices') return 1;
      if (a == 'WBC & Differential') return -1;
      if (b == 'WBC & Differential') return 1;
      if (a == 'Platelets') return -1;
      if (b == 'Platelets') return 1;

      // Lipid
      if (a == 'Lipid Panel') return -1;
      if (b == 'Lipid Panel') return 1;

      // Salmonella
      if (a == 'Widal Test (Tube Agglutination)') return -1;
      if (b == 'Widal Test (Tube Agglutination)') return 1;
      if (a == 'Typhidot (Rapid Test)') return -1;
      if (b == 'Typhidot (Rapid Test)') return 1;
      if (a == 'Culture & Sensitivity') return -1;
      if (b == 'Culture & Sensitivity') return 1;

      // Viral
      if (a == 'Hepatitis Profile (Viral Hepatitis)') return -1;
      if (b == 'Hepatitis Profile (Viral Hepatitis)') return 1;
      if (a == 'HIV Screening') return -1;
      if (b == 'HIV Screening') return 1;
      if (a == 'Acute Viral Fever Panel') return -1;
      if (b == 'Acute Viral Fever Panel') return 1;

      // Hormonal
      if (a == 'Thyroid Function Test (TFT)') return -1;
      if (b == 'Thyroid Function Test (TFT)') return 1;
      if (a == 'Reproductive & Fertility Hormones') return -1;
      if (b == 'Reproductive & Fertility Hormones') return 1;
      if (a == 'Stress & Metabolic Hormones') return -1;
      if (b == 'Stress & Metabolic Hormones') return 1;

      // Antibiotics
      if (a == 'Penicillins & Combinations') return -1;
      if (b == 'Penicillins & Combinations') return 1;
      if (a == 'Cephalosporins') return -1;
      if (b == 'Cephalosporins') return 1;
      if (a == 'Fluoroquinolones') return -1;
      if (b == 'Fluoroquinolones') return 1;
      if (a == 'Aminoglycosides') return -1;
      if (b == 'Aminoglycosides') return 1;
      if (macrolidesRespiratory(a)) return -1;
      if (macrolidesRespiratory(b)) return 1;
      if (carbapenemsICU(a)) return -1;
      if (carbapenemsICU(b)) return 1;
      if (a == 'Tetracyclines') return -1;
      if (b == 'Tetracyclines') return 1;
      if (a == 'Others / Specific Use') return -1;
      if (b == 'Others / Specific Use') return 1;

      return a.compareTo(b);
    });

    final screenSize = MediaQuery.of(context).size;

    final l10n = Provider.of<L10nProvider>(context);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
      title: Row(
        children: [
          const Icon(Icons.assignment_turned_in, color: Colors.teal),
          const SizedBox(width: 8),
          Expanded(child: Text('${l10n.translate('complete_order')}: ${widget.request.patientName}')),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: screenSize.width * 0.9,
        height: screenSize.height * 0.8,
        child: Column(
          children: [
            // Sample Info Row
            Padding(
              padding: const EdgeInsets.only(bottom: 16.0),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _sampleTypeKeys.map((k) => l10n.translate(k)).contains(_sampleTypeController.text) 
                          ? _sampleTypeController.text 
                          : null,
                      decoration: InputDecoration(
                        labelText: l10n.translate('sample_type'),
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.biotech),
                        isDense: true,
                      ),
                      items: _sampleTypeKeys.map((k) {
                        final val = l10n.translate(k);
                        return DropdownMenuItem(value: val, child: Text(val));
                      }).toList(),
                      onChanged: context.read<PermissionProvider>().canModifyData ? (val) {
                        setState(() {
                          _sampleTypeController.text = val ?? '';
                        });
                      } : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (!_sampleTypeKeys.map((k) => l10n.translate(k)).contains(_sampleTypeController.text) && _sampleTypeController.text.isNotEmpty)
                    Expanded(
                      child: TextField(
                        controller: _sampleTypeController,
                        enabled: context.read<PermissionProvider>().canModifyData,
                        decoration: InputDecoration(
                          labelText: l10n.translate('other_sample_type'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: sortedKeys.map((category) {
                  return _buildSection(category, _groupedTests[category]!);
                }).toList(),
              ),
            ),
            const Divider(),
             TextField(
              controller: _notesController,
              enabled: context.read<PermissionProvider>().canModifyData,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l10n.translate('technician_notes_label'),
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.note),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.translate('cancel')),
        ),
        ElevatedButton(
          onPressed: context.read<PermissionProvider>().canModifyData ? _saveResults : null,
          style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
          child: Text(l10n.translate('save_results')),
        ),
      ],
    );
  }

  bool macrolidesRespiratory(String a) => a == 'Macrolides (Respiratory)';
  bool carbapenemsICU(String a) => a == 'Carbapenems (ICU / Reserve)';

  Widget _buildSection(String title, List<LabTest> tests) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: Colors.grey.shade300)),
      child: ExpansionTile(
        initiallyExpanded: true,
        title: Text(Provider.of<L10nProvider>(context).translate(title), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
        backgroundColor: Colors.grey.shade50,
        collapsedBackgroundColor: Colors.white,
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: tests.map((test) => _buildTestInput(test)).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTestInput(LabTest test) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(top: 12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(test.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (test.unit.isNotEmpty) 
                    Text(test.unit, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: _buildInputWidget(test),
          ),
        ],
      ),
    );
  }

  Widget _buildInputWidget(LabTest test) {
    switch (test.inputType) {
      case 'dropdown':
        return _buildDropdown(test);
      case 'segment_select':
        return _buildSegmentedSelect(test);
      case 'range_select':
        return _buildDropdown(test); // Re-use dropdown for range select for now
      case 'multi_select':
        return _buildMultiSelect(test);
      case 'number':
      case 'text':
      default:
        return _buildTextField(test);
    }
  }

  Widget _buildDropdown(LabTest test) {
    final options = test.options ?? [];
    String? currentValue = _results[test.id] as String?;
    
    // Ensure current value is in options, if not, maybe add it or nullify
    if (currentValue != null && !options.contains(currentValue)) {
      currentValue = null;
    }
    
    // Abnormal finding check
    String? finding;
    Color? findingColor;
    if (currentValue != null && test.abnormalFindings != null) {
       finding = test.abnormalFindings![currentValue];
       if (finding != null) findingColor = Colors.orange.shade800; // Warning color
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            isDense: true,
          ),
          value: currentValue,
          isExpanded: true,
          items: options.map((opt) => DropdownMenuItem(value: opt, child: Text(opt))).toList(),
          onChanged: context.read<PermissionProvider>().canModifyData ? (val) {
            setState(() {
              _results[test.id] = val;
            });
          } : null,
        ),
        if (finding != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '⚠️ $finding',
              style: TextStyle(color: findingColor, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
      ],
    );
  }

  Widget _buildSegmentedSelect(LabTest test) {
    final options = test.options ?? [];
    String? currentValue = _results[test.id] as String?;
    
    // Abnormal finding check
    String? finding;
    Color? findingColor;
    if (currentValue != null && test.abnormalFindings != null) {
       finding = test.abnormalFindings![currentValue];
       if (finding != null) findingColor = Colors.orange.shade800;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<String>(
            segments: options.map((opt) {
              return ButtonSegment<String>(
                value: opt,
                label: Text(opt.contains(' (') ? opt.split(' (')[0] : opt, style: const TextStyle(fontSize: 11)),
              );
            }).toList(),
            selected: {currentValue ?? (options.isNotEmpty ? options[0] : '')},
            onSelectionChanged: context.read<PermissionProvider>().canModifyData ? (Set<String> newSelection) {
              setState(() {
                _results[test.id] = newSelection.first;
              });
            } : null,
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
        if (finding != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '⚠️ $finding',
              style: TextStyle(color: findingColor, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
      ],
    );
  }

  Widget _buildMultiSelect(LabTest test) {
     final options = test.options ?? [];
     // For multi-select, we store as comma-separated string in the end, 
     // but locally we might want a List. 
     // However, LabRequest.results is Map<String, String>.
     // So we parse/serialize.
     
     List<String> selected = [];
     if (_results[test.id] != null) {
       selected = (_results[test.id] as String).split(', ').where((e) => e.isNotEmpty).toList();
     }

     return Wrap(
       spacing: 6,
       runSpacing: 0,
       children: options.map((opt) {
         final isSelected = selected.contains(opt);
         return FilterChip(
           label: Text(opt),
           selected: isSelected,
            onSelected: context.read<PermissionProvider>().canModifyData ? (val) {
              setState(() {
                if (val) {
                  if (opt == 'Absent') {
                    selected.clear();
                    selected.add('Absent');
                  } else {
                    selected.remove('Absent');
                    selected.add(opt);
                  }
                } else {
                  selected.remove(opt);
                }
                _results[test.id] = selected.join(', ');
              });
            } : null,
          );
       }).toList(),
     );
  }

  Widget _buildTextField(LabTest test) {
    final val = _results[test.id] as String?;
    
    // Abnormal finding logic for numeric fields
    String? finding;
    Color? findingColor;
    if (test.inputType == 'number' && val != null && val.isNotEmpty && test.abnormalFindings != null) {
      final double? numVal = double.tryParse(val);
      if (numVal != null) {
        // Try to parse normalRange "min - max"
        final rangeParts = test.normalRange.split('-').map((e) => e.trim()).toList();
        if (rangeParts.length == 2) {
          final double? min = double.tryParse(rangeParts[0]);
          final double? max = double.tryParse(rangeParts[1]);
          
          if (min != null && numVal < min) {
             finding = test.abnormalFindings!['low'];
             findingColor = Colors.orange.shade800;
          } else if (max != null && numVal > max) {
             finding = test.abnormalFindings!['high'];
             findingColor = Colors.red.shade800;
          }
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _textControllers[test.id],
          enabled: context.read<PermissionProvider>().canModifyData,
          keyboardType: test.inputType == 'number' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: test.normalRange.isNotEmpty ? '${Provider.of<L10nProvider>(context).translate('lab_result_ref_hint')} ${test.normalRange}' : null,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          onChanged: (val) {
            setState(() {
              _results[test.id] = val;
            });
          },
        ),
        if (finding != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '⚠️ $finding',
              style: TextStyle(color: findingColor, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
      ],
    );
  }

  void _saveResults() {
    // Convert all to Map<String, String>
    final Map<String, String> finalResults = {};
    _results.forEach((key, value) {
      finalResults[key] = value.toString();
    });

    widget.provider.completeRequest(
      widget.request,
      results: finalResults,
      notes: _notesController.text,
      sampleType: _sampleTypeController.text,
    );
    Navigator.pop(context);
  }
}
