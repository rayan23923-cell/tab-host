import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/stock_material.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';

import '../models/clinic_user.dart';

class StockProvider with ChangeNotifier {
  List<StockMaterial> _materials = [];
  bool _isLoading = false;
  bool _hasMoreMaterials = true;
  DocumentSnapshot? _lastMaterialSnapshot;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      // Clear materials from previous clinic
      _materials.clear();
      _lastMaterialSnapshot = null;
      _hasMoreMaterials = true;
      _initCloudListener(); // Re-init with filter
      fetchInitialMaterials();
    }
  }

  int _expirationWarningDays = 30;
  int _defaultLowStockThreshold = 5;

  List<StockMaterial> get materials => _materials;
  bool get isLoading => _isLoading;
  bool get hasMoreMaterials => _hasMoreMaterials;
  List<StockMaterial> get lowStockMaterials => _materials.where((m) => m.isLowStock).toList();
  List<StockMaterial> get expiringMaterials => _materials.where((m) {
    if (m.expirationDate == null) return false;
    final now = DateTime.now();
    final difference = m.expirationDate!.difference(now).inDays;
    return difference >= 0 && difference <= _expirationWarningDays || m.isExpired;
  }).toList();
  
  int get expirationWarningDays => _expirationWarningDays;
  int get defaultLowStockThreshold => _defaultLowStockThreshold;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;

  StockProvider() {
    _loadMaterials();
    _initRemoteListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncStock) {
        final List<dynamic> data = command.data['materials'];
        _materials = data.map((item) => StockMaterial.fromJson(item)).toList();
        _saveMaterials();
        notifyListeners();
      }
    });
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('StockProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    _cloudSub = _firebaseSync.getCollectionStream(
      'stock',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        bool changed = false;
        final Set<String> cloudIds = {};
        
        for (var item in data) {
           final cloudMaterial = StockMaterial.fromJson(item);
           cloudIds.add(cloudMaterial.id);
           
           final index = _materials.indexWhere((m) => m.id == cloudMaterial.id);
           if (index == -1) {
             _materials.add(cloudMaterial);
             changed = true;
           } else {
             _materials[index] = cloudMaterial;
             changed = true;
           }
        }
        
        final idsToRemove = _materials.where((m) => !cloudIds.contains(m.id)).map((m) => m.id).toList();
        if (idsToRemove.isNotEmpty) {
          _materials.removeWhere((m) => idsToRemove.contains(m.id));
          changed = true;
        }

        if (changed) {
          _saveMaterials();
          notifyListeners();
        }
      }
    }, onError: (e) => debugPrint('StockProvider: Cloud stream error: $e'));
  }

  Future<void> fetchInitialMaterials() async {
    if (_isLoading && _materials.isNotEmpty) return;
    _isLoading = true;
    _hasMoreMaterials = true;
    _lastMaterialSnapshot = null;
    notifyListeners();

    await _fetchMaterials();
  }

  Future<void> fetchMoreMaterials() async {
    if (_isLoading || !_hasMoreMaterials) return;
    _isLoading = true;
    notifyListeners();

    await _fetchMaterials();
  }

  Future<void> _fetchMaterials() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'stock',
        limit: 50,
        startAfter: _lastMaterialSnapshot,
        orderByField: 'name',
        descending: false,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newMaterials = snapshot.docs.map((doc) => StockMaterial.fromJson(doc.data())).toList();
        
        for (var m in newMaterials) {
          final index = _materials.indexWhere((lm) => lm.id == m.id);
          if (index == -1) {
            _materials.add(m);
          } else {
            _materials[index] = m;
          }
        }
        
        _lastMaterialSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 30) {
          _hasMoreMaterials = false;
        }
      } else {
        _hasMoreMaterials = false;
      }
      
      await _saveMaterials();
    } catch (e) {
      debugPrint('Error fetching stock materials: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('StockProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;
    
    try {
      final cloudData = await _firebaseSync.fetchCollection(
        'stock',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('StockProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudMaterial = StockMaterial.fromJson(item);
         cloudIds.add(cloudMaterial.id);
         
         final index = _materials.indexWhere((m) => m.id == cloudMaterial.id);
         if (index == -1) {
           _materials.add(cloudMaterial);
           pulled++;
         } else {
           _materials[index] = cloudMaterial;
         }
      }
      
      await _saveMaterials();
      
      for (var m in _materials) {
        if (!cloudIds.contains(m.id)) {
          final materialToSync = m.clinicId.isEmpty ? m.copyWith(clinicId: clinicId) : m;
          await _firebaseSync.syncData('stock', m.id, materialToSync.toJson());
          pushed++;
        }
      }
      
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Stock): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }
    
    _isLoading = false;
    notifyListeners();
    return 'Stock Synced: pulled $pulled, pushed $pushed';
  }

  void syncStockRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncStock,
      data: {'materials': _materials.map((m) => m.toJson()).toList()},
    ));
  }

  Future<void> updateSettings({int? expirationDays, int? defaultLowStock}) async {
    if (expirationDays != null) _expirationWarningDays = expirationDays;
    if (defaultLowStock != null) _defaultLowStockThreshold = defaultLowStock;
    await _saveSettings();
    notifyListeners();
  }


  Future<void> _loadMaterials() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    
    // Load Settings
    _expirationWarningDays = prefs.getInt('stock_expiration_days') ?? 30;
    _defaultLowStockThreshold = prefs.getInt('stock_default_threshold') ?? 5;

    final String? materialsJson = prefs.getString('stock_materials_$clinicId');
    if (materialsJson != null) {
      final List<dynamic> decoded = jsonDecode(materialsJson);
      _materials = decoded.map((item) => StockMaterial.fromJson(item)).toList();
      notifyListeners();
    } else {
      _materials = []; // Clear if no local data for this clinic
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('stock_expiration_days', _expirationWarningDays);
    await prefs.setInt('stock_default_threshold', _defaultLowStockThreshold);
  }

  Future<void> _saveMaterials() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_materials.map((m) => m.toJson()).toList());
    await prefs.setString('stock_materials_$clinicId', encoded);
  }

  Future<void> addMaterial(StockMaterial material) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final materialWithClinic = material.copyWith(clinicId: clinicId);
    _materials.add(materialWithClinic);
    await _saveMaterials();
    _firebaseSync.syncData('stock', material.id, materialWithClinic.toJson());
    syncStockRemote();
    notifyListeners();
  }

  Future<void> updateMaterial(StockMaterial updatedMaterial) async {
    final index = _materials.indexWhere((m) => m.id == updatedMaterial.id);
    if (index != -1) {
      _materials[index] = updatedMaterial;
      await _saveMaterials();
      _firebaseSync.syncData('stock', updatedMaterial.id, updatedMaterial.toJson());
      syncStockRemote();
      notifyListeners();
    }
  }

  Future<void> deleteMaterial(String id) async {
    _materials.removeWhere((m) => m.id == id);
    await _saveMaterials();
    _firebaseSync.deleteData('stock', id);
    syncStockRemote();
    notifyListeners();
  }

  StockMaterial? getMaterialById(String id) {
    try {
      return _materials.firstWhere((m) => m.id == id);
    } catch (e) {
      return null;
    }
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _cloudSub?.cancel();
    super.dispose();
  }
}
