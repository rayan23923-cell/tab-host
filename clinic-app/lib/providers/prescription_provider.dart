import 'package:flutter/material.dart';
import '../models/drug.dart';

class PrescriptionProvider with ChangeNotifier {
  String _patientName = '';
  String _age = '';
  String _sex = 'Male';
  String _notes = '';
  String? _patientId;
  String _prefix = '';
  String _suffix = '';
  String? _selectedTemplateId;
  String? _overridePaperType;
  List<Drug> _selectedDrugs = [];

  String get patientName => _patientName;
  String get age => _age;
  String get sex => _sex;
  String get notes => _notes;
  String get prefix => _prefix;
  String get suffix => _suffix;
  String? get patientId => _patientId;
  String? get selectedTemplateId => _selectedTemplateId;
  String? get overridePaperType => _overridePaperType;
  List<Drug> get selectedDrugs => _selectedDrugs;

  void setOverridePaperType(String? type) {
    _overridePaperType = type;
    notifyListeners();
  }

  void setSelectedTemplateId(String? id) {
    _selectedTemplateId = id;
    notifyListeners();
  }

  void setPatientId(String? id) {
    _patientId = id;
    notifyListeners();
  }

  void setPatientName(String name) {
    _patientName = name;
    notifyListeners();
  }

  void setAge(String age) {
    _age = age;
    notifyListeners();
  }

  void setSex(String sex) {
    _sex = sex;
    notifyListeners();
  }

  void setNotes(String notes) {
    _notes = notes;
    notifyListeners();
  }

  void setPrefix(String prefix) {
    _prefix = prefix;
    notifyListeners();
  }

  void setSuffix(String suffix) {
    _suffix = suffix;
    notifyListeners();
  }

  void toggleDrug(Drug drug) {
    final index = _selectedDrugs.indexWhere((d) => d.id == drug.id);
    if (index >= 0) {
      _selectedDrugs.removeAt(index);
    } else {
      _selectedDrugs.add(drug);
    }
    notifyListeners();
  }

  bool isSelected(String drugId) {
    return _selectedDrugs.any((d) => d.id == drugId);
  }

  void reorderDrug(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final Drug item = _selectedDrugs.removeAt(oldIndex);
    _selectedDrugs.insert(newIndex, item);
    notifyListeners();
  }

  void insertDrug(int index, Drug drug) {
    if (index >= 0 && index <= _selectedDrugs.length) {
      _selectedDrugs.insert(index, drug);
      notifyListeners();
    }
  }

  void replaceDrug(int index, Drug drug) {
    if (index >= 0 && index < _selectedDrugs.length) {
      _selectedDrugs[index] = drug;
      notifyListeners();
    }
  }

  void moveDrugUp(int index) {
    if (index > 0) {
      reorderDrug(index, index - 1);
    }
  }

  void moveDrugDown(int index) {
    if (index < _selectedDrugs.length - 1) {
      reorderDrug(index, index + 2); // logic of ReorderableListView needs +1 but manual insert logic? logic: remove at i, insert at i+1.
      // My reorderDrug handles logic for "drag", let's be simpler.
      // simple swap
      final item = _selectedDrugs.removeAt(index);
      _selectedDrugs.insert(index + 1, item);
      notifyListeners();
    }
  }

  void clear() {
    _patientName = '';
    _age = '';
    _sex = 'Male';
    _notes = '';
    _prefix = '';
    _suffix = '';
    _patientId = null;
    _selectedTemplateId = null;
    _overridePaperType = null;
    _selectedDrugs.clear();
    notifyListeners();
  }

  Map<String, String> getPrintData() {
    String medsInfo = '';
    for (int i = 0; i < _selectedDrugs.length; i++) {
      medsInfo += '${i + 1}. ${_selectedDrugs[i].name}\n   ${_selectedDrugs[i].instructions}\n';
    }
    
    return {
      'patient': _patientName.isEmpty ? 'N/A' : _patientName,
      'age': _age.isEmpty ? 'N/A' : _age,
      'sex': _sex,
      'notes': _notes.isEmpty ? 'None' : _notes,
      'prefix': _prefix,
      'suffix': _suffix,
      'medications': medsInfo.isEmpty ? 'No medications selected' : medsInfo,
    };
  }
}
