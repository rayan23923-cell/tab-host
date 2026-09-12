import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import '../models/cost.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import 'log_provider.dart';
import 'dart:async';
import '../models/clinic_user.dart';
import '../services/local_db_service.dart';
import 'package:firebase_auth/firebase_auth.dart';

class CostProvider with ChangeNotifier {
  final LocalDbService _localDb = LocalDbService();
  List<Cost> _costs = [];
  String _currency = 'USD';
  bool _isLoading = false;
  bool _hasMoreCosts = true;
  DocumentSnapshot? _lastCostSnapshot;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  LogProvider? _logProvider;
  StreamSubscription? _remoteSub;
  StreamSubscription? _costCloudSub;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _costs.clear(); // Clear old data if user/clinic changed
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadLocalCosts();
         loadSettings(); // Load local settings for the new clinic
         _initCostCloudListener();
         syncWithCloudBidirectional();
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
    fetchInitialCosts();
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

  void _initCostCloudListener() {
    _costCloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || FirebaseAuth.instance.currentUser == null) {
      debugPrint('CostProvider: Skipping cloud listener (No Auth/Clinic)');
      return;
    }
    _costCloudSub = _firebaseSync.getCollectionStream(
      'costs',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<Cost> cloudCosts = data.map((item) => Cost.fromJson(item as Map<String, dynamic>)).toList();
        
        // Merge with local state
        for (var c in cloudCosts) {
          final index = _costs.indexWhere((lc) => lc.id == c.id);
          if (index == -1) {
            _costs.add(c);
          } else {
            _costs[index] = c;
          }
        }
        _costs.sort((a, b) => b.date.compareTo(a.date));
        
        // Save to local cache
        for (var c in cloudCosts) {
          _localDb.saveCostEntry(c.toJson(), isSynced: true);
        }
        
        // Deletion Reconciliation
        final cloudIds = cloudCosts.map((c) => c.id).toList();
        _localDb.reconcileClinicalData('cost_entries', clinicId, cloudIds);
        
        notifyListeners();
      }
    }, onError: (e) => debugPrint('CostProvider: Cloud listener error: $e'));
  }

  Future<void> fetchInitialCosts() async {
    if (_isLoading && _costs.isNotEmpty) return;
    _isLoading = true;
    _hasMoreCosts = true;
    _lastCostSnapshot = null;
    notifyListeners();

    await _fetchCosts();
  }

  Future<void> fetchMoreCosts() async {
    if (_isLoading || !_hasMoreCosts) return;
    _isLoading = true;
    notifyListeners();

    await _fetchCosts();
  }

  Future<void> _fetchCosts() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'costs',
        limit: 30, // Larger limit for costs as they are smaller and numerous
        startAfter: _lastCostSnapshot,
        orderByField: 'date',
        descending: true,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newCosts = snapshot.docs.map((doc) => Cost.fromJson(doc.data())).toList();
        
        for (var c in newCosts) {
          final index = _costs.indexWhere((lc) => lc.id == c.id);
          if (index == -1) {
            _costs.add(c);
          } else {
            _costs[index] = c;
          }
        }
        _costs.sort((a, b) => b.date.compareTo(a.date));
        
        _lastCostSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 30) {
          _hasMoreCosts = false;
        }
        
        // Save to local cache
        for (var c in newCosts) {
          _localDb.saveCostEntry(c.toJson(), isSynced: true);
        }
        
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error fetching costs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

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
      final cloudData = await _firebaseSync.fetchCollection(
        'costs',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('CostProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudCost = Cost.fromJson(item);
         cloudIds.add(cloudCost.id);
         
         final index = _costs.indexWhere((c) => c.id == cloudCost.id);
         if (index == -1) {
           _costs.add(cloudCost);
           pulled++;
         } else {
           _costs[index] = cloudCost;
         }
         _localDb.saveCostEntry(cloudCost.toJson(), isSynced: true);
      }
      
      for (var c in _costs) {
        if (!cloudIds.contains(c.id)) {
          final costToSync = c.clinicId.isEmpty ? c.copyWith(clinicId: clinicId) : c;
          await _firebaseSync.syncData('costs', c.id, costToSync.toJson());
          pushed++;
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
    await _firebaseSync.syncData('costs', cost.id, costWithClinic.toJson());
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
      _firebaseSync.syncData('costs', updatedCost.id, updatedCost.toJson());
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
    _costs.removeWhere((c) => c.id == id);
    await _localDb.deleteCostEntry(id);
    _firebaseSync.deleteData('costs', id);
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
    _costCloudSub?.cancel();
    super.dispose();
  }
}
