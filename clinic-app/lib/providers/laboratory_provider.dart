import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lab_test.dart';
import '../models/lab_group.dart';
import '../models/lab_request.dart';
import '../data/lab_data.dart';
import '../services/clinic_system_api_service.dart';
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

  final ClinicSystemApiService _api = ClinicSystemApiService();
  StreamSubscription? _requestsSub;

  LaboratoryProvider() {
    // _loadData(); // Replaced by _loadTests() called in updateCurrentUser
    // _loadGroups(); // Replaced by _loadGroups() called in updateCurrentUser
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  /// clinic-system has no realtime push yet — re-fetching via
  /// `syncWithCloudBidirectional`/`_loadData` is how this provider stays
  /// current with other devices for now, same documented gap as
  /// patients/prescriptions/queue.
  void _initRequestCloudListener() {
    _requestsSub?.cancel();
  }

  void _initTestsCloudListener() {
    _testsSub?.cancel();
  }

  void _initGroupsCloudListener() {
    _groupsSub?.cancel();
  }

  Future<void> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;
    if (!_api.isLoggedIn) return;

    _isLoading = true;
    notifyListeners();
    try {
      // Requests
      final rawRequests = await _api.listLabRequests(clinicId);
      final Set<String> serverRequestIds = {};
      for (var raw in rawRequests) {
        final serverRequest = LabRequest.fromMap(ClinicSystemApiService.labRequestResponseToJson(raw));
        serverRequestIds.add(serverRequest.id);
        final idx = _requests.indexWhere((pr) => pr.id == serverRequest.id);
        if (idx == -1) _requests.add(serverRequest); else _requests[idx] = serverRequest;
      }
      _requests.sort((a, b) => b.date.compareTo(a.date));
      notifyListeners();

      for (var r in _requests) {
        if (!serverRequestIds.contains(r.id)) {
          final reqToSync = r.clinicId.isEmpty ? r.copyWith(clinicId: clinicId) : r;
          try {
            await _api.createLabRequest(clinicId: clinicId, requestJson: reqToSync.toMap());
          } catch (e) {
            debugPrint('LaboratoryProvider: push failed for request ${r.id}: $e');
          }
        }
      }

      // Tests (simplified: server wins on pull, local pushes if missing)
      final rawTests = await _api.listLabTests(clinicId);
      final Set<String> serverTestIds = {};
      for (var raw in rawTests) {
        final item = LabTest.fromMap(ClinicSystemApiService.labTestResponseToJson(raw));
        serverTestIds.add(item.id);
        final idx = _tests.indexWhere((t) => t.id == item.id);
        if (idx == -1) _tests.add(item); else _tests[idx] = item;
      }
      for (var t in _tests) {
        if (!serverTestIds.contains(t.id)) {
          final tWithClinic = t.clinicId.isEmpty ? t.copyWith(clinicId: clinicId) : t;
          try {
            await _api.createLabTest(clinicId: clinicId, testJson: tWithClinic.toMap());
          } catch (e) {
            debugPrint('LaboratoryProvider: push failed for test ${t.id}: $e');
          }
        }
      }

      // Groups (same simplified strategy)
      final rawGroups = await _api.listLabGroups(clinicId);
      final Set<String> serverGroupIds = {};
      for (var raw in rawGroups) {
        final item = LabGroup.fromMap(ClinicSystemApiService.labGroupResponseToJson(raw));
        serverGroupIds.add(item.id);
        final idx = _groups.indexWhere((g) => g.id == item.id);
        if (idx == -1) _groups.add(item); else _groups[idx] = item;
      }
      for (var g in _groups) {
        if (!serverGroupIds.contains(g.id)) {
          final gWithClinic = g.clinicId.isEmpty ? g.copyWith(clinicId: clinicId) : g;
          try {
            await _api.createLabGroup(clinicId: clinicId, groupJson: gWithClinic.toMap());
          } catch (e) {
            debugPrint('LaboratoryProvider: push failed for group ${g.id}: $e');
          }
        }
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
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final testWithClinic = test.copyWith(clinicId: clinicId);
    _tests.add(testWithClinic);
    await _localDb.saveMasterData('lab_tests', testWithClinic.toMap(), isSynced: false);
    try {
      await _api.createLabTest(clinicId: clinicId, testJson: testWithClinic.toMap());
    } catch (e) {
      debugPrint('LaboratoryProvider: create test failed for ${test.id}: $e');
    }
    notifyListeners();
  }

  Future<void> updateTest(LabTest test) async {
    final index = _tests.indexWhere((t) => t.id == test.id);
    if (index != -1) {
      _tests[index] = test;
      await _localDb.saveMasterData('lab_tests', test.toMap(), isSynced: false);
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updateLabTest(clinicId: clinicId, testId: test.id, testJson: test.toMap());
      } catch (e) {
        debugPrint('LaboratoryProvider: update test failed for ${test.id}: $e');
      }
      notifyListeners();
    }
  }

  Future<void> deleteTest(String id) async {
    _tests.removeWhere((t) => t.id == id);
    await _localDb.deleteMasterData('lab_tests', id);
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteLabTest(clinicId: clinicId, testId: id);
    } catch (e) {
      debugPrint('LaboratoryProvider: delete test failed for $id: $e');
    }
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
    try {
      await _api.createLabGroup(clinicId: clinicId, groupJson: groupWithClinic.toMap());
    } catch (e) {
      debugPrint('LaboratoryProvider: create group failed for ${group.id}: $e');
    }
    notifyListeners();
  }

  Future<void> updateGroup(LabGroup group) async {
    final index = _groups.indexWhere((g) => g.id == group.id);
    if (index != -1) {
      _groups[index] = group;
      await _localDb.saveMasterData('lab_groups', group.toMap(), isSynced: false);
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updateLabGroup(clinicId: clinicId, groupId: group.id, groupJson: group.toMap());
      } catch (e) {
        debugPrint('LaboratoryProvider: update group failed for ${group.id}: $e');
      }
      notifyListeners();
    }
  }

  Future<void> deleteGroup(String id) async {
    _groups.removeWhere((g) => g.id == id);
    await _localDb.deleteMasterData('lab_groups', id);
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteLabGroup(clinicId: clinicId, groupId: id);
    } catch (e) {
      debugPrint('LaboratoryProvider: delete group failed for $id: $e');
    }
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

    try {
      await _localDb.saveLabRequest(requestWithClinic.toMap(), isSynced: false);
      await _api.createLabRequest(clinicId: clinicId, requestJson: requestWithClinic.toMap());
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
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      await _api.updateLabRequest(clinicId: clinicId, requestId: request.id, requestJson: request.toMap());
    } catch (e) {
      debugPrint('Error updating lab request: $e');
    }
  }

  Future<void> deleteRequest(String id) async {
    try {
      await _localDb.deleteLabRequest(id);
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      await _api.deleteLabRequest(clinicId: clinicId, requestId: id);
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
        try {
          await _api.createLabTest(clinicId: clinicId, testJson: testToSync.toMap());
        } catch (e) {
          debugPrint('LaboratoryProvider: restore test failed for ${test.id}: $e');
        }
      }
      // Restore Groups
      for (var group in LabData.initialGroups) {
        final groupToSync = group.copyWith(clinicId: clinicId);
        try {
          await _api.createLabGroup(clinicId: clinicId, groupJson: groupToSync.toMap());
        } catch (e) {
          debugPrint('LaboratoryProvider: restore group failed for ${group.id}: $e');
        }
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
