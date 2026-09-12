import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/prescription.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import 'log_provider.dart';
import 'dart:async';
import '../models/clinic_user.dart';

class PrescriptionHistoryProvider with ChangeNotifier {
  List<Prescription> _history = [];
  bool _isLoading = true;
  bool _hasMoreHistory = true;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  LogProvider? _logProvider;
  ClinicUser? _currentUser;
  StreamSubscription? _remoteSub;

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

  Future<void> _fetchHistory() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        debugPrint('PrescriptionHistoryProvider: Skipping fetch (not logged in to clinic-system)');
        _hasMoreHistory = false;
        return;
      }

      final raw = await _api.listPrescriptions(clinicId);
      _history = raw
          .map((item) => Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(item)))
          .toList();
      _history.sort((a, b) => b.date.compareTo(a.date));
      _hasMoreHistory = false;
      await _saveHistory();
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

  /// Pulls clinic-system's full history (server truth) and pushes up any
  /// prescription this app has locally that the server doesn't know about
  /// yet — the direct replacement for the old Firestore bidirectional sync.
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
      final raw = await _api.listPrescriptions(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverPrescription = Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(item));
        serverIds.add(serverPrescription.id);

        final index = _history.indexWhere((p) => p.id == serverPrescription.id);
        if (index == -1) {
          _history.add(serverPrescription);
          pulled++;
        } else {
          _history[index] = serverPrescription;
        }
      }

      _history.sort((a, b) => b.date.compareTo(a.date));
      await _saveHistory();

      for (var p in _history) {
        if (!serverIds.contains(p.id)) {
          final prescriptionToSync = p.clinicId.isEmpty ? p.copyWith(clinicId: clinicId) : p;
          try {
            await _api.createPrescription(clinicId: clinicId, prescriptionJson: prescriptionToSync.toJson());
            pushed++;
          } catch (e) {
            debugPrint('PrescriptionHistoryProvider: push failed for ${p.id}: $e');
          }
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
    _api.createPrescription(clinicId: clinicId, prescriptionJson: prescriptionWithClinic.toJson()).catchError((e) {
      debugPrint('PrescriptionHistoryProvider: create failed for ${prescription.id}: $e');
      return <String, dynamic>{};
    });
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
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updatePrescriptionStatus(clinicId: clinicId, prescriptionId: id, status: newStatus);
      } catch (e) {
        debugPrint('PrescriptionHistoryProvider: status update failed for $id: $e');
      }
      notifyListeners();
    }
  }

  void clearHistory() {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    for (var item in _history) {
      _api.deletePrescription(clinicId: clinicId, prescriptionId: item.id).catchError((e) {
        debugPrint('PrescriptionHistoryProvider: delete failed for ${item.id}: $e');
      });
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

    // 2. Fall back to clinic-system if not in the local cache
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      final raw = await _api.getPrescription(id, clinicId: clinicId);
      final prescription = Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(raw));
      if (!_history.any((p) => p.id == prescription.id)) {
         _history.add(prescription);
         _history.sort((a, b) => b.date.compareTo(a.date));
         _saveHistory();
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
    super.dispose();
  }
}
