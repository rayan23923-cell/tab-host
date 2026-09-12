import 'dart:convert';
import '../data/pharmacy_data.dart';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import '../models/drug.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import 'log_provider.dart';
import 'dart:async';
import '../models/clinic_user.dart';

class DrugCatalogProvider with ChangeNotifier {
  List<Drug> _drugs = [];
  bool _isLoading = false;
  bool _hasMoreDrugs = true;
  DocumentSnapshot? _lastDrugSnapshot;
  LogProvider? _logProvider;
  StreamSubscription? _cloudSub;
  StreamSubscription? _remoteSub;

  List<Drug> get drugs => _drugs;
  bool get isLoading => _isLoading;
  bool get hasMoreDrugs => _hasMoreDrugs;

  List<String> get categories => _drugs.map((d) => d.category).toSet().toList()..removeWhere((c) => c.isEmpty)..sort();

  Map<String, List<Drug>> get drugsByCategory {
    final Map<String, List<Drug>> map = {};
    
    // 1. User managed drugs
    for (var drug in _drugs) {
      final cat = drug.category.isEmpty ? 'Uncategorized' : drug.category;
      map.putIfAbsent(cat, () => []).add(drug);
    }

    // 2. National Catalog (Default JSON Uploaded Drugs)
    for (var item in PharmacyData.fullCatalog) {
      final name = item['name'] ?? 'Unknown';
      final form = item['form'] != null ? ' ${item['form']}' : '';
      final strength = item['strength'] != null ? ' ${item['strength']}' : '';
      final fullName = '$name$form$strength';
      
      final drug = Drug(
        id: item['code'] ?? 'nat-${item.hashCode}', 
        name: fullName,
        category: item['type'] ?? 'General',
        instructions: item['usage_ar'] ?? '',
      );

      final cat = drug.category.isEmpty ? 'General' : drug.category;
      map.putIfAbsent(cat, () => []);
      
      // Prevent duplicates if already imported (check by ID)
      if (!map[cat]!.any((d) => d.id == drug.id)) {
        map[cat]!.add(drug);
      }
    }
    
    // Sort keys? UI does that via keys.length usually, but map iteration order is preservation.
    // But sorting keys alphabetically for better UX might be handled in UI or here.
    // The previous code didn't explicitly sort the map keys, but `categories` getter did.
    // Let's sort the lists inside at least? No, keep natural order or add order.
    
    return map;
  }

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _drugs.clear();
      _lastDrugSnapshot = null;
      _hasMoreDrugs = true;
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadDrugs();
         _initCloudListener(); // Re-init with filter
         fetchInitialDrugs();
         syncWithCloudBidirectional();
      } else {
         debugPrint('DrugCatalogProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  void setLogProvider(LogProvider provider) {
    _logProvider = provider;
  }

  DrugCatalogProvider() {
    _loadDrugs();
    _initRemoteListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncDrugCatalog) {
        final List<dynamic> data = command.data['drugs'];
        _drugs = data.map((item) => Drug.fromJson(item)).toList();
        _saveDrugs();
        notifyListeners();
      }
    });
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('DrugCatalogProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    _cloudSub = _firebaseSync.getCollectionStream(
      'drug_catalog',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        bool changed = false;
        final Set<String> cloudIds = {};
        
        for (var item in data) {
           final cloudDrug = Drug.fromJson(item);
           cloudIds.add(cloudDrug.id);
           
           final index = _drugs.indexWhere((d) => d.id == cloudDrug.id);
           if (index == -1) {
             _drugs.add(cloudDrug);
             changed = true;
           } else {
             _drugs[index] = cloudDrug;
             changed = true;
           }
        }
        
        final idsToRemove = _drugs.where((d) => !cloudIds.contains(d.id)).map((d) => d.id).toList();
        if (idsToRemove.isNotEmpty) {
          _drugs.removeWhere((d) => idsToRemove.contains(d.id));
          changed = true;
        }

        if (changed) {
          _saveDrugs();
          notifyListeners();
        }
      }
    }, onError: (e) => debugPrint('DrugCatalogProvider: Cloud stream error: $e'));
  }

  Future<void> fetchInitialDrugs() async {
    if (_isLoading && _drugs.isNotEmpty) return;
    _isLoading = true;
    _hasMoreDrugs = true;
    _lastDrugSnapshot = null;
    notifyListeners();

    await _fetchDrugs();
  }

  Future<void> fetchMoreDrugs() async {
    if (_isLoading || !_hasMoreDrugs) return;
    _isLoading = true;
    notifyListeners();

    await _fetchDrugs();
  }

  Future<void> _fetchDrugs() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'drug_catalog',
        limit: 50,
        startAfter: _lastDrugSnapshot,
        orderByField: 'name',
        descending: false,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newDrugs = snapshot.docs.map((doc) => Drug.fromJson(doc.data())).toList();
        
        for (var d in newDrugs) {
          final index = _drugs.indexWhere((ld) => ld.id == d.id);
          if (index == -1) {
            _drugs.add(d);
          } else {
            _drugs[index] = d;
          }
        }
        
        _lastDrugSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 50) {
          _hasMoreDrugs = false;
        }
      } else {
        _hasMoreDrugs = false;
      }
      
      await _saveDrugs();
    } catch (e) {
      debugPrint('Error fetching drugs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('DrugCatalogProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;
    
    try {
      final cloudData = await _firebaseSync.fetchCollection(
        'drug_catalog',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('DrugCatalogProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudDrug = Drug.fromJson(item);
         cloudIds.add(cloudDrug.id);
         
         final index = _drugs.indexWhere((d) => d.id == cloudDrug.id);
         if (index == -1) {
           _drugs.add(cloudDrug);
           pulled++;
         } else {
           _drugs[index] = cloudDrug;
         }
      }
      
      await _saveDrugs();
      
      for (var drug in _drugs) {
        if (!cloudIds.contains(drug.id)) {
          final drugToSync = drug.clinicId.isEmpty || drug.clinicId == 'global' 
              ? drug.copyWith(clinicId: clinicId) 
              : drug;
          await _firebaseSync.syncData('drug_catalog', drug.id, drugToSync.toJson());
          pushed++;
        }
      }
      
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Drugs): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }
    
    _isLoading = false;
    notifyListeners();
    return 'Drugs Synced: pulled $pulled, pushed $pushed';
  }

  void syncCatalogRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncDrugCatalog,
      data: {'drugs': _drugs.map((d) => d.toJson()).toList()},
    ));
  }

  Future<void> reloadData() async {
    await _loadDrugs();
    await fetchInitialDrugs();
  }

  Future<void> _loadDrugs() async {
    final prefs = await SharedPreferences.getInstance();
    final String? drugsJson = prefs.getString('drug_catalog');
    if (drugsJson != null) {
      try {
        final List<dynamic> decoded = jsonDecode(drugsJson);
        _drugs = decoded.map((item) => Drug.fromJson(item)).toList();
      } catch (e) {
        debugPrint('DrugCatalogProvider: Error decoding JSON: $e');
      }
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _saveDrugs() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_drugs.map((d) => d.toJson()).toList());
    await prefs.setString('drug_catalog', encoded);
  }

  Future<void> addDrug(Drug drug) async {
    _drugs.add(drug);
    await _saveDrugs();
    _firebaseSync.syncData('drug_catalog', drug.id, drug.toJson());
    syncCatalogRemote();
    
    _logProvider?.addLog(
      action: 'create',
      entityType: 'drug',
      entityId: drug.id,
      details: 'Added drug to catalog: ${drug.name}',
    );
    
    notifyListeners();
  }

  Future<void> updateDrug(int index, Drug drug) async {
    if (index >= 0 && index < _drugs.length) {
      _drugs[index] = drug;
      await _saveDrugs();
      _firebaseSync.syncData('drug_catalog', drug.id, drug.toJson());
      syncCatalogRemote();
      
      _logProvider?.addLog(
        action: 'update',
        entityType: 'drug',
        entityId: drug.id,
        details: 'Updated drug: ${drug.name}',
      );
      
      notifyListeners();
    }
  }

  Future<void> removeDrug(int index) async {
    if (index >= 0 && index < _drugs.length) {
      final drug = _drugs[index];
      _drugs.removeAt(index);
      await _saveDrugs();
      _firebaseSync.deleteData('drug_catalog', drug.id);
      syncCatalogRemote();
      
      _logProvider?.addLog(
        action: 'delete',
        entityType: 'drug',
        entityId: drug.id,
        details: 'Removed drug from catalog: ${drug.name}',
      );
      
      notifyListeners();
    }
  }

  Future<void> syncToRouter(dynamic routerProvider, String userId) async {
    if (routerProvider == null || !routerProvider.isConnected) return;
    
    try {
      final router = routerProvider;
      final tempDir = await getTemporaryDirectory();
      final jsonFile = File('${tempDir.path}/drugs_$userId.json');
      await jsonFile.writeAsString(jsonEncode(_drugs.map((d) => d.toJson()).toList()));
      
      await router.uploadFileToPath(jsonFile, 'clinic/data/$userId/drugs.json');
    } catch (e) {
      debugPrint('Sync Drugs Error: $e');
    }
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _cloudSub?.cancel();
    super.dispose();
  }
}
