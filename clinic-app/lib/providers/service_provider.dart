import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/service_item.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import '../models/clinic_user.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/local_db_service.dart';
import 'dart:async';

class ServiceProvider with ChangeNotifier {
  List<ServiceItem> _services = [];
  bool _isLoading = false;
  bool _hasMore = true;
  DocumentSnapshot? _lastSnapshot;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _services.clear();
      _lastSnapshot = null;
      _hasMore = true;
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _initCloudListener();
         fetchInitialServices();
      } else {
         debugPrint('ServiceProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  List<ServiceItem> get services => _services;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final LocalDbService _localDb = LocalDbService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;

  ServiceProvider() {
    _loadServices();
    _initRemoteListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncServices) {
        final List<dynamic> data = command.data['services'];
        _services = data.map((item) => ServiceItem.fromJson(item)).toList();
        _saveServices();
        notifyListeners();
      }
    });
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('ServiceProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    _cloudSub = _firebaseSync.getCollectionStream('services', clinicId: clinicId).listen((data) {
      if (data.isNotEmpty) {
        final List<ServiceItem> cloudServices = data.map((item) => ServiceItem.fromJson(item)).toList();
        _services = cloudServices;
        
        // Save to SQLite
        for (var s in cloudServices) {
          _localDb.saveMasterData('services', s.toJson(), isSynced: true);
        }
        
        // Reconciliation
        _localDb.reconcileMasterData('services', clinicId, cloudServices.map((e) => e.id).toList());
        
        notifyListeners();
      }
    }, onError: (e) => debugPrint('ServiceProvider: Cloud stream error: $e'));
  }

  Future<void> fetchInitialServices() async {
    if (_isLoading && _services.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    _lastSnapshot = null;
    notifyListeners();

    await _fetchServices();
  }

  Future<void> fetchMore() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchServices();
  }

  Future<void> _fetchServices() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'services',
        limit: 30,
        startAfter: _lastSnapshot,
        orderByField: 'name',
        descending: false,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newItems = snapshot.docs.map((doc) => ServiceItem.fromJson(doc.data())).toList();
        
        for (var item in newItems) {
          final index = _services.indexWhere((s) => s.id == item.id);
          if (index == -1) {
            _services.add(item);
          } else {
            _services[index] = item;
          }
        }
        
        _lastSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 30) {
          _hasMore = false;
        }
      } else {
        _hasMore = false;
      }
      
      await _saveServices();
    } catch (e) {
      debugPrint('Error fetching services: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('ServiceProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;
    
    try {
      final cloudData = await _firebaseSync.fetchCollection('services', clinicId: clinicId);
      if (cloudData == null) {
        debugPrint('ServiceProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudService = ServiceItem.fromJson(item);
         cloudIds.add(cloudService.id);
         
         final index = _services.indexWhere((s) => s.id == cloudService.id);
         if (index == -1) {
           _services.add(cloudService);
           pulled++;
         } else {
           _services[index] = cloudService;
         }
      }
      
      await _saveServices();
      
      for (var s in _services) {
        if (!cloudIds.contains(s.id)) {
          final serviceToSync = s.clinicId.isEmpty ? s.copyWith(clinicId: clinicId) : s;
          await _firebaseSync.syncData('services', s.id, serviceToSync.toJson());
          pushed++;
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Services): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }
    
    _isLoading = false;
    notifyListeners();
    return 'Services Synced: pulled $pulled, pushed $pushed';
  }

  void syncServicesRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncServices,
      data: {'services': _services.map((e) => e.toJson()).toList()},
    ));
  }

  Future<void> _loadServices() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final localData = await _localDb.getMasterData('services', clinicId);
      if (localData.isNotEmpty) {
        _services = localData.map((item) => ServiceItem.fromJson(item)).toList();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('ServiceProvider: Error loading local services: $e');
    }
  }

  Future<void> _saveServices() async {
    // Handled by individual saveMasterData calls
  }

  Future<void> addService(String name, double cost, {double expense = 0.0, double doctorPercentage = 0.0}) async {
    final clinicId = _currentUser?.clinicId ?? 'global';
    final newService = ServiceItem.create(
      name: name,
      cost: cost,
      expense: expense,
      doctorPercentage: doctorPercentage,
    ).copyWith(clinicId: clinicId);
    _services.add(newService);
    await _localDb.saveMasterData('services', newService.toJson(), isSynced: false);
    _firebaseSync.syncData('services', newService.id, newService.toJson());
    syncServicesRemote();
    notifyListeners();
  }

  Future<void> updateService(String id, String name, double cost, {double expense = 0.0, double doctorPercentage = 0.0}) async {
    final index = _services.indexWhere((s) => s.id == id);
    if (index != -1) {
      final updated = ServiceItem(id: id, name: name, cost: cost, expense: expense, doctorPercentage: doctorPercentage);
      _services[index] = updated;
      await _localDb.saveMasterData('services', updated.toJson(), isSynced: false);
      _firebaseSync.syncData('services', id, updated.toJson());
      syncServicesRemote();
      notifyListeners();
    }
  }

  Future<void> deleteService(String id) async {
    _services.removeWhere((s) => s.id == id);
    await _localDb.deleteMasterData('services', id);
    _firebaseSync.deleteData('services', id);
    syncServicesRemote();
    notifyListeners();
  }
  
  ServiceItem? getServiceById(String id) {
    try {
      return _services.firstWhere((s) => s.id == id);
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
