import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/clinic_user.dart';
import '../models/medical_condition.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import 'dart:async';

class MedicalConditionProvider with ChangeNotifier {
  List<MedicalCondition> _conditions = [];
  bool _isLoading = false;
  bool _hasMore = true;
  ClinicUser? _currentUser;

  List<MedicalCondition> get conditions => _conditions;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;

  MedicalConditionProvider() {
    _loadConditions();
    _initRemoteListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _conditions.clear();
      _hasMore = true;
      _initCloudListener(); // Re-init with filter
      fetchInitialConditions();
    }
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncMedicalConditions) {
        final List<dynamic> data = command.data['conditions'];
        _conditions = data.map((item) => MedicalCondition.fromJson(item)).toList();
        _saveConditions();
        notifyListeners();
      }
    });
  }

  /// clinic-system has no realtime push yet — re-fetching via
  /// `fetchInitialConditions`/`syncWithCloudBidirectional` is how this stays
  /// current with other devices for now, same documented gap as elsewhere.
  void _initCloudListener() {
    _cloudSub?.cancel();
  }

  Future<void> fetchInitialConditions() async {
    if (_isLoading && _conditions.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    notifyListeners();

    await _fetchConditions();
  }

  Future<void> fetchMore() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchConditions();
  }

  Future<void> _fetchConditions() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        _hasMore = false;
        return;
      }
      final raw = await _api.listMedicalConditions(clinicId);
      _conditions = raw.map((item) => MedicalCondition.fromJson(ClinicSystemApiService.medicalConditionResponseToJson(item))).toList();
      _hasMore = false;
      await _saveConditions();
    } catch (e) {
      debugPrint('Error fetching medical conditions: $e');
      _hasMore = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('MedicalConditionProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listMedicalConditions(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
         final serverCondition = MedicalCondition.fromJson(ClinicSystemApiService.medicalConditionResponseToJson(item));
         serverIds.add(serverCondition.id);

         final index = _conditions.indexWhere((c) => c.id == serverCondition.id);
         if (index == -1) {
           _conditions.add(serverCondition);
           pulled++;
         } else {
           _conditions[index] = serverCondition;
         }
      }

      await _saveConditions();

      // Safety check: Don't push data if we are in an uninitialized or default state
      final canPush = _currentUser != null && _currentUser!.clinicId != 'main_clinic';

      if (canPush) {
        for (var c in _conditions) {
          if (!serverIds.contains(c.id)) {
            final condToSync = c.clinicId.isEmpty ? c.copyWith(clinicId: clinicId) : c;
            try {
              await _api.createMedicalCondition(clinicId: clinicId, conditionJson: condToSync.toJson());
              pushed++;
            } catch (e) {
              debugPrint('MedicalConditionProvider: push failed for ${c.id}: $e');
            }
          }
        }
      } else {
        debugPrint('MedicalConditionProvider: Skipping push sync (User/Clinic not ready or default)');
      }

    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Medical): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }

    _isLoading = false;
    notifyListeners();
    return 'Conditions Synced: pulled $pulled, pushed $pushed';
  }

  void syncConditionsRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncMedicalConditions,
      data: {'conditions': _conditions.map((c) => c.toJson()).toList()},
    ));
  }

  Future<void> reloadData() async {
    await _loadConditions();
    await fetchInitialConditions();
  }

  Future<void> _loadConditions() async {
    final prefs = await SharedPreferences.getInstance();
    final String? data = prefs.getString('medical_conditions_catalog');

    if (data != null) {
      final List<dynamic> decoded = jsonDecode(data);
      _conditions = decoded.map((item) => MedicalCondition.fromJson(item)).toList();
    } else {
      // Load initial defaults if empty
      _conditions = [
        MedicalCondition(id: '1', name: 'Diabetes', category: 'Chronic'),
        MedicalCondition(id: '2', name: 'Hypertension', category: 'Chronic'),
        MedicalCondition(id: '3', name: 'Asthma', category: 'Chronic'),
        MedicalCondition(id: '4', name: 'Heart Disease', category: 'Chronic'),
        MedicalCondition(id: '5', name: 'Kidney Disease', category: 'Chronic'),
        MedicalCondition(id: '6', name: 'Liver Disease', category: 'Chronic'),
        MedicalCondition(id: '7', name: 'Epilepsy', category: 'Neurological'),
        MedicalCondition(id: '8', name: 'Tuberculosis', category: 'Infectious'),
        MedicalCondition(id: '9', name: 'Hepatitis', category: 'Infectious'),
        MedicalCondition(id: '10', name: 'HIV/AIDS', category: 'Infectious'),
        MedicalCondition(id: '11', name: 'Penicillin Allergy', category: 'Allergy'),
        MedicalCondition(id: '12', name: 'Aspirin Allergy', category: 'Allergy'),
        MedicalCondition(id: '13', name: 'Latex Allergy', category: 'Allergy'),
        MedicalCondition(id: '14', name: 'Previous Surgery', category: 'Surgery'),
        MedicalCondition(id: '15', name: 'Pregnancy', category: 'Physiological'),
      ];
      await _saveConditions();
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _saveConditions() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_conditions.map((c) => c.toJson()).toList());
    await prefs.setString('medical_conditions_catalog', encoded);
  }

  Future<void> addCondition(MedicalCondition condition) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final conditionWithClinic = condition.copyWith(clinicId: clinicId);
    _conditions.add(conditionWithClinic);
    await _saveConditions();
    try {
      await _api.createMedicalCondition(clinicId: clinicId, conditionJson: conditionWithClinic.toJson());
    } catch (e) {
      debugPrint('MedicalConditionProvider: create failed for ${condition.id}: $e');
    }
    syncConditionsRemote();
    notifyListeners();
  }

  Future<void> updateCondition(MedicalCondition updated) async {
    final index = _conditions.indexWhere((c) => c.id == updated.id);
    if (index != -1) {
      _conditions[index] = updated;
      await _saveConditions();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updateMedicalCondition(clinicId: clinicId, conditionId: updated.id, conditionJson: updated.toJson());
      } catch (e) {
        debugPrint('MedicalConditionProvider: update failed for ${updated.id}: $e');
      }
      syncConditionsRemote();
      notifyListeners();
    }
  }

  Future<void> deleteCondition(String id) async {
    _conditions.removeWhere((c) => c.id == id);
    await _saveConditions();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteMedicalCondition(clinicId: clinicId, conditionId: id);
    } catch (e) {
      debugPrint('MedicalConditionProvider: delete failed for $id: $e');
    }
    syncConditionsRemote();
    notifyListeners();
  }

  List<MedicalCondition> searchConditions(String query) {
    if (query.isEmpty) return _conditions;
    return _conditions.where((c) =>
      c.name.toLowerCase().contains(query.toLowerCase()) ||
      c.category.toLowerCase().contains(query.toLowerCase())
    ).toList();
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _cloudSub?.cancel();
    super.dispose();
  }
}
