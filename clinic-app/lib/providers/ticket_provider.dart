import 'dart:async'; // Added for StreamSubscription
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ticket_element.dart';
import '../models/ticket_template.dart';
import '../services/firebase_sync_service.dart';
import '../models/clinic_user.dart';

class TicketProvider with ChangeNotifier {
  Map<String, TicketTemplate> _templates = {};
  String? _currentTemplateId;
  bool _isLoading = false;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _templates.clear();
      _currentTemplateId = null;
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _initCloudListener();
         syncWithCloudBidirectional();
      } else {
         debugPrint('TicketProvider: Skipping sync until valid clinic is established');
      }
    }
  }
  
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  StreamSubscription? _cloudSub;

  Map<String, TicketTemplate> get templates => _templates;
  String? get currentTemplateId => _currentTemplateId;
  TicketTemplate? get currentTemplate => _currentTemplateId != null ? _templates[_currentTemplateId] : null;
  bool get isLoading => _isLoading;
  
  // Get current template's elements (for backward compatibility)
  List<TicketElement> get elements => currentTemplate?.elements ?? [];

  TicketProvider() {
    _loadTemplates();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    final firebaseUser = FirebaseAuth.instance.currentUser;
    
    if (clinicId == null || firebaseUser == null) {
      debugPrint('TicketProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    
    _cloudSub = _firebaseSync.getCollectionStream(
      'ticket_templates',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        for (final item in data) {
          try {
            final template = TicketTemplate.fromJson(item as Map<String, dynamic>);
            _templates[template.id] = template;
          } catch (e) {
            debugPrint('TicketProvider: Error parsing template: $e');
          }
        }
        notifyListeners();
        _saveTemplates(syncToCloud: false);
      }
    }, onError: (e) => debugPrint('TicketProvider: Cloud stream error: $e'));
  }

  Future<void> _pushToCloud(TicketTemplate template) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final templateWithClinic = template.clinicId == 'main_clinic' ? template.copyWith(clinicId: clinicId) : template;
    await _firebaseSync.syncData('ticket_templates', template.id, templateWithClinic.toJson());
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('TicketProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;
    try {
      final cloudData = await _firebaseSync.fetchCollection('ticket_templates', clinicId: clinicId);
      if (cloudData == null) {
        debugPrint('TicketProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Error: Connection/Permission Failure';
      }

      final Set<String> cloudIds = {};
      
      // Pull from cloud and update local templates
      for (var item in cloudData) {
         final cloudTemplate = TicketTemplate.fromJson(item);
         cloudIds.add(cloudTemplate.id);
         _templates[cloudTemplate.id] = cloudTemplate;
         pulled++;
      }
      
      // Save the updated local state (from cloud pull) without pushing back to cloud immediately
      await _saveTemplates(syncToCloud: false);
      
      // Push local-only templates to cloud
      for (var t in _templates.values) {
        if (!cloudIds.contains(t.id)) {
          final templateToSync = t.clinicId.isEmpty ? t.copyWith(clinicId: clinicId) : t;
          await _firebaseSync.syncData('ticket_templates', t.id, templateToSync.toJson());
          pushed++;
        }
      }
    } catch (e) {
      debugPrint('Sync Tickets Error: $e');
      _isLoading = false;
      notifyListeners();
      return 'Error: $e';
    }
    _isLoading = false;
    notifyListeners();
    return 'Templates Synced: pulled $pulled, pushed $pushed';
  }

  Future<void> reloadData() async {
    await _loadTemplates();
  }

  Future<void> _loadTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('ticket_templates');
    final currentId = prefs.getString('current_template_id');
    
    if (data != null) {
      try {
        final Map<String, dynamic> decoded = jsonDecode(data);
        _templates = decoded.map((key, value) => MapEntry(key, TicketTemplate.fromJson(value)));
        _currentTemplateId = currentId;
        
        // Ensure all default template types exist (auto-migration for new app versions)
        final existingTypes = _templates.values.map((t) => t.type).toSet();
        bool addedAny = false;
        
        // Check for missing types and add their defaults if missing
        if (!existingTypes.contains(TicketTemplateType.treatmentPlan)) {
          final tp = _getDefaultTreatmentPlanTemplate();
          _templates[tp.id] = tp;
          addedAny = true;
        }
        // Add other defaults if they might be missing from older app versions
        if (!existingTypes.contains(TicketTemplateType.queueTicket)) {
          final q = _getDefaultQueueTemplate();
          _templates[q.id] = q;
          addedAny = true;
        }
        if (!existingTypes.contains(TicketTemplateType.prescription)) {
          final p = _getDefaultPrescriptionTemplate();
          _templates[p.id] = p;
          addedAny = true;
        }
        if (!existingTypes.contains(TicketTemplateType.hotspot)) {
          final h = _getDefaultHotspotTemplate();
          _templates[h.id] = h;
          addedAny = true;
        }

        if (addedAny) {
          await _saveTemplates();
        }
        
        // Ensure current template exists
        if (_currentTemplateId != null && !_templates.containsKey(_currentTemplateId)) {
          _currentTemplateId = _templates.keys.isNotEmpty ? _templates.keys.first : null;
        }
        
        notifyListeners();
      } catch (e) {
        debugPrint('Error loading ticket templates: $e');
        await _setDefaultTemplates();
      }
    } else {
      await _setDefaultTemplates();
    }
  }

  Future<void> _setDefaultTemplates() async {
    final hotspotTemplate = _getDefaultHotspotTemplate();
    final queueTemplate = _getDefaultQueueTemplate();
    final prescriptionTemplate = _getDefaultPrescriptionTemplate();
    final treatmentPlanTemplate = _getDefaultTreatmentPlanTemplate();

    _templates = {
      hotspotTemplate.id: hotspotTemplate,
      queueTemplate.id: queueTemplate,
      prescriptionTemplate.id: prescriptionTemplate,
      treatmentPlanTemplate.id: treatmentPlanTemplate,
    };
    _currentTemplateId = hotspotTemplate.id;
    await _saveTemplates();
    // Push default templates to cloud as well
    await _pushToCloud(hotspotTemplate);
    await _pushToCloud(queueTemplate);
    await _pushToCloud(prescriptionTemplate);
    await _pushToCloud(treatmentPlanTemplate);
  }

  TicketTemplate _getDefaultHotspotTemplate() {
    return TicketTemplate(
      id: 'default_hotspot',
      name: 'Default Hotspot',
      type: TicketTemplateType.hotspot,
      elements: [
        TicketElement(id: '1', type: TicketElementType.text, data: 'A-ZO', isBold: true, fontSize: 18),
        TicketElement(id: '2', type: TicketElementType.divider),
        TicketElement(id: '3', type: TicketElementType.variable, data: 'username', fontSize: 16, isBold: true),
        TicketElement(id: '4', type: TicketElementType.variable, data: 'password', fontSize: 16, isBold: true),
        TicketElement(id: '5', type: TicketElementType.divider),
        TicketElement(id: '6', type: TicketElementType.dateTime, data: 'dd/MM/yyyy HH:mm'),
        TicketElement(id: '7', type: TicketElementType.text, data: 'Thank you!', fontSize: 12),
      ],
    );
  }

  TicketTemplate _getDefaultQueueTemplate() {
    return TicketTemplate(
      id: 'default_queue',
      name: 'Default Queue Ticket',
      type: TicketTemplateType.queueTicket,
      elements: [
        TicketElement(id: 'q1', type: TicketElementType.text, data: 'QUEUE TICKET', isBold: true, fontSize: 20),
        TicketElement(id: 'q2', type: TicketElementType.divider),
        TicketElement(id: 'q3', type: TicketElementType.text, data: 'Your Number:', fontSize: 14),
        TicketElement(id: 'q4', type: TicketElementType.variable, data: 'sequence', fontSize: 40, isBold: true),
        TicketElement(id: 'q5', type: TicketElementType.variable, data: 'patient', fontSize: 16),
        TicketElement(id: 'q6', type: TicketElementType.divider),
        TicketElement(id: 'q7', type: TicketElementType.dateTime, data: 'dd/MM/yyyy HH:mm'),
        TicketElement(id: 'q8', type: TicketElementType.qrCode, data: 'sequence', alignment: TicketAlignment.center, fontSize: 100),
      ],
    );
  }

  TicketTemplate _getDefaultPrescriptionTemplate() {
    return TicketTemplate(
      id: 'default_prescription',
      name: 'Default Prescription',
      type: TicketTemplateType.prescription,
      elements: [
        TicketElement(id: 'p1', type: TicketElementType.text, data: 'MEDICAL PRESCRIPTION', isBold: true, fontSize: 18),
        TicketElement(id: 'p2', type: TicketElementType.divider),
        TicketElement(id: 'p3', type: TicketElementType.variable, data: 'patient', alignment: TicketAlignment.left),
        TicketElement(id: 'p4', type: TicketElementType.variable, data: 'age_sex', alignment: TicketAlignment.left),
        TicketElement(id: 'p5', type: TicketElementType.divider),
        TicketElement(id: 'p6', type: TicketElementType.variable, data: 'medications', alignment: TicketAlignment.left),
        TicketElement(id: 'p7', type: TicketElementType.divider),
        TicketElement(id: 'p8', type: TicketElementType.variable, data: 'notes', alignment: TicketAlignment.left),
        TicketElement(id: 'p9', type: TicketElementType.dateTime, data: 'dd/MM/yyyy HH:mm'),
      ],
    );
  }

  TicketTemplate _getDefaultTreatmentPlanTemplate() {
    return TicketTemplate(
      id: 'default_treatment_plan',
      name: 'Default Treatment Plan',
      type: TicketTemplateType.treatmentPlan,
      elements: [
        TicketElement(id: 'tp1', type: TicketElementType.text, data: 'TREATMENT PLAN', isBold: true, fontSize: 18),
        TicketElement(id: 'tp2', type: TicketElementType.divider),
        TicketElement(id: 'tp3', type: TicketElementType.variable, data: 'patient', alignment: TicketAlignment.left),
        TicketElement(id: 'tp4', type: TicketElementType.variable, data: 'doctor', alignment: TicketAlignment.left),
        TicketElement(id: 'tp5', type: TicketElementType.divider),
        TicketElement(id: 'tp6', type: TicketElementType.variable, data: 'treatment_type', isBold: true),
        TicketElement(id: 'tp7', type: TicketElementType.variable, data: 'teeth', alignment: TicketAlignment.left),
        TicketElement(id: 'tp8', type: TicketElementType.divider),
        TicketElement(id: 'tp9', type: TicketElementType.variable, data: 'services', alignment: TicketAlignment.left),
        TicketElement(id: 'tp10', type: TicketElementType.divider),
        TicketElement(id: 'tp11', type: TicketElementType.variable, data: 'total_cost', isBold: true, fontSize: 16),
        TicketElement(id: 'tp12', type: TicketElementType.variable, data: 'amount_paid', alignment: TicketAlignment.right),
        TicketElement(id: 'tp13', type: TicketElementType.variable, data: 'amount_remaining', isBold: true, alignment: TicketAlignment.right),
        TicketElement(id: 'tp14', type: TicketElementType.divider),
        TicketElement(id: 'tp15', type: TicketElementType.dateTime, data: 'dd/MM/yyyy HH:mm'),
      ],
    );
  }

  Future<void> _saveTemplates({bool syncToCloud = true}) async {
    final prefs = await SharedPreferences.getInstance();
    final data = jsonEncode(_templates.map((key, value) => MapEntry(key, value.toJson())));
    await prefs.setString('ticket_templates', data);
    if (_currentTemplateId != null) {
      await prefs.setString('current_template_id', _currentTemplateId!);
    }
    notifyListeners();
  }

  // Create a new template
  Future<void> createTemplate(String name, TicketTemplateType type) async {
    final id = 'template_${DateTime.now().millisecondsSinceEpoch}';
    final template = TicketTemplate(
      id: id,
      name: name,
      type: type,
      elements: [],
    );
    _templates[id] = template;
    _currentTemplateId = id;
    await _saveTemplates();
    await _pushToCloud(template);
  }

  // Duplicate a template
  Future<void> duplicateTemplate(String templateId) async {
    final original = _templates[templateId];
    if (original == null) return;

    final id = 'template_${DateTime.now().millisecondsSinceEpoch}';
    final duplicate = TicketTemplate(
      id: id,
      name: '${original.name} (Copy)',
      type: original.type,
      elements: original.elements.map((e) => TicketElement.fromJson(e.toJson())).toList(),
    );
    _templates[id] = duplicate;
    _currentTemplateId = id;
    await _saveTemplates();
    await _pushToCloud(duplicate);
  }

  // Delete a template
  Future<void> deleteTemplate(String templateId) async {
    if (_templates.length <= 1) return; // Keep at least one template
    
    _templates.remove(templateId);
    if (_currentTemplateId == templateId) {
      _currentTemplateId = _templates.keys.first;
    }
    await _saveTemplates();
    await _firebaseSync.deleteData('ticket_templates', templateId);
  }

  // Rename a template
  Future<void> renameTemplate(String templateId, String newName) async {
    final template = _templates[templateId];
    if (template == null) return;
    
    final updated = template.copyWith(name: newName);
    _templates[templateId] = updated;
    await _saveTemplates();
    await _pushToCloud(updated);
  }

  // Switch to a different template
  Future<void> switchTemplate(String templateId) async {
    if (_templates.containsKey(templateId)) {
      _currentTemplateId = templateId;
      await _saveTemplates(syncToCloud: false); // Only update local state for current ID
    }
  }

  // Get templates by type
  List<TicketTemplate> getTemplatesByType(TicketTemplateType type) {
    return _templates.values.where((t) => t.type == type).toList();
  }

  // Element management methods (operate on current template)
  Future<void> addElement(TicketElement element) async {
    if (currentTemplate == null) return;
    
    final updatedElements = [...currentTemplate!.elements, element];
    final updatedTemplate = currentTemplate!.copyWith(elements: updatedElements);
    _templates[_currentTemplateId!] = updatedTemplate;
    await _saveTemplates();
    await _pushToCloud(updatedTemplate);
  }

  Future<void> updateElement(int index, TicketElement element) async {
    if (currentTemplate == null) return;
    
    final updatedElements = [...currentTemplate!.elements];
    updatedElements[index] = element;
    final updatedTemplate = currentTemplate!.copyWith(elements: updatedElements);
    _templates[_currentTemplateId!] = updatedTemplate;
    await _saveTemplates();
    await _pushToCloud(updatedTemplate);
  }

  Future<void> removeElement(int index) async {
    if (currentTemplate == null) return;
    
    final updatedElements = [...currentTemplate!.elements];
    updatedElements.removeAt(index);
    final updatedTemplate = currentTemplate!.copyWith(elements: updatedElements);
    _templates[_currentTemplateId!] = updatedTemplate;
    await _saveTemplates();
    await _pushToCloud(updatedTemplate);
  }

  Future<void> reorderElements(int oldIndex, int newIndex) async {
    if (currentTemplate == null) return;
    
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    final updatedElements = [...currentTemplate!.elements];
    final element = updatedElements.removeAt(oldIndex);
    updatedElements.insert(newIndex, element);
    final updatedTemplate = currentTemplate!.copyWith(elements: updatedElements);
    _templates[_currentTemplateId!] = updatedTemplate;
    await _saveTemplates();
    await _pushToCloud(updatedTemplate);
  }

  Future<void> clear() async {
    if (currentTemplate == null) return;
    
    final updatedTemplate = currentTemplate!.copyWith(elements: []);
    _templates[_currentTemplateId!] = updatedTemplate;
    await _saveTemplates();
    await _pushToCloud(updatedTemplate);
  }

  // Backward compatibility method
  Future<void> saveElements() async {
    await _saveTemplates();
    // If this method is called, it implies the current template's elements were modified.
    // So, push the current template to cloud.
    if (currentTemplate != null) {
      await _pushToCloud(currentTemplate!);
    }
  }

  // Get reliable template for a specific type
  TicketTemplate? getEffectiveTemplate(TicketTemplateType type) {
    return _templates.values.where((t) => t.type == type).firstOrNull;
  }
  
  @override
  void dispose() {
    _cloudSub?.cancel();
    super.dispose();
  }
}
