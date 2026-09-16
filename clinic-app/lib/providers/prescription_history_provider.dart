import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/prescription.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import 'log_provider.dart';
import 'dart:async';
import '../models/clinic_user.dart';

class PrescriptionHistoryProvider with ChangeNotifier {
  static const String _entityType = 'prescriptions';

  List<Prescription> _history = [];
  bool _isLoading = true;
  bool _hasMoreHistory = true;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  LogProvider? _logProvider;
  ClinicUser? _currentUser;
  StreamSubscription? _remoteSub;
  StreamSubscription? _connectivitySub;

  /// Ids of prescriptions saved locally that haven't reached clinic-system yet — see the same
  /// field on `NoteProvider` for the full rationale.
  Set<String> _pendingSyncIds = {};

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _history.clear();
      _hasMoreHistory = true;

      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadHistory();
         fetchInitialHistory();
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
    _initConnectivityListener();
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncPrescriptions) {
        final List<dynamic> data = command.data['history'];
        _history = data.map((item) => Prescription.fromJson(item)).toList();
        _history.sort((a, b) => b.date.compareTo(a.date));
        for (final p in _history) {
          _localDb.saveEntity(_entityType, p.toJson(), isSynced: true);
        }
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PrescriptionHistoryProvider: Remote command stream error: $e'));
  }

  /// Same pattern as `PatientProvider._initConnectivityListener` — flush anything that couldn't
  /// reach clinic-system the moment the network comes back.
  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        syncPendingPrescriptions();
      }
    });
  }

  Future<void> fetchInitialHistory() async {
    if (_isLoading && _history.isNotEmpty) return;
    _isLoading = true;
    _hasMoreHistory = true;
    notifyListeners();

    await _fetchHistory();
  }

  /// clinic-system's `GET /clinics/{id}/prescriptions` returns the whole
  /// clinic's history in one call — no cursor-based pagination yet (unlike
  /// the Firestore query this replaces) — so this always fetches everything
  /// and marks the list complete; a later `fetchMoreHistory` call is
  /// therefore a harmless no-op.
  Future<void> fetchMoreHistory() async {
    if (_isLoading || !_hasMoreHistory) return;
    _isLoading = true;
    notifyListeners();

    await _fetchHistory();
  }

  /// Merges the server's list into [_history] rather than replacing it outright — a prescription
  /// with a pending local change (in [_pendingSyncIds]) is left alone so a routine refresh can't
  /// clobber an offline edit before it's had a chance to push (see [_reconcileWithServer]).
  Future<void> _fetchHistory() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        debugPrint('PrescriptionHistoryProvider: Skipping fetch (not logged in to clinic-system)');
        _hasMoreHistory = false;
        return;
      }

      final raw = await _api.listPrescriptions(clinicId);
      final fetched = raw
          .map((item) => Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(item)))
          .toList();
      for (final p in fetched) {
        if (_pendingSyncIds.contains(p.id)) continue;
        final index = _history.indexWhere((existing) => existing.id == p.id);
        if (index == -1) {
          _history.add(p);
        } else {
          _history[index] = p;
        }
        await _localDb.saveEntity(_entityType, p.toJson(), isSynced: true);
      }
      _history.sort((a, b) => b.date.compareTo(a.date));
      _hasMoreHistory = false;
    } catch (e) {
      debugPrint('Error fetching prescription history: $e');
      _hasMoreHistory = false;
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

  /// Pulls clinic-system's full history and pushes any local prescription it's missing or out of
  /// date on. Shared by the manual "sync now" action ([syncWithCloudBidirectional], which shows a
  /// loading state) and the quiet automatic retry ([syncPendingPrescriptions], which doesn't).
  Future<String> _reconcileWithServer({required bool showLoading}) async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) {
      debugPrint('PrescriptionHistoryProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listPrescriptions(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverPrescription = Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(item));
        serverIds.add(serverPrescription.id);
        if (_pendingSyncIds.contains(serverPrescription.id)) continue;

        final index = _history.indexWhere((p) => p.id == serverPrescription.id);
        if (index == -1) {
          _history.add(serverPrescription);
          pulled++;
        } else {
          _history[index] = serverPrescription;
        }
        await _localDb.saveEntity(_entityType, serverPrescription.toJson(), isSynced: true);
      }

      _history.sort((a, b) => b.date.compareTo(a.date));

      for (final id in _pendingSyncIds.toList()) {
        final index = _history.indexWhere((p) => p.id == id);
        if (index == -1) continue;
        final prescription = _history[index];
        final prescriptionToSync = prescription.clinicId.isEmpty ? prescription.copyWith(clinicId: clinicId) : prescription;
        try {
          if (serverIds.contains(id)) {
            await _api.updatePrescriptionStatus(clinicId: clinicId, prescriptionId: id, status: prescriptionToSync.status);
          } else {
            await _api.createPrescription(clinicId: clinicId, prescriptionJson: prescriptionToSync.toJson());
          }
          await _markSynced(id);
          pushed++;
        } catch (e) {
          debugPrint('PrescriptionHistoryProvider: push failed for $id: $e');
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Prescriptions): $e');
      if (showLoading) {
        _isLoading = false;
        notifyListeners();
      }
      return 'Sync Error: $e';
    }

    if (showLoading) {
      _isLoading = false;
    }
    notifyListeners();
    return 'Prescriptions Synced: pulled $pulled, pushed $pushed';
  }

  Future<String> syncWithCloudBidirectional() => _reconcileWithServer(showLoading: true);

  /// Quiet counterpart of [syncWithCloudBidirectional] fired automatically when connectivity
  /// returns — a no-op unless there's actually something pending.
  Future<void> syncPendingPrescriptions() async {
    if (_pendingSyncIds.isEmpty) return;
    debugPrint('PrescriptionHistoryProvider: connectivity restored, retrying ${_pendingSyncIds.length} unsynced item(s)...');
    await _reconcileWithServer(showLoading: false);
  }

  Future<void> _markSynced(String id) async {
    _pendingSyncIds.remove(id);
    await _localDb.updateEntitySyncStatus(_entityType, id, true);
  }

  Future<void> reloadData() async {
    await _loadHistory();
    await fetchInitialHistory();
  }

  Future<void> _loadHistory() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _migrateLegacyPrefsIfNeeded(clinicId);
      final localData = await _localDb.getEntities(_entityType, clinicId);
      _history = localData.map((item) => Prescription.fromJson(item)).toList();
      _history.sort((a, b) => b.date.compareTo(a.date));
      _pendingSyncIds = await _localDb.getUnsyncedEntityIds(_entityType, clinicId);
    } catch (e) {
      debugPrint('Error loading prescription history: $e');
      _history = [];
    }
    _isLoading = false;
    notifyListeners();
  }

  /// One-time import of the old whole-list `SharedPreferences` blob into the per-record
  /// `entity_cache` table. Existing prescriptions are trusted to have already reached the
  /// server, so they're marked synced rather than re-pushed as new.
  Future<void> _migrateLegacyPrefsIfNeeded(String clinicId) async {
    if (!await _localDb.isEntityCacheEmpty(_entityType, clinicId)) return;
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('prescription_history_$clinicId');
    if (data == null) return;
    try {
      final List<dynamic> jsonList = jsonDecode(data);
      for (final e in jsonList) {
        await _localDb.saveEntity(_entityType, Map<String, dynamic>.from(e as Map), isSynced: true);
      }
      await prefs.remove('prescription_history_$clinicId');
      debugPrint('PrescriptionHistoryProvider: migrated ${jsonList.length} legacy prescription(s) from SharedPreferences');
    } catch (e) {
      debugPrint('PrescriptionHistoryProvider: legacy migration failed: $e');
    }
  }

  Future<void> addPrescription(Prescription prescription) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prescriptionWithClinic = prescription.copyWith(clinicId: clinicId);
    _history.insert(0, prescriptionWithClinic);
    _pendingSyncIds.add(prescriptionWithClinic.id);
    await _localDb.saveEntity(_entityType, prescriptionWithClinic.toJson(), isSynced: false);
    notifyListeners();

    try {
      await _api.createPrescription(clinicId: clinicId, prescriptionJson: prescriptionWithClinic.toJson());
      await _markSynced(prescriptionWithClinic.id);
    } catch (e) {
      debugPrint('PrescriptionHistoryProvider: create failed for ${prescription.id}: $e');
    }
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
    if (index == -1) return;

    final updatedPrescription = _history[index].copyWith(status: newStatus);
    _history[index] = updatedPrescription;
    _pendingSyncIds.add(id);
    await _localDb.saveEntity(_entityType, updatedPrescription.toJson(), isSynced: false);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.updatePrescriptionStatus(clinicId: clinicId, prescriptionId: id, status: newStatus);
      await _markSynced(id);
    } catch (e) {
      debugPrint('PrescriptionHistoryProvider: status update failed for $id: $e');
    }
    notifyListeners();
  }

  Future<void> clearHistory() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    for (var item in _history) {
      _api.deletePrescription(clinicId: clinicId, prescriptionId: item.id).catchError((e) {
        debugPrint('PrescriptionHistoryProvider: delete failed for ${item.id}: $e');
      });
      await _localDb.deleteEntity(_entityType, item.id);
    }
    _history.clear();
    _pendingSyncIds.clear();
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

    // 2. Fall back to clinic-system if not in the local cache
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      final raw = await _api.getPrescription(id, clinicId: clinicId);
      final prescription = Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(raw));
      if (!_history.any((p) => p.id == prescription.id)) {
         _history.add(prescription);
         _history.sort((a, b) => b.date.compareTo(a.date));
         await _localDb.saveEntity(_entityType, prescription.toJson(), isSynced: true);
         notifyListeners();
      }
      return prescription;
    } catch (e) {
      debugPrint('Error fetching prescription by ID from clinic-system: $e');
    }
    return null;
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _connectivitySub?.cancel();
    super.dispose();
  }
}
