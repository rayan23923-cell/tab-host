import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/prescription.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import 'log_provider.dart';
import 'dart:async';
import '../models/clinic_user.dart';

class PrescriptionHistoryProvider with ChangeNotifier {
  List<Prescription> _history = [];
  bool _isLoading = true;
  bool _hasMoreHistory = true;
  DocumentSnapshot? _lastHistorySnapshot;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  LogProvider? _logProvider;
  ClinicUser? _currentUser;
  StreamSubscription? _remoteSub;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _history.clear();
      _lastHistorySnapshot = null;
      _hasMoreHistory = true;
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadHistory();
         fetchInitialHistory();
         syncWithCloudBidirectional();
      } else {
         debugPrint('PrescriptionHistoryProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  void setLogProvider(LogProvider provider) {
    _logProvider = provider;
  }

  List<Prescription> get history => _history;
  bool get isLoading => _isLoading;
  bool get hasMoreHistory => _hasMoreHistory;

  PrescriptionHistoryProvider() {
    _loadHistory();
    _initRemoteListener();
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncPrescriptions) {
        final List<dynamic> data = command.data['history'];
        _history = data.map((item) => Prescription.fromJson(item)).toList();
        _history.sort((a, b) => b.date.compareTo(a.date));
        _saveHistory();
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PrescriptionHistoryProvider: Remote command stream error: $e'));
  }

  Future<void> fetchInitialHistory() async {
    if (_isLoading && _history.isNotEmpty) return;
    _isLoading = true;
    _hasMoreHistory = true;
    _lastHistorySnapshot = null;
    notifyListeners();

    await _fetchHistory();
  }

  Future<void> fetchMoreHistory() async {
    if (_isLoading || !_hasMoreHistory) return;
    _isLoading = true;
    notifyListeners();

    await _fetchHistory();
  }

  Future<void> _fetchHistory() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'prescription_history',
        limit: 20,
        startAfter: _lastHistorySnapshot,
        orderByField: 'date',
        descending: true,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newHistory = snapshot.docs.map((doc) => Prescription.fromJson(doc.data())).toList();
        
        for (var p in newHistory) {
          final index = _history.indexWhere((lh) => lh.id == p.id);
          if (index == -1) {
            _history.add(p);
          } else {
            _history[index] = p;
          }
        }
        
        _lastHistorySnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 20) {
          _hasMoreHistory = false;
        }
      } else {
        _hasMoreHistory = false;
      }
      
      _history.sort((a, b) => b.date.compareTo(a.date));
      await _saveHistory();
    } catch (e) {
      debugPrint('Error fetching prescription history: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void syncPrescriptionsRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncPrescriptions,
      data: {'history': _history.map((item) => item.toJson()).toList()},
    ));
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('PrescriptionHistoryProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;
    
    try {
      final cloudData = await _firebaseSync.fetchCollection(
        'prescription_history',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('PrescriptionHistoryProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudPrescription = Prescription.fromJson(item);
         cloudIds.add(cloudPrescription.id);
         
         final index = _history.indexWhere((p) => p.id == cloudPrescription.id);
         if (index == -1) {
           _history.add(cloudPrescription);
           pulled++;
         } else {
           _history[index] = cloudPrescription;
         }
      }
      
      _history.sort((a, b) => b.date.compareTo(a.date));
      await _saveHistory();
      
      for (var p in _history) {
        if (!cloudIds.contains(p.id)) {
          final prescriptionToSync = p.clinicId.isEmpty ? p.copyWith(clinicId: clinicId) : p;
          await _firebaseSync.syncData('prescription_history', p.id, prescriptionToSync.toJson());
          pushed++;
        }
      }
      
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Prescriptions): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }
    
    _isLoading = false;
    notifyListeners();
    return 'Prescriptions Synced: pulled $pulled, pushed $pushed';
  }

  Future<void> reloadData() async {
    await _loadHistory();
    await fetchInitialHistory();
  }

  Future<void> _loadHistory() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    final String? historyJson = prefs.getString('prescription_history_$clinicId');
    if (historyJson != null) {
      final List<dynamic> decoded = jsonDecode(historyJson);
      _history = decoded.map((item) => Prescription.fromJson(item)).toList();
      _history.sort((a, b) => b.date.compareTo(a.date)); // Newest first
    } else {
      _history = [];
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _saveHistory() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_history.map((p) => p.toJson()).toList());
    await prefs.setString('prescription_history_$clinicId', encoded);
  }

  void addPrescription(Prescription prescription) {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prescriptionWithClinic = prescription.copyWith(clinicId: clinicId);
    _history.insert(0, prescriptionWithClinic);
    _saveHistory();
    _firebaseSync.syncData('prescription_history', prescription.id, prescriptionWithClinic.toJson());
    syncPrescriptionsRemote();
    
    _logProvider?.addLog(
      action: 'create',
      entityType: 'prescription',
      entityId: prescription.id,
      details: 'Created prescription for ${prescription.patientName}',
    );

    notifyListeners();
  }

  Future<void> updatePrescriptionStatus(String id, String newStatus) async {
    final index = _history.indexWhere((p) => p.id == id);
    if (index != -1) {
      final updatedPrescription = _history[index].copyWith(status: newStatus);
      _history[index] = updatedPrescription;
      await _saveHistory();
      await _firebaseSync.syncData('prescription_history', id, updatedPrescription.toJson());
      notifyListeners();
    }
  }

  void clearHistory() {
    for (var item in _history) {
      _firebaseSync.deleteData('prescription_history', item.id);
    }
    _history.clear();
    _saveHistory();
    notifyListeners();
  }

  List<Prescription> search(String query) {
    if (query.isEmpty) return _history;
    final lowercaseQuery = query.toLowerCase();
    return _history.where((p) => 
      p.id.toLowerCase() == lowercaseQuery ||
      p.patientName.toLowerCase().contains(lowercaseQuery) ||
      p.notes.toLowerCase().contains(lowercaseQuery)
    ).toList();
  }

  Future<Prescription?> getPrescriptionById(String id) async {
    // 1. Search locally first
    final local = _history.cast<Prescription?>().firstWhere(
      (p) => p?.id == id,
      orElse: () => null,
    );
    if (local != null) return local;

    // 2. Search Firebase if not in local cache
    try {
      final doc = await FirebaseFirestore.instance
          .collection('prescription_history')
          .doc(id)
          .get();
      
      if (doc.exists && doc.data() != null) {
        final prescription = Prescription.fromJson(doc.data()!);
        // Add to history to avoid re-fetching
        if (!_history.any((p) => p.id == prescription.id)) {
           _history.add(prescription);
           _history.sort((a, b) => b.date.compareTo(a.date));
           _saveHistory();
           notifyListeners();
        }
        return prescription;
      }
    } catch (e) {
      debugPrint('Error fetching prescription by ID from Firebase: $e');
    }
    return null;
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    super.dispose();
  }
}
