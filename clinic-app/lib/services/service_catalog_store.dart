import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/service_item.dart';
import 'clinic_system_api_service.dart';

/// The clinic's saved services and their prices, picked in the treatment and add-service windows
/// instead of typing the name and price every time.
///
/// Kept on the server in the clinic's shared settings under [key] (the same key/value table the
/// doctor percentages and pharmacy settings use, so every device sees one list), and cached on the
/// device so the list still shows while the server is unreachable. A change made offline is kept
/// and sent the next time the list loads.
class ServiceCatalogStore extends ChangeNotifier {
  static const key = 'dental_services';

  final ClinicSystemApiService _api;
  ServiceCatalogStore({ClinicSystemApiService? api}) : _api = api ?? ClinicSystemApiService();

  List<ServiceItem> _items = [];
  bool loaded = false;
  bool savedOnServer = true;

  /// The server answered but did not keep the list: it is an older server that drops it. The list
  /// stays on this device and is sent again once the server is updated.
  bool serverDropsList = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    // A load or save can finish after the screen that opened the list has closed.
    if (!_disposed) super.notifyListeners();
  }

  /// Sorted by name.
  List<ServiceItem> get items => List.unmodifiable(_items);

  static String _cacheKey(String clinicId) => 'dental_services_$clinicId';
  static String _pendingKey(String clinicId) => 'dental_services_${clinicId}_pending';

  /// Reads the list out of a settings value. Bad entries are skipped.
  static List<ServiceItem> parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final out = <ServiceItem>[];
      for (final e in jsonDecode(raw) as List) {
        try {
          final s = ServiceItem.fromJson(Map<String, dynamic>.from(e as Map));
          if (s.name.trim().isNotEmpty) out.add(s);
        } catch (_) {}
      }
      return sorted(out);
    } catch (_) {
      return [];
    }
  }

  static String encode(List<ServiceItem> items) => jsonEncode([for (final s in items) s.toJson()]);

  static List<ServiceItem> sorted(Iterable<ServiceItem> items) =>
      items.toList()..sort((a, b) => a.name.trim().toLowerCase().compareTo(b.name.trim().toLowerCase()));

  /// Adds [item], or replaces the one with the same id or the same name.
  static List<ServiceItem> upserted(List<ServiceItem> list, ServiceItem item) {
    final name = item.name.trim().toLowerCase();
    final out = [
      for (final s in list)
        if (s.id != item.id && s.name.trim().toLowerCase() != name) s,
      item,
    ];
    return sorted(out);
  }

  /// The saved service with this name, if any.
  ServiceItem? byName(String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final s in _items) {
      if (s.name.trim().toLowerCase() == n) return s;
    }
    return null;
  }

  /// Loads the list. When the server has no list yet, [legacy] (the services saved on this device
  /// by the older services screen) becomes the clinic's first list.
  Future<void> load(String clinicId, {List<ServiceItem> legacy = const []}) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey(clinicId));
    if (cached != null) _items = parse(cached);
    loaded = true;
    notifyListeners();
    try {
      final settings = await _api.pharmacySettings(clinicId);
      final pending = prefs.getBool(_pendingKey(clinicId)) ?? false;
      if (pending) {
        await _push(clinicId);
      } else if (settings.containsKey(key)) {
        _items = parse(settings[key]);
        savedOnServer = true;
        await prefs.setString(_cacheKey(clinicId), encode(_items));
      } else if (_items.isNotEmpty) {
        // The server has no list but this device does (older servers dropped it): send it, so it
        // is no longer kept on one device only.
        await _push(clinicId);
      } else if (legacy.isNotEmpty) {
        _items = sorted(legacy.where((s) => s.name.trim().isNotEmpty));
        await prefs.setString(_cacheKey(clinicId), encode(_items));
        await _push(clinicId);
      }
      notifyListeners();
    } catch (e) {
      debugPrint('ServiceCatalogStore: load from server failed: $e');
    }
  }

  Future<void> save(String clinicId, ServiceItem item) => _change(clinicId, (list) => upserted(list, item));

  Future<void> remove(String clinicId, String id) => _change(clinicId, (list) => [for (final s in list) if (s.id != id) s]);

  Future<void> _change(String clinicId, List<ServiceItem> Function(List<ServiceItem>) apply) async {
    final prefs = await SharedPreferences.getInstance();
    // Start from the server's list when it can be read, so a change made on another device stays.
    if (!(prefs.getBool(_pendingKey(clinicId)) ?? false)) {
      try {
        final settings = await _api.pharmacySettings(clinicId).timeout(const Duration(seconds: 4));
        if (settings.containsKey(key)) _items = parse(settings[key]);
      } catch (_) {}
    }
    _items = sorted(apply(List.of(_items)));
    await prefs.setString(_cacheKey(clinicId), encode(_items));
    await prefs.setBool(_pendingKey(clinicId), true);
    notifyListeners();
    await _push(clinicId);
  }

  Future<void> _push(String clinicId) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final saved = await _api.savePharmacySettings(clinicId: clinicId, values: {key: encode(_items)});
      // The server answers with what it now holds. An older server ignores this key, so check
      // the list is really there before calling it saved.
      if (_items.isNotEmpty && !saved.containsKey(key)) {
        serverDropsList = true;
        throw StateError('the server did not keep the services list');
      }
      serverDropsList = false;
      await prefs.remove(_pendingKey(clinicId));
      savedOnServer = true;
    } catch (e) {
      debugPrint('ServiceCatalogStore: save failed, kept on device: $e');
      await prefs.setBool(_pendingKey(clinicId), true);
      savedOnServer = false;
    }
    notifyListeners();
  }
}
