import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import '../models/cost.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import 'log_provider.dart';
import 'dart:async';
import '../models/clinic_user.dart';
import '../services/local_db_service.dart';

class CostProvider with ChangeNotifier {
  final LocalDbService _localDb = LocalDbService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  List<Cost> _costs = [];
  String _currency = 'USD';
  bool _isLoading = false;
  bool _hasMoreCosts = true;

  final RemoteSyncService _remoteService = RemoteSyncService();
  LogProvider? _logProvider;
  StreamSubscription? _remoteSub;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _costs.clear(); // Clear old data if user/clinic changed

      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadLocalCosts();
         loadSettings(); // Load local settings for the new clinic
         fetchInitialCosts();
      } else {
         debugPrint('CostProvider: Skipping sync until valid clinic is established');
      }
    } else if (user != null && _costs.isEmpty && !_isLoading) {
      // Retry if empty (e.g. failed startup fetch)
      fetchInitialCosts();
    }
  }

  void setLogProvider(LogProvider provider) {
    _logProvider = provider;
  }

  List<Cost> get costs => _costs;
  String get currency => _currency;
  bool get isLoading => _isLoading;
  bool get hasMoreCosts => _hasMoreCosts;

  CostProvider() {
    _loadLocalCosts();
    loadSettings();
    _initRemoteListener();
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncCosts) {
        final List<dynamic> costData = command.data['costs'];
        _costs = costData.map((item) => Cost.fromJson(item)).toList();
        saveCosts();
        notifyListeners();
      }
    });
  }

  Future<void> fetchInitialCosts() async {
    if (_isLoading && _costs.isNotEmpty) return;
    _isLoading = true;
    _hasMoreCosts = true;
    notifyListeners();

    await _fetchCosts();
  }

  /// clinic-system's `GET /clinics/{id}/costs` returns the whole clinic's list
  /// in one call — no cursor-based pagination yet (unlike the Firestore query
  /// this replaces) — so this always fetches everything and marks the list
  /// complete; `fetchMoreCosts` calling this again is a harmless no-op.
  Future<void> fetchMoreCosts() async {
    if (_isLoading || !_hasMoreCosts) return;
    _isLoading = true;
    notifyListeners();

    await _fetchCosts();
  }

  Future<void> _fetchCosts() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        debugPrint('CostProvider: Skipping fetch (not logged in to clinic-system)');
        _hasMoreCosts = false;
        return;
      }

      final raw = await _api.listCosts(clinicId);
      _costs = raw.map((item) => Cost.fromJson(ClinicSystemApiService.costResponseToJson(item))).toList();
      _costs.sort((a, b) => b.date.compareTo(a.date));
      _hasMoreCosts = false;

      for (var c in _costs) {
        await _localDb.saveCostEntry(c.toJson(), isSynced: true);
      }
    } catch (e) {
      debugPrint('Error fetching costs: $e');
      _hasMoreCosts = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls clinic-system's full cost list (server truth) and pushes up any
  /// cost record this app has locally that the server doesn't know about yet.
  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('CostProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listCosts(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverCost = Cost.fromJson(ClinicSystemApiService.costResponseToJson(item));
        serverIds.add(serverCost.id);

        final index = _costs.indexWhere((c) => c.id == serverCost.id);
        if (index == -1) {
          _costs.add(serverCost);
          pulled++;
        } else {
          _costs[index] = serverCost;
        }
        await _localDb.saveCostEntry(serverCost.toJson(), isSynced: true);
      }

      for (var c in _costs) {
        if (!serverIds.contains(c.id)) {
          final costToSync = c.clinicId.isEmpty ? c.copyWith(clinicId: clinicId) : c;
          try {
            await _api.createCost(clinicId: clinicId, costJson: costToSync.toJson());
            pushed++;
          } catch (e) {
            debugPrint('CostProvider: push failed for ${c.id}: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Costs): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }

    _isLoading = false;
    notifyListeners();
    return 'Costs Synced: pulled $pulled, pushed $pushed';
  }

  void syncCostsRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncCosts,
      data: {'costs': _costs.map((item) => item.toJson()).toList()},
    ));
  }

  Future<void> reloadData() async {
    await _loadLocalCosts();
    await loadSettings();
    await fetchInitialCosts();
  }

  Future<void> _loadLocalCosts() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _isLoading = true;
    notifyListeners();
    try {
      final localData = await _localDb.getCostEntries(clinicId);
      if (localData.isNotEmpty) {
        _costs = localData.map((item) => Cost.fromJson(item)).toList();
        _costs.sort((a, b) => b.date.compareTo(a.date));
      } else {
        _costs = [];
      }
    } catch (e) {
      debugPrint('CostProvider: Error loading local costs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> saveCosts() async {
    // Migrated to individual saveCostEntry calls
  }

  Future<void> addCost(Cost cost) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final costWithClinic = cost.copyWith(clinicId: clinicId);
    _costs.add(costWithClinic);
    await _localDb.saveCostEntry(costWithClinic.toJson(), isSynced: false);
    try {
      await _api.createCost(clinicId: clinicId, costJson: costWithClinic.toJson());
      await _localDb.saveCostEntry(costWithClinic.toJson(), isSynced: true);
    } catch (e) {
      debugPrint('CostProvider: create failed for ${cost.id}: $e');
    }
    syncCostsRemote();

    _logProvider?.addLog(
      action: 'create',
      entityType: 'cost',
      entityId: cost.id,
      details: 'Added cost record: ${cost.serviceName} (${cost.totalAmount})',
    );

    notifyListeners();
  }

  Future<void> updateCost(Cost updatedCost) async {
    final index = _costs.indexWhere((c) => c.id == updatedCost.id);
    if (index != -1) {
      _costs[index] = updatedCost;
      await _localDb.saveCostEntry(updatedCost.toJson(), isSynced: false);
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updateCost(clinicId: clinicId, costId: updatedCost.id, costJson: updatedCost.toJson());
        await _localDb.saveCostEntry(updatedCost.toJson(), isSynced: true);
      } catch (e) {
        debugPrint('CostProvider: update failed for ${updatedCost.id}: $e');
      }
      syncCostsRemote();

      _logProvider?.addLog(
        action: 'update',
        entityType: 'cost',
        entityId: updatedCost.id,
        details: 'Updated cost record: ${updatedCost.serviceName}',
      );

      notifyListeners();
    }
  }

  Future<void> deleteCost(String id) async {
    final cost = _costs.firstWhere((c) => c.id == id);
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _costs.removeWhere((c) => c.id == id);
    await _localDb.deleteCostEntry(id);
    try {
      await _api.deleteCost(clinicId: clinicId, costId: id);
    } catch (e) {
      debugPrint('CostProvider: delete failed for $id: $e');
    }
    syncCostsRemote();

    _logProvider?.addLog(
      action: 'delete',
      entityType: 'cost',
      entityId: id,
      details: 'Deleted cost record: ${cost.serviceName}',
    );

    notifyListeners();
  }

  List<Cost> getCostsForPatient(String patientId) {
    return _costs.where((c) => c.patientId == patientId).toList();
  }

  double getTotalAmountForPatient(String patientId) {
    return getCostsForPatient(patientId).fold(0, (sum, item) => sum + item.totalAmount);
  }

  double getPaidAmountForPatient(String patientId) {
    return getCostsForPatient(patientId).fold(0, (sum, item) => sum + item.paidAmount);
  }

  double getRemainingAmountForPatient(String patientId) {
    return getTotalAmountForPatient(patientId) - getPaidAmountForPatient(patientId);
  }

  double getTotalIncomeByDepartment(String department) {
    return _costs
        .where((c) => c.department == department)
        .fold(0, (sum, item) => sum + item.totalAmount);
  }

  double getPaidIncomeByDepartment(String department, {DateTime? start, DateTime? end}) {
    return _costs
        .where((c) {
          bool match = c.department == department;
          if (start != null && c.date.isBefore(start)) match = false;
          if (end != null && c.date.isAfter(end)) match = false;
          return match;
        })
        .fold(0, (sum, item) => sum + item.paidAmount);
  }

  double getDeviceIncomeByDepartment(String department, {DateTime? start, DateTime? end}) {
    return _costs
        .where((c) {
          bool match = c.department == department && c.isDevice;
          if (start != null && c.date.isBefore(start)) match = false;
          if (end != null && c.date.isAfter(end)) match = false;
          return match;
        })
        .fold(0, (sum, item) => sum + item.paidAmount);
  }

  double getMaterialIncomeByDepartment(String department, {DateTime? start, DateTime? end}) {
    return _costs
        .where((c) {
          bool match = c.department == department && c.isMaterial;
          if (start != null && c.date.isBefore(start)) match = false;
          if (end != null && c.date.isAfter(end)) match = false;
          return match;
        })
        .fold(0, (sum, item) => sum + item.paidAmount);
  }

  Map<String, double> getStaffIncomeBreakdown({DateTime? start, DateTime? end}) {
    final Map<String, double> breakdown = {};
    for (var c in _costs) {
      if (start != null && c.date.isBefore(start)) continue;
      if (end != null && c.date.isAfter(end)) continue;

      if (c.doctorId != null) {
        breakdown[c.doctorId!] = (breakdown[c.doctorId!] ?? 0) + c.paidAmount;
      }
      if (c.technicianId != null) {
        breakdown[c.technicianId!] = (breakdown[c.technicianId!] ?? 0) + c.paidAmount;
      }
    }
    return breakdown;
  }

  double getTodayRevenue() {
    final now = DateTime.now();
    return _costs.where((c) =>
      c.date.year == now.year &&
      c.date.month == now.month &&
      c.date.day == now.day
    ).fold(0.0, (sum, c) => sum + c.paidAmount);
  }

  bool _settingsLoaded = false;
  bool get settingsLoaded => _settingsLoaded;

  // Settings
  Future<void> loadSettings() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    _currency = prefs.getString('currency_symbol_$clinicId') ?? 'USD';
    _settingsLoaded = true;
    notifyListeners();
  }

  Future<void> setCurrency(String symbol) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    debugPrint('CostProvider: Setting currency to $symbol');
    _currency = symbol;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('currency_symbol_$clinicId', symbol);
      debugPrint('CostProvider: Saved currency to SharedPreferences');
    } catch (e) {
      debugPrint('CostProvider: Error saving currency: $e');
    }
    notifyListeners();
  }

  Future<void> syncToRouter(dynamic routerProvider, String userId) async {
    if (routerProvider == null || !routerProvider.isConnected) return;

    try {
      final router = routerProvider;
      final tempDir = await getTemporaryDirectory();
      final jsonFile = File('${tempDir.path}/costs_$userId.json');
      await jsonFile.writeAsString(jsonEncode(_costs.map((item) => item.toJson()).toList()));

      await router.uploadFileToPath(jsonFile, 'clinic/data/$userId/costs.json');
    } catch (e) {
      debugPrint('Sync Costs Error: $e');
    }
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    super.dispose();
  }
}
