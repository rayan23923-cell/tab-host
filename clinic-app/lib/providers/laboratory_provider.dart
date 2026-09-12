import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lab_test.dart';
import '../models/lab_group.dart';
import '../models/lab_request.dart';
import '../data/lab_data.dart';
import '../services/firebase_sync_service.dart';
import 'dart:async';
import '../models/clinic_user.dart';
import '../services/local_db_service.dart';

class LaboratoryProvider with ChangeNotifier {
  final LocalDbService _localDb = LocalDbService();
  List<LabTest> _tests = [];
  List<LabRequest> _requests = [];
  bool _isLoading = false;
  ClinicUser? _currentUser;
  StreamSubscription? _testsSub;
  StreamSubscription? _groupsSub;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _requests.clear();
      _tests.clear();
      _groups.clear();
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null) {
         _loadData();
         if (clinicId != 'main_clinic') {
           _initRequestCloudListener();
           _initTestsCloudListener();
           _initGroupsCloudListener();
           syncWithCloudBidirectional();
         }
      } else {
         debugPrint('LaboratoryProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  Future<void> _loadData() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null) return;
    
    _isLoading = true;
    notifyListeners();
    
    try {
      // 1. Load Requests
      final localRequests = await _localDb.getLabRequests(clinicId);
      if (localRequests.isNotEmpty) {
        _requests = localRequests.map((item) => LabRequest.fromMap(item)).toList();
        _requests.sort((a, b) => b.date.compareTo(a.date));
      }

      // 2. Load Tests (Pre-populate if empty)
      bool testsEmpty = await _localDb.isTableEmpty('lab_tests', clinicId: clinicId);
      if (testsEmpty && clinicId != 'main_clinic') {
        debugPrint('LaboratoryProvider: SQLite tests empty, pre-populating...');
        for (var t in LabData.allTests) {
          final tForClinic = t.copyWith(clinicId: clinicId);
          await _localDb.saveMasterData('lab_tests', tForClinic.toMap(), isSynced: false);
        }
      }
      final localTests = await _localDb.getMasterData('lab_tests', clinicId);
      _tests = localTests.map((e) => LabTest.fromMap(e)).toList();
      
      // MIGRATION / RESTORE: Ensure all preserved LabData tests exist and have default prices
      bool testsChanged = false;
      for (var initial in LabData.allTests) {
        final index = _tests.indexWhere((t) => t.id == initial.id);
        if (index != -1) {
          // Sync price/metadata from preserved data
          _tests[index] = _tests[index].copyWith(
            price: initial.price,
            department: initial.department,
          );
          await _localDb.saveMasterData('lab_tests', _tests[index].toMap(), isSynced: false);
        } else {
          // Add missing test
          final tForClinic = initial.copyWith(clinicId: clinicId);
          _tests.add(tForClinic);
          await _localDb.saveMasterData('lab_tests', tForClinic.toMap(), isSynced: false);
          testsChanged = true;
        }
      }

      // 3. Load Groups (Pre-populate if empty)
      bool groupsEmpty = await _localDb.isTableEmpty('lab_groups', clinicId: clinicId);
      if (groupsEmpty && clinicId != 'main_clinic') {
        debugPrint('LaboratoryProvider: SQLite groups empty, pre-populating...');
        for (var g in LabData.initialGroups) {
          final gForClinic = g.copyWith(clinicId: clinicId);
          await _localDb.saveMasterData('lab_groups', gForClinic.toMap(), isSynced: false);
        }
      }
      final localGroups = await _localDb.getMasterData('lab_groups', clinicId);
      _groups = localGroups.map((e) => LabGroup.fromMap(e)).toList();
      
      // RESTORE: Ensure all preserved LabData groups exist
      for (var initial in LabData.initialGroups) {
        final index = _groups.indexWhere((g) => g.id == initial.id);
        if (index != -1) {
          _groups[index] = _groups[index].copyWith(
            testIds: initial.testIds,
            price: initial.price,
          );
          await _localDb.saveMasterData('lab_groups', _groups[index].toMap(), isSynced: false);
        } else {
          final gForClinic = initial.copyWith(clinicId: clinicId);
          _groups.add(gForClinic);
          await _localDb.saveMasterData('lab_groups', gForClinic.toMap(), isSynced: false);
        }
      }

    } catch (e) {
      debugPrint('LaboratoryProvider: Error in _loadData: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadLocalRequests() async {
    // This method is now integrated into _loadData
    await _loadData();
  }
  
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  StreamSubscription? _requestsSub;

  LaboratoryProvider() {
    // _loadData(); // Replaced by _loadTests() called in updateCurrentUser
    // _loadGroups(); // Replaced by _loadGroups() called in updateCurrentUser
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRequestCloudListener() {
    _requestsSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('LaboratoryProvider: Skipping cloud listener (No Auth/Clinic)');
      return;
    }
    _requestsSub = _firebaseSync.getCollectionStream(
      'lab_requests',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        _requests = data.map((item) => LabRequest.fromMap(item as Map<String, dynamic>)).toList();
        _requests.sort((a, b) => b.date.compareTo(a.date));
        
        // Save to local cache
        for (var r in _requests) {
          _localDb.saveLabRequest(r.toMap(), isSynced: true);
        }
        
        // Deletion Reconciliation
        final cloudIds = _requests.map((r) => r.id).toList();
        _localDb.reconcileClinicalData('lab_requests', clinicId, cloudIds);
        
        notifyListeners();
      } else {
        _requests = [];
        notifyListeners();
      }
    }, onError: (e) => debugPrint('LaboratoryProvider: Request stream error: $e'));
  }

  void _initTestsCloudListener() {
    _testsSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || FirebaseAuth.instance.currentUser == null) return;

    _testsSub = _firebaseSync.getCollectionStream(
      'lab_tests',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<LabTest> cloudTests = data.map((item) => LabTest.fromMap(item as Map<String, dynamic>)).toList();
        _tests = cloudTests;
        
        // Save to SQLite
        for (var t in cloudTests) {
          _localDb.saveMasterData('lab_tests', t.toMap(), isSynced: true);
        }
        
        // Reconciliation
        _localDb.reconcileMasterData('lab_tests', clinicId, cloudTests.map((e) => e.id).toList());
        
        notifyListeners();
      } else {
        if (_tests.isEmpty) {
          restoreDefaults();
        }
      }
    });
  }

  void _initGroupsCloudListener() {
    _groupsSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || FirebaseAuth.instance.currentUser == null) return;

    _groupsSub = _firebaseSync.getCollectionStream(
      'lab_groups',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<LabGroup> cloudGroups = data.map((item) => LabGroup.fromMap(item as Map<String, dynamic>)).toList();
        _groups = cloudGroups;
        
        // Save to SQLite
        for (var g in cloudGroups) {
          _localDb.saveMasterData('lab_groups', g.toMap(), isSynced: true);
        }
        
        // Reconciliation
        _localDb.reconcileMasterData('lab_groups', clinicId, cloudGroups.map((e) => e.id).toList());
        
        notifyListeners();
      } else {
        if (_groups.isEmpty) {
          restoreDefaults();
        }
      }
    });
  }

  Future<void> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    _isLoading = true;
    notifyListeners();
    try {
      final cloudData = await _firebaseSync.fetchCollection('lab_requests', clinicId: clinicId);
      final Set<String> cloudIds = {};
      if (cloudData != null) {
        final all = cloudData.map((item) => LabRequest.fromMap(item)).toList();
        for (var r in all) {
          cloudIds.add(r.id);
          final idx = _requests.indexWhere((pr) => pr.id == r.id);
          if (idx == -1) _requests.add(r); else _requests[idx] = r;
        }
        _requests.sort((a, b) => b.date.compareTo(a.date));
        notifyListeners();
      }

      // Reconciliation for requests
      _localDb.reconcileClinicalData('lab_requests', clinicId, cloudIds.toList());

      // Push local requests
      for (var r in _requests) {
        if (!cloudIds.contains(r.id)) {
          final reqToSync = r.clinicId.isEmpty ? r.copyWith(clinicId: clinicId) : r;
          await _firebaseSync.syncData('lab_requests', r.id, reqToSync.toMap());
        }
      }
      
      // Also Sync Tests and Groups Bidirectionally (simplified: Cloud wins on pull, Local pushes if missing)
      final cloudTests = await _firebaseSync.fetchCollection('lab_tests', clinicId: clinicId);
      if (cloudTests != null) {
        final items = cloudTests.map((e) => LabTest.fromMap(e)).toList();
        for (var item in items) {
           final idx = _tests.indexWhere((t) => t.id == item.id);
           if (idx == -1) _tests.add(item); else _tests[idx] = item;
        }
      }
      for (var t in _tests) {
         final tWithClinic = t.clinicId.isEmpty ? t.copyWith(clinicId: clinicId) : t;
         await _firebaseSync.syncData('lab_tests', t.id, tWithClinic.toMap());
      }

      final cloudGroups = await _firebaseSync.fetchCollection('lab_groups', clinicId: clinicId);
      if (cloudGroups != null) {
        final items = cloudGroups.map((e) => LabGroup.fromMap(e)).toList();
        for (var item in items) {
           final idx = _groups.indexWhere((g) => g.id == item.id);
           if (idx == -1) _groups.add(item); else _groups[idx] = item;
        }
      }
      for (var g in _groups) {
         final gWithClinic = g.clinicId.isEmpty ? g.copyWith(clinicId: clinicId) : g;
         await _firebaseSync.syncData('lab_groups', g.id, gWithClinic.toMap());
      }

    } catch (e) {
      debugPrint('LaboratoryProvider Sync Error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _requestsSub?.cancel();
    _testsSub?.cancel();
    _groupsSub?.cancel();
    super.dispose();
  }

  // Filter State
  String _searchQuery = '';
  String _selectedDepartment = 'All';
  String _selectedSex = 'All';
  DateTime? _filterDate;

  List<LabTest> get tests => _tests;
  List<LabRequest> get requests => _requests;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String get selectedDepartment => _selectedDepartment;
  String get selectedSex => _selectedSex;
  DateTime? get filterDate => _filterDate;



  // --- Data Loading & Persistence ---

  Future<void> _loadTests() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _isLoading = true;
    notifyListeners();

    try {
      final localData = await _localDb.getMasterData('lab_tests', clinicId);
      if (localData.isNotEmpty) {
        _tests = localData.map((e) => LabTest.fromMap(e)).toList();
        
        // Merge new tests from LabData if not present
        bool addedNew = false;
        for (var seedTest in LabData.allTests) {
           if (!_tests.any((t) => t.id == seedTest.id)) {
             _tests.add(seedTest);
             addedNew = true;
           }
        }
        if (addedNew) {
          for (var t in _tests) {
            await _localDb.saveMasterData('lab_tests', t.toMap(), isSynced: false);
          }
        }

      } else {
        // Initial Seed
        _tests = List.from(LabData.allTests);
        for (var t in _tests) {
          await _localDb.saveMasterData('lab_tests', t.toMap(), isSynced: false);
        }
      }
    } catch (e) {
      debugPrint('Error loading lab tests: $e');
      // Fallback
      _tests = List.from(LabData.allTests);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _saveTests() async {
    // Handled by individual saveMasterData calls
  }

  // --- CRUD Operations ---

  Future<void> addTest(LabTest test) async {
    // Laboratory tests/groups are shared/global for now, 
    // but we might want to isolate them if we allow clinics to add custom ones.
    // For now, we keep them in local storage and sync to cloud.
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final testWithClinic = test.copyWith(clinicId: clinicId);
    _tests.add(testWithClinic);
    await _localDb.saveMasterData('lab_tests', testWithClinic.toMap(), isSynced: false);
    await _firebaseSync.syncData('lab_tests', test.id, testWithClinic.toMap());
    notifyListeners();
  }

  Future<void> updateTest(LabTest test) async {
    final index = _tests.indexWhere((t) => t.id == test.id);
    if (index != -1) {
      _tests[index] = test;
      await _localDb.saveMasterData('lab_tests', test.toMap(), isSynced: false);
      await _firebaseSync.syncData('lab_tests', test.id, test.toMap());
      notifyListeners();
    }
  }

  Future<void> deleteTest(String id) async {
    _tests.removeWhere((t) => t.id == id);
    await _localDb.deleteMasterData('lab_tests', id);
    await _firebaseSync.deleteData('lab_tests', id);
    notifyListeners();
  }

  Future<void> renameDepartment(String oldName, String newName) async {
    bool changed = false;
    for (var i = 0; i < _tests.length; i++) {
      if (_tests[i].department == oldName) {
        _tests[i] = _tests[i].copyWith(department: newName);
        await _localDb.saveMasterData('lab_tests', _tests[i].toMap(), isSynced: false); // Save each updated test
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> deleteDepartment(String deptName) async {
    _tests.removeWhere((t) => t.department == deptName);
    // Note: Deleting by department means deleting multiple tests.
    // LocalDbService.deleteMasterData is by ID, so we'd need to iterate or add a new method.
    // For now, just removing from _tests and letting sync handle reconciliation.
    // Or, if we want to delete from local DB immediately, we'd need to get IDs first.
    // For simplicity, we'll rely on reconciliation or individual deletes.
    notifyListeners();
  }

  // --- Filters ---

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setDepartment(String dept) {
    _selectedDepartment = dept;
    notifyListeners();
  }

  void setSex(String sex) {
    _selectedSex = sex;
    notifyListeners();
  }

  void setFilterDate(DateTime? date) {
    _filterDate = date;
    notifyListeners();
  }

  bool _isSameDay(DateTime d1, DateTime d2) {
    return d1.year == d2.year && d1.month == d2.month && d1.day == d2.day;
  }

  List<LabRequest> _filterRequests(List<LabRequest> source) {
    if (_filterDate == null) return source;
    return source.where((r) => _isSameDay(r.date, _filterDate!)).toList();
  }

  // --- Computed Properties ---

  List<String> get departments {
    final depts = _tests.map((e) => e.department).toSet().toList();
    depts.sort();
    return ['All', ...depts];
  }

  List<LabTest> get filteredTests {
    return _tests.where((test) {
      final matchesSearch = test.name.toLowerCase().contains(_searchQuery.toLowerCase()) || 
                            test.id.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesDept = _selectedDepartment == 'All' || test.department == _selectedDepartment;
      
      return matchesSearch && matchesDept;
    }).toList();
  }

  Map<String, List<LabTest>> getTestsByDepartment() {
    final Map<String, List<LabTest>> grouped = {};
    for (var test in filteredTests) {
      if (!grouped.containsKey(test.department)) {
        grouped[test.department] = [];
      }
      grouped[test.department]!.add(test);
    }
    // Sort keys if needed, though Maps preserve insertion order often, we might want alphabetical
    final sortedKeys = grouped.keys.toList()..sort();
    return Map.fromEntries(sortedKeys.map((key) => MapEntry(key, grouped[key]!)));
  }

  double getTestsTotal(List<String> testIds) {
    double total = 0;
    for (var id in testIds) {
      final test = _tests.firstWhere((t) => t.id == id, orElse: () => LabTest(id: '', name: '', department: ''));
      total += test.price;
    }
    return total;
  }

  // --- Lab Groups & Offers ---
  
  List<LabGroup> _groups = [];
  List<LabGroup> get groups => _groups.where((g) {
    return g.type == 'group' && (
      g.name.toLowerCase().contains(_searchQuery.toLowerCase()) || 
      g.description.toLowerCase().contains(_searchQuery.toLowerCase())
    );
  }).toList();

  List<LabGroup> get offers => _groups.where((g) {
    return g.type == 'offer' && (
      g.name.toLowerCase().contains(_searchQuery.toLowerCase()) || 
      g.description.toLowerCase().contains(_searchQuery.toLowerCase())
    );
  }).toList();

  Future<void> _loadGroups() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final localData = await _localDb.getMasterData('lab_groups', clinicId);

      if (localData.isNotEmpty) {
        _groups = localData.map((e) => LabGroup.fromMap(e)).toList();
        
        // Merge Initial Groups
        bool addedNew = false;
        if (LabData.initialGroups.isNotEmpty) {
           for (var seedGroup in LabData.initialGroups) {
             if (!_groups.any((g) => g.id == seedGroup.id)) {
               _groups.add(seedGroup);
               addedNew = true;
             }
           }
        }
        if (addedNew) {
          for (var g in _groups) {
            await _localDb.saveMasterData('lab_groups', g.toMap(), isSynced: false);
          }
        }

        notifyListeners();
      } else {
         // Initial Seed for Groups
         if (LabData.initialGroups.isNotEmpty) {
           _groups = List.from(LabData.initialGroups);
           for (var g in _groups) {
             await _localDb.saveMasterData('lab_groups', g.toMap(), isSynced: false);
           }
           notifyListeners();
         }
      }
    } catch (e) {
      debugPrint('Error loading lab groups: $e');
    }
  }

  Future<void> _saveGroups() async {
    // Handled by individual saveMasterData calls
  }

  Future<void> addGroup(LabGroup group) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final groupWithClinic = group.copyWith(clinicId: clinicId);
    _groups.add(groupWithClinic);
    await _localDb.saveMasterData('lab_groups', groupWithClinic.toMap(), isSynced: false);
    await _firebaseSync.syncData('lab_groups', group.id, groupWithClinic.toMap());
    notifyListeners();
  }

  Future<void> updateGroup(LabGroup group) async {
    final index = _groups.indexWhere((g) => g.id == group.id);
    if (index != -1) {
      _groups[index] = group;
      await _localDb.saveMasterData('lab_groups', group.toMap(), isSynced: false);
      await _firebaseSync.syncData('lab_groups', group.id, group.toMap());
      notifyListeners();
    }
  }

  Future<void> deleteGroup(String id) async {
    _groups.removeWhere((g) => g.id == id);
    await _localDb.deleteMasterData('lab_groups', id);
    await _firebaseSync.deleteData('lab_groups', id);
    notifyListeners();
  }

  // --- Lab Requests ---



  List<LabRequest> get pendingRequests => _filterRequests(_requests.where((r) => r.status == 'pending').toList());
  List<LabRequest> get completedRequests => _filterRequests(_requests.where((r) => r.status == 'completed').toList());

  // Unfiltered lists for Accountant and other screens
  List<LabRequest> get allPendingRequests => _requests.where((r) => r.status == 'pending').toList();
  List<LabRequest> get allCompletedRequests => _requests.where((r) => r.status == 'completed').toList();

  Future<void> _loadRequests() async {
    // Migrated to _loadLocalRequests
  }

  Future<void> _saveRequests() async {
    // Migrated to individual saveLabRequest calls
  }

  Future<void> addRequest(LabRequest request) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final requestWithClinic = request.copyWith(clinicId: clinicId);
    // Local update
    final index = _requests.indexWhere((r) => r.id == request.id);
    if (index == -1) {
      _requests.insert(0, requestWithClinic);
    } else {
      _requests[index] = requestWithClinic;
    }
    notifyListeners();
    
    // Cloud Sync
    try {
      await _localDb.saveLabRequest(requestWithClinic.toMap(), isSynced: false);
      await _firebaseSync.syncData('lab_requests', request.id, requestWithClinic.toMap());
    } catch (e) {
      debugPrint('Error syncing lab request: $e');
    }
  }

  Future<void> updateRequest(LabRequest request) async {
    // Optimistic local update
    final index = _requests.indexWhere((r) => r.id == request.id);
    if (index != -1) {
      _requests = List.from(_requests); // Create new list to ensure change detection
      _requests[index] = request;
      notifyListeners();
    }

    try {
      await _localDb.saveLabRequest(request.toMap(), isSynced: false);
      await _firebaseSync.syncData('lab_requests', request.id, request.toMap());
    } catch (e) {
      debugPrint('Error updating lab request: $e');
    }
  }

  Future<void> deleteRequest(String id) async {
    try {
      await _localDb.deleteLabRequest(id);
      await _firebaseSync.deleteData('lab_requests', id);
      notifyListeners();
    } catch (e) {
      debugPrint('Error deleting lab request: $e');
    }
  }

  Future<void> sendToAccountant(LabRequest request) async {
    final updated = request.copyWith(sentToAccountant: true);
    await updateRequest(updated);
  }

  Future<void> updatePaymentStatus(LabRequest request, String status, {double? amount}) async {
    final updated = request.copyWith(paymentStatus: status, paidAmount: amount);
    await updateRequest(updated);
    notifyListeners();
  }

  Future<void> completeRequest(LabRequest request, {required Map<String, String> results, String? notes, String? sampleType}) async {
    final updated = request.copyWith(
      status: 'completed',
      results: results,
      technicianNotes: notes,
      sampleType: sampleType,
      sentToAccountant: true, // Automatically send to accountant
    );
    await updateRequest(updated);
  }

  Future<void> restoreDefaults() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('LaboratoryProvider: Restoring default Lab Tests and Groups...');
      // Restore Tests
      for (var test in LabData.allTests) {
        final testToSync = test.copyWith(clinicId: clinicId);
        await _firebaseSync.syncData('lab_tests', testToSync.id, testToSync.toMap());
      }
      // Restore Groups
      for (var group in LabData.initialGroups) {
        final groupToSync = group.copyWith(clinicId: clinicId);
        await _firebaseSync.syncData('lab_groups', groupToSync.id, groupToSync.toMap());
      }
      debugPrint('LaboratoryProvider: Default Lab data restored.');
    } catch (e) {
      debugPrint('LaboratoryProvider: Error restoring defaults: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
