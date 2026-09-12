import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:async';
import '../models/xray_request.dart';
import '../models/xray_type.dart';
import '../data/xray_data.dart';
import '../services/firebase_sync_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/clinic_user.dart';

import '../services/local_db_service.dart';
import 'dart:io';

class XRayProvider with ChangeNotifier {
  final LocalDbService _localDb = LocalDbService();
  List<XRayType> _xrayTypes = [];
  List<XRayRequest> _pendingRequests = [];
  List<XRayRequest> _completedRequests = [];
  bool _isLoading = false;
  ClinicUser? _currentUser;
  StreamSubscription? _typesSub;
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _pendingRequests.clear();
      _completedRequests.clear();
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null) {
         _loadData();
         if (clinicId != 'main_clinic') {
           _initRequestCloudListener();
           _initTypesCloudListener();
           syncWithCloudBidirectional();
         }
      } else {
         debugPrint('XRayProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  Future<void> _loadLocalRequests() async {
    // This method is now integrated into _loadData and will be removed or refactored
    // For now, keeping it as a placeholder if other parts of the code still call it.
    // The instruction implies _loadData will handle this.
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null) return;
    
    _isLoading = true;
    notifyListeners();
    
    try {
      final localData = await _localDb.getXRayRequests(clinicId);
      if (localData.isNotEmpty) {
        final all = localData.map((item) => XRayRequest.fromJson(item)).toList();
        _pendingRequests = all.where((r) => r.status == 'pending').toList();
        _completedRequests = all.where((r) => r.status == 'completed').toList();
        _pendingRequests.sort((a, b) => b.date.compareTo(a.date));
        _completedRequests.sort((a, b) => b.date.compareTo(a.date));
      }
    } catch (e) {
      debugPrint('XRayProvider: Error loading local requests: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  StreamSubscription? _requestSub; // Renamed from _requestSub to _requestsSub in instruction, but keeping original for consistency with other parts of the file.

  // Filter State
  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedModality = 'All';
  DateTime? _filterDate;

  List<XRayType> get xrayTypes => _xrayTypes;
  List<XRayRequest> get pendingRequests => _filterRequests(_pendingRequests);
  List<XRayRequest> get completedRequests => _filterRequests(_completedRequests);
  
  // Unfiltered lists for Accountant and other screens that manage ALL requests
  List<XRayRequest> get allPendingRequests => _pendingRequests;
  List<XRayRequest> get allCompletedRequests => _completedRequests;
  DateTime? get filterDate => _filterDate;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String get selectedCategory => _selectedCategory;
  String get selectedModality => _selectedModality;

  XRayProvider() {
    // _loadData() call moved to updateCurrentUser to ensure clinic context
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  // --- Data Loading & Persistence ---

  void _initRequestCloudListener() {
    _requestSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('XRayProvider: Skipping cloud listener (No Firebase Auth/Clinic context)');
      return;
    }

    _requestSub = _firebaseSync.getCollectionStream(
      'xray_requests',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final all = data.map((item) => XRayRequest.fromJson(item as Map<String, dynamic>)).toList();
        
        _pendingRequests = all.where((r) => r.status == 'pending').toList();
        _pendingRequests.sort((a, b) => b.date.compareTo(a.date));
        
        _completedRequests = all.where((r) => r.status == 'completed').toList();
        _completedRequests.sort((a, b) => b.date.compareTo(a.date));
        
        // Save to local cache
        for (var r in all) {
          _localDb.saveXRayRequest(r.toJson(), isSynced: true);
        }
        
        // Deletion Reconciliation: Remove local synced items that no longer exist in cloud
        final cloudIds = all.map((r) => r.id).toList();
        _localDb.reconcileClinicalData('xray_requests', clinicId, cloudIds);
        
        notifyListeners();
      } else {
        _pendingRequests = [];
        _completedRequests = [];
        notifyListeners();
      }
    },
      onError: (e) => debugPrint('XRayProvider: Request stream error: $e')
    );
  }

  void _initTypesCloudListener() {
    _typesSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || FirebaseAuth.instance.currentUser == null) return;

    _typesSub = _firebaseSync.getCollectionStream(
      'xray_types',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<XRayType> cloudTypes = data.map((item) => XRayType.fromMap(item as Map<String, dynamic>)).toList();
        _xrayTypes = cloudTypes;
        
        // Background Save to SQLite
        for (var t in cloudTypes) {
          _localDb.saveMasterData('xray_types', t.toMap(), isSynced: true);
        }
        
        // Reconciliation
        _localDb.reconcileMasterData('xray_types', clinicId, cloudTypes.map((e) => e.id).toList());
        
        notifyListeners();
      } else {
        // Automatically restore defaults if cloud is empty and local cache is empty
        if (_xrayTypes.isEmpty) {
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
       final cloudData = await _firebaseSync.fetchCollection('xray_requests', clinicId: clinicId);
       final Set<String> cloudIds = {};
       if (cloudData != null) {
          final all = cloudData.map((item) => XRayRequest.fromJson(item)).toList();
          for (var r in all) {
            cloudIds.add(r.id);
            if (r.status == 'pending') {
               final idx = _pendingRequests.indexWhere((pr) => pr.id == r.id);
               if (idx == -1) _pendingRequests.add(r); else _pendingRequests[idx] = r;
            } else {
               final idx = _completedRequests.indexWhere((cr) => cr.id == r.id);
               if (idx == -1) _completedRequests.add(r); else _completedRequests[idx] = r;
            }
          }
          _pendingRequests.sort((a, b) => b.date.compareTo(a.date));
          _completedRequests.sort((a, b) => b.date.compareTo(a.date));
          notifyListeners();
       }

       // Push
       final allLocal = [..._pendingRequests, ..._completedRequests];
       for (var r in allLocal) {
         if (!cloudIds.contains(r.id)) {
           final reqToSync = r.clinicId.isEmpty ? r.copyWith(clinicId: clinicId) : r;
           await _firebaseSync.syncData('xray_requests', r.id, reqToSync.toJson());
         }
       }
    } catch (e) {
      debugPrint('XRayProvider Sync Error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _requestSub?.cancel();
    _typesSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    _isLoading = true;
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    
    // Load Requests from SQLite
    try {
      final localRequests = await _localDb.getXRayRequests(clinicId);
      if (localRequests.isNotEmpty) {
        final all = localRequests.map((item) => XRayRequest.fromJson(item)).toList();
        _pendingRequests = all.where((r) => r.status == 'pending').toList();
        _completedRequests = all.where((r) => r.status == 'completed').toList();
        _pendingRequests.sort((a, b) => b.date.compareTo(a.date));
        _completedRequests.sort((a, b) => b.date.compareTo(a.date));
      } else {
        _pendingRequests = [];
        _completedRequests = [];
      }
    } catch (e) {
      debugPrint('XRayProvider: Error loading local requests in _loadData: $e');
      _pendingRequests = [];
      _completedRequests = [];
    }
    
    // Load Types from SQLite
    try {
      final localTypes = await _localDb.getMasterData('xray_types', clinicId);
      _xrayTypes = localTypes.map((item) => XRayType.fromMap(item)).toList();
      
      // RESTORE / MERGE: Ensure all preserved XRayData types exist and have default prices
      bool typesChanged = false;
      for (var initial in XRayData.initialXRayTypes) {
        final index = _xrayTypes.indexWhere((t) => t.id == initial.id);
        if (index != -1) {
          // Sync metadata from preserved data (Price, Modality, etc.)
          _xrayTypes[index] = _xrayTypes[index].copyWith(
            basePrice: initial.basePrice,
            reportPrice: initial.reportPrice,
            category: initial.category,
            modality: initial.modality,
          );
          await _localDb.saveMasterData('xray_types', _xrayTypes[index].toMap(), isSynced: false);
        } else {
          // Add missing type
          final tForClinic = initial.copyWith(clinicId: clinicId);
          _xrayTypes.add(tForClinic);
          await _localDb.saveMasterData('xray_types', tForClinic.toMap(), isSynced: false);
          typesChanged = true;
        }
      }
      
      if (typesChanged) {
        debugPrint('XRayProvider: Restored ${XRayData.initialXRayTypes.length} types to local catalog.');
      }
    } catch (e) {
      debugPrint('XRayProvider: Error loading xray types in _loadData: $e');
      _xrayTypes = List.from(XRayData.initialXRayTypes);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _saveData() async {
    // No longer saving everything to SharedPreferences as JSON string
    // Saving is now handled by individual _localDb.saveMasterData calls
    // when types are added/updated, or by the cloud listener.
  }

  // --- CRUD Operations ---

  Future<void> addXRayType(XRayType type) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final typeWithClinic = type.copyWith(clinicId: clinicId);
    _xrayTypes.add(typeWithClinic);
    await _localDb.saveMasterData('xray_types', typeWithClinic.toMap(), isSynced: false);
    await _firebaseSync.syncData('xray_types', type.id, typeWithClinic.toMap());
    notifyListeners();
  }

  Future<void> updateXRayType(XRayType type) async {
    final index = _xrayTypes.indexWhere((t) => t.id == type.id);
    if (index != -1) {
      _xrayTypes[index] = type;
      await _localDb.saveMasterData('xray_types', type.toMap(), isSynced: false);
      await _firebaseSync.syncData('xray_types', type.id, type.toMap());
      notifyListeners();
    }
  }

  Future<void> deleteXRayType(String id) async {
    _xrayTypes.removeWhere((t) => t.id == id);
    await _localDb.deleteMasterData('xray_types', id);
    await _firebaseSync.deleteData('xray_types', id);
    notifyListeners();
  }

  // --- Request Operations ---

  Future<void> sendToAccountant(XRayRequest request) async {
    final updated = request.copyWith(sentToAccountant: true);
    await updateRequest(updated);
  }

  Future<void> updatePaymentStatus(XRayRequest request, String status, {double? amount}) async {
    final updated = request.copyWith(paymentStatus: status, paidAmount: amount);
    await updateRequest(updated);
    notifyListeners();
  }

  Future<void> createRequest(XRayRequest request) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final requestWithClinic = request.copyWith(clinicId: clinicId);
    // Optimistic local update (though cloud listener will overwrite)
    _pendingRequests.insert(0, requestWithClinic);
    notifyListeners();
    
    try {
      await _localDb.saveXRayRequest(requestWithClinic.toJson(), isSynced: false);
      await _firebaseSync.syncData('xray_requests', request.id, requestWithClinic.toJson());
      notifyListeners(); 
    } catch (e) {
      debugPrint('Error creating xray request: $e');
    }
  }

  Future<void> completeRequest(XRayRequest request, {List<String>? filePaths, String? notes}) async {
    final updated = request.copyWith(
      status: 'completed',
      resultFilePaths: filePaths,
      technicianNotes: notes,
      sentToAccountant: true, // Automatically send to accountant
    );
    
    // Optimistic local update
    await updateRequest(updated);
    
    try {
      await _firebaseSync.syncData('xray_requests', request.id, updated.toJson());
    } catch (e) {
      debugPrint('Error completing xray request: $e');
    }
  }

  Future<void> updateRequest(XRayRequest request) async {
    // 1. Create new lists and remove from both to handle potential status changes
    final newPending = List<XRayRequest>.from(_pendingRequests)..removeWhere((r) => r.id == request.id);
    final newCompleted = List<XRayRequest>.from(_completedRequests)..removeWhere((r) => r.id == request.id);

    // 2. Add to the correct list based on new status
    if (request.status == 'pending') {
      newPending.insert(0, request);
      newPending.sort((a, b) => b.date.compareTo(a.date));
    } else {
      newCompleted.insert(0, request);
      newCompleted.sort((a, b) => b.date.compareTo(a.date));
    }

    _pendingRequests = newPending;
    _completedRequests = newCompleted;

    notifyListeners();

    try {
      await _localDb.saveXRayRequest(request.toJson(), isSynced: false);
      await _firebaseSync.syncData('xray_requests', request.id, request.toJson());
      debugPrint('XRayProvider: Updated request ${request.id}');
    } catch (e) {
      debugPrint('Error updating xray request: $e');
    }
  }

  Future<void> deleteRequest(String id) async {
    try {
      await _localDb.deleteXRayRequest(id);
      await _firebaseSync.deleteData('xray_requests', id);
      notifyListeners();
    } catch (e) {
      debugPrint('Error deleting xray request: $e');
    }
  }

  // --- Filters ---

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setCategory(String category) {
    _selectedCategory = category;
    notifyListeners();
  }

  void setModality(String modality) {
    _selectedModality = modality;
    notifyListeners();
  }

  void setFilterDate(DateTime? date) {
    _filterDate = date;
    notifyListeners();
  }

  bool _isSameDay(DateTime d1, DateTime d2) {
    return d1.year == d2.year && d1.month == d2.month && d1.day == d2.day;
  }

  List<XRayRequest> _filterRequests(List<XRayRequest> source) {
    if (_filterDate == null) return source;
    return source.where((r) => _isSameDay(r.date, _filterDate!)).toList();
  }

  // --- Computed Properties ---

  List<String> get categories {
    final cats = _xrayTypes.map((e) => e.category).toSet().toList();
    cats.sort((a, b) {
      // Internal category name is often 'Other / Custom View' based on XRayData
      if (a.contains('Other')) return -1;
      if (b.contains('Other')) return 1;
      return a.compareTo(b);
    });
    return ['All', ...cats];
  }

  List<String> get modalities {
    final mods = _xrayTypes.map((e) => e.modality).toSet().toList();
    mods.sort();
    return ['All', ...mods];
  }

  List<XRayType> get filteredTypes {
    return _xrayTypes.where((type) {
      final matchesSearch = type.name.toLowerCase().contains(_searchQuery.toLowerCase()) || 
                            type.tags.any((tag) => tag.toLowerCase().contains(_searchQuery.toLowerCase()));
      final matchesCategory = _selectedCategory == 'All' || type.category == _selectedCategory;
      final matchesModality = _selectedModality == 'All' || type.modality == _selectedModality;
      
      return matchesSearch && matchesCategory && matchesModality;
    }).toList();
  }

  Future<void> restoreDefaults() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;
    
    _isLoading = true;
    notifyListeners();
    
    try {
      debugPrint('XRayProvider: Restoring default X-Ray types...');
      for (var type in XRayData.initialXRayTypes) {
        final typeToSync = type.copyWith(clinicId: clinicId);
        await _firebaseSync.syncData('xray_types', typeToSync.id, typeToSync.toMap());
      }
      debugPrint('XRayProvider: Default X-Ray types restored.');
    } catch (e) {
      debugPrint('XRayProvider: Error restoring defaults: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  List<XRayRequest> get filteredCompletedRequests {
    if (_searchQuery.isEmpty) return _completedRequests;
    final query = _searchQuery.toLowerCase();
    return _completedRequests.where((r) {
      return r.patientName.toLowerCase().contains(query) || 
             r.xrayTypeName.toLowerCase().contains(query) ||
             r.modality.toLowerCase().contains(query);
    }).toList();
  }
}
