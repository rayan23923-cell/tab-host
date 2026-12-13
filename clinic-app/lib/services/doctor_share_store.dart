import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'clinic_system_api_service.dart';

/// Each doctor's percentage of the dental clinic's income.
///
/// Stored on the server in the clinic's shared settings as `doctor_pct_<userId>` (the same
/// key/value table the pharmacy settings use, so every device sees the same numbers) and cached
/// on the device so the screen still works while the server is unreachable.
class DoctorShareStore extends ChangeNotifier {
  static const prefix = 'doctor_pct_';
  final ClinicSystemApiService _api;
  DoctorShareStore({ClinicSystemApiService? api}) : _api = api ?? ClinicSystemApiService();

  Map<String, double> _percents = {};
  bool loaded = false;
  bool savedOnServer = true;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Map<String, double> get percents => Map.unmodifiable(_percents);
  double percentFor(String doctorId) => _percents[doctorId] ?? 0;

  static String _cacheKey(String clinicId) => 'doctor_share_percents_$clinicId';

  /// Reads `doctor_pct_*` keys out of a settings map.
  static Map<String, double> parse(Map<String, String> settings) {
    final out = <String, double>{};
    settings.forEach((k, v) {
      if (!k.startsWith(prefix) || k.length == prefix.length) return;
      final p = double.tryParse(v);
      if (p != null) out[k.substring(prefix.length)] = p.clamp(0, 100).toDouble();
    });
    return out;
  }

  Future<void> load(String clinicId) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey(clinicId));
    if (cached != null) {
      try {
        _percents = (jsonDecode(cached) as Map).map((k, v) => MapEntry('$k', (v as num).toDouble()));
      } catch (_) {}
    }
    loaded = true;
    notifyListeners();
    try {
      final server = parse(await _api.pharmacySettings(clinicId));
      // A value set offline and never sent stays until it reaches the server.
      final pending = _pending(prefs, clinicId);
      _percents = {...server, for (final id in pending) if (_percents.containsKey(id)) id: _percents[id]!};
      savedOnServer = pending.isEmpty;
      await prefs.setString(_cacheKey(clinicId), jsonEncode(_percents));
      if (pending.isNotEmpty) await _push(clinicId, pending.toList());
      notifyListeners();
    } catch (e) {
      debugPrint('DoctorShareStore: load from server failed: $e');
    }
  }

  Future<void> setPercent(String clinicId, String doctorId, double percent) async {
    _percents[doctorId] = percent.clamp(0, 100).toDouble();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey(clinicId), jsonEncode(_percents));
    final pending = _pending(prefs, clinicId)..add(doctorId);
    await prefs.setStringList('${_cacheKey(clinicId)}_pending', pending.toList());
    notifyListeners();
    await _push(clinicId, pending.toList());
  }

  Set<String> _pending(SharedPreferences prefs, String clinicId) =>
      (prefs.getStringList('${_cacheKey(clinicId)}_pending') ?? const []).toSet();

  Future<void> _push(String clinicId, List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final values = {for (final id in ids) '$prefix$id': _formatPercent(_percents[id] ?? 0)};
      final saved = await _api.savePharmacySettings(clinicId: clinicId, values: values);
      // The server answers with what it now holds; a share it refused stays waiting here.
      final missing = values.entries.where((e) => !saved.containsKey(e.key)).toList();
      if (missing.isNotEmpty) throw StateError('the server did not keep ${missing.map((e) => e.key).join(', ')}');
      await prefs.remove('${_cacheKey(clinicId)}_pending');
      savedOnServer = true;
    } catch (e) {
      debugPrint('DoctorShareStore: save failed, kept on device: $e');
      savedOnServer = false;
    }
    notifyListeners();
  }

  static String _formatPercent(double p) => p == p.roundToDouble() ? p.round().toString() : p.toStringAsFixed(1);
}
