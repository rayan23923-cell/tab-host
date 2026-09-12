import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:async';
import '../models/xray_request.dart';
import '../models/xray_type.dart';
import '../data/xray_data.dart';
import '../services/clinic_system_api_service.dart';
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
  final ClinicSystemApiService _api = ClinicSystemApiService();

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

  /// clinic-system has no realtime push yet — re-fetching via
  /// `syncWithCloudBidirectional`/`_loadData` is how this provider stays
  /// current with other devices for now, same documented gap as
  /// patients/prescriptions/queue/laboratory.
  void _initRequestCloudListener() {
    _requestSub?.cancel();
  }

  void _initTypesCloudListener() {
    _typesSub?.cancel();
  }

  Future<void> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;
    if (!_api.isLoggedIn) return;

    _isLoading = true;
    notifyListeners();
    try {
       final rawRequests = await _api.listXRayRequests(clinicId);
       final Set<String> serverIds = {};
       final all = rawRequests.map((item) => XRayRequest.fromJson(ClinicSystemApiService.xrayRequestResponseToJson(item))).toList();
       for (var r in all) {
         serverIds.add(r.id);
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

       // Push
       final allLocal = [..._pendingRequests, ..._completedRequests];
       for (var r in allLocal) {
         if (!serverIds.contains(r.id)) {
           final reqToSync = r.clinicId.isEmpty ? r.copyWith(clinicId: clinicId) : r;
           try {
             await _api.createXRayRequest(clinicId: clinicId, requestJson: reqToSync.toJson());
           } catch (e) {
             debugPrint('XRayProvider: push failed for request ${r.id}: $e');
           }
         }
       }

       // Types (simplified: server wins on pull, local pushes if missing)
       final rawTypes = await _api.listXRayTypes(clinicId);
       final Set<String> serverTypeIds = {};
       for (var raw in rawTypes) {
         final item = XRayType.fromMap(ClinicSystemApiService.xrayTypeResponseToJson(raw));
         serverTypeIds.add(item.id);
         final idx = _xrayTypes.indexWhere((t) => t.id == item.id);
         if (idx == -1) _xrayTypes.add(item); else _xrayTypes[idx] = item;
       }
       for (var t in _xrayTypes) {
         if (!serverTypeIds.contains(t.id)) {
           final tWithClinic = t.clinicId.isEmpty ? t.copyWith(clinicId: clinicId) : t;
           try {
             await _api.createXRayType(clinicId: clinicId, typeJson: tWithClinic.toMap());
           } catch (e) {
             debugPrint('XRayProvider: push failed for type ${t.id}: $e');
           }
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
    try {
      await _api.createXRayType(clinicId: clinicId, typeJson: typeWithClinic.toMap());
    } catch (e) {
      debugPrint('XRayProvider: create type failed for ${type.id}: $e');
    }
    notifyListeners();
  }

  Future<void> updateXRayType(XRayType type) async {
    final index = _xrayTypes.indexWhere((t) => t.id == type.id);
    if (index != -1) {
      _xrayTypes[index] = type;
      await _localDb.saveMasterData('xray_types', type.toMap(), isSynced: false);
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updateXRayType(clinicId: clinicId, typeId: type.id, typeJson: type.toMap());
      } catch (e) {
        debugPrint('XRayProvider: update type failed for ${type.id}: $e');
      }
      notifyListeners();
    }
  }

  Future<void> deleteXRayType(String id) async {
    _xrayTypes.removeWhere((t) => t.id == id);
    await _localDb.deleteMasterData('xray_types', id);
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteXRayType(clinicId: clinicId, typeId: id);
    } catch (e) {
      debugPrint('XRayProvider: delete type failed for $id: $e');
    }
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
    // Optimistic local update
    _pendingRequests.insert(0, requestWithClinic);
    notifyListeners();

    try {
      await _localDb.saveXRayRequest(requestWithClinic.toJson(), isSynced: false);
      await _api.createXRayRequest(clinicId: clinicId, requestJson: requestWithClinic.toJson());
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

    // Optimistic local update + sync (updateRequest already does both)
    await updateRequest(updated);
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
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      await _api.updateXRayRequest(clinicId: clinicId, requestId: request.id, requestJson: request.toJson());
      debugPrint('XRayProvider: Updated request ${request.id}');
    } catch (e) {
      debugPrint('Error updating xray request: $e');
    }
  }

  Future<void> deleteRequest(String id) async {
    try {
      await _localDb.deleteXRayRequest(id);
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      await _api.deleteXRayRequest(clinicId: clinicId, requestId: id);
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
        try {
          await _api.createXRayType(clinicId: clinicId, typeJson: typeToSync.toMap());
        } catch (e) {
          debugPrint('XRayProvider: restore type failed for ${type.id}: $e');
        }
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
