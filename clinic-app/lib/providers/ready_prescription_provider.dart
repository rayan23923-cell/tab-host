import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/ready_prescriptions.dart';
import '../models/drug.dart';

/// The ready-made prescriptions shown above the drug search: the built-in ones for common
/// diagnoses plus the doctor's own, saved on this device. Built-in ones can be hidden.
class ReadyPrescriptionProvider extends ChangeNotifier {
  static const _customKey = 'ready_prescriptions_custom_v1';
  static const _hiddenKey = 'ready_prescriptions_hidden_v1';
  static const _collapsedKey = 'ready_prescriptions_collapsed_v1';

  List<ReadyPrescription> _custom = [];
  Set<String> _hidden = {};
  bool _collapsed = false;

  ReadyPrescriptionProvider() {
    _load();
  }

  bool get collapsed => _collapsed;
  int get hiddenCount => kBuiltInReadyPrescriptions.where((p) => _hidden.contains(p.id)).length;

  /// The doctor's own first (they made them for a reason), then the built-in ones.
  List<ReadyPrescription> get visible => [
        ..._custom,
        ...kBuiltInReadyPrescriptions.where((p) => !_hidden.contains(p.id)),
      ];

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customKey);
      if (raw != null && raw.isNotEmpty) {
        _custom = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((m) => ReadyPrescription.fromJson(Map<String, dynamic>.from(m)))
            .where((p) => p.id.isNotEmpty && p.drugs.isNotEmpty)
            .toList();
      }
      _hidden = (prefs.getStringList(_hiddenKey) ?? const []).toSet();
      _collapsed = prefs.getBool(_collapsedKey) ?? false;
      notifyListeners();
    } catch (e) {
      debugPrint('ReadyPrescriptionProvider: could not load: $e');
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customKey, jsonEncode(_custom.map((p) => p.toJson()).toList()));
    await prefs.setStringList(_hiddenKey, _hidden.toList());
    await prefs.setBool(_collapsedKey, _collapsed);
  }

  void setCollapsed(bool value) {
    _collapsed = value;
    notifyListeners();
    _save();
  }

  /// Saves the drugs on the prescription as a ready prescription under [title]. A template of
  /// the doctor's with the same title is replaced, so "save again" updates it.
  Future<void> saveCustom(String title, List<Drug> drugs, {String notes = ''}) async {
    final name = title.trim();
    if (name.isEmpty || drugs.isEmpty) return;
    final existing = _custom.indexWhere((p) => p.titleAr.trim() == name);
    final rx = ReadyPrescription(
      id: existing >= 0 ? _custom[existing].id : 'custom_${DateTime.now().millisecondsSinceEpoch}',
      titleAr: name,
      titleEn: name,
      notesAr: notes.trim(),
      notesEn: notes.trim(),
      drugs: drugs.map(ReadyDrug.fromDrug).toList(),
      builtIn: false,
    );
    if (existing >= 0) {
      _custom[existing] = rx;
    } else {
      _custom.insert(0, rx);
    }
    notifyListeners();
    await _save();
  }

  bool hasCustomTitled(String title) => _custom.any((p) => p.titleAr.trim() == title.trim());

  /// Deletes one of the doctor's own, or hides a built-in one.
  Future<void> remove(ReadyPrescription rx) async {
    if (rx.builtIn) {
      _hidden.add(rx.id);
    } else {
      _custom.removeWhere((p) => p.id == rx.id);
    }
    notifyListeners();
    await _save();
  }

  Future<void> showHidden() async {
    _hidden.clear();
    notifyListeners();
    await _save();
  }
}
