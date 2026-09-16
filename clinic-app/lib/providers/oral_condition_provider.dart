import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/clinic_user.dart';
import '../models/oral_condition.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import 'dart:async';

class OralConditionProvider with ChangeNotifier {
  static const String _table = 'oral_conditions';

  List<OralCondition> _conditions = [];
  bool _isLoading = false;
  bool _hasMore = true;
  ClinicUser? _currentUser;

  List<OralCondition> get conditions => _conditions;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;
  StreamSubscription? _connectivitySub;

  /// Ids of conditions saved locally that haven't reached clinic-system yet — see the same field
  /// on `NoteProvider` for the full rationale.
  Set<String> _pendingSyncIds = {};

  OralConditionProvider() {
    _loadConditions();
    _initRemoteListener();
    _initConnectivityListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _loadConditions();
      _initCloudListener(); // Re-init with filter
      fetchInitialConditions();
    }
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncOralConditions) {
        final List<dynamic> data = command.data['conditions'];
        _conditions = data.map((item) => OralCondition.fromJson(item)).toList();
        for (final c in _conditions) {
          _localDb.saveMasterData(_table, c.toJson(), isSynced: true);
        }
        notifyListeners();
      }
    });
  }

  /// Same pattern as `PatientProvider._initConnectivityListener` — flush anything that couldn't
  /// reach clinic-system the moment the network comes back.
  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        syncPendingConditions();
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

  /// Merges the server's list into [_conditions] rather than replacing it outright — a condition
  /// with a pending local change (in [_pendingSyncIds]) is left alone so a routine refresh can't
  /// clobber an offline edit before it's had a chance to push (see [_reconcileWithServer]).
  Future<void> _fetchConditions() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        _hasMore = false;
        return;
      }
      final raw = await _api.listOralConditions(clinicId);
      final fetched = raw.map((item) => OralCondition.fromJson(ClinicSystemApiService.oralConditionResponseToJson(item))).toList();
      for (final c in fetched) {
        if (_pendingSyncIds.contains(c.id)) continue;
        final index = _conditions.indexWhere((existing) => existing.id == c.id);
        if (index == -1) {
          _conditions.add(c);
        } else {
          _conditions[index] = c;
        }
        await _localDb.saveMasterData(_table, c.toJson(), isSynced: true);
      }
      _hasMore = false;
    } catch (e) {
      debugPrint('Error fetching oral conditions: $e');
      _hasMore = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls clinic-system's condition list and pushes any local condition it's missing or out of
  /// date on. Shared by the manual "sync now" action ([syncWithCloudBidirectional], which shows a
  /// loading state) and the quiet automatic retry ([syncPendingConditions], which doesn't).
  Future<String> _reconcileWithServer({required bool showLoading}) async {
    final clinicId = _currentUser?.clinicId;
    // Safety check: don't push/pull if we're in an uninitialized or default state.
    final canSync = clinicId != null && clinicId != 'main_clinic';
    if (!canSync) {
      debugPrint('OralConditionProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listOralConditions(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverCondition = OralCondition.fromJson(ClinicSystemApiService.oralConditionResponseToJson(item));
        serverIds.add(serverCondition.id);
        if (_pendingSyncIds.contains(serverCondition.id)) continue;

        final index = _conditions.indexWhere((c) => c.id == serverCondition.id);
        if (index == -1) {
          _conditions.add(serverCondition);
          pulled++;
        } else {
          _conditions[index] = serverCondition;
        }
        await _localDb.saveMasterData(_table, serverCondition.toJson(), isSynced: true);
      }

      for (final id in _pendingSyncIds.toList()) {
        final index = _conditions.indexWhere((c) => c.id == id);
        if (index == -1) continue;
        final condition = _conditions[index];
        final condToSync = condition.clinicId.isEmpty ? condition.copyWith(clinicId: clinicId) : condition;
        try {
          if (serverIds.contains(id)) {
            await _api.updateOralCondition(clinicId: clinicId, conditionId: id, conditionJson: condToSync.toJson());
          } else {
            await _api.createOralCondition(clinicId: clinicId, conditionJson: condToSync.toJson());
          }
          await _markSynced(id);
          pushed++;
        } catch (e) {
          debugPrint('OralConditionProvider: push failed for $id: $e');
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Oral): $e');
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
    return 'Conditions Synced: pulled $pulled, pushed $pushed';
  }

  Future<String> syncWithCloudBidirectional() => _reconcileWithServer(showLoading: true);

  /// Quiet counterpart of [syncWithCloudBidirectional] fired automatically when connectivity
  /// returns — a no-op unless there's actually something pending.
  Future<void> syncPendingConditions() async {
    if (_pendingSyncIds.isEmpty) return;
    debugPrint('OralConditionProvider: connectivity restored, retrying ${_pendingSyncIds.length} unsynced item(s)...');
    await _reconcileWithServer(showLoading: false);
  }

  Future<void> _markSynced(String id) async {
    _pendingSyncIds.remove(id);
    await _localDb.updateMasterDataSyncStatus(_table, id, true);
  }

  void syncConditionsRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncOralConditions,
      data: {'conditions': _conditions.map((c) => c.toJson()).toList()},
    ));
  }

  Future<void> reloadData() async {
    await _loadConditions();
    await fetchInitialConditions();
  }

  Future<void> _loadConditions() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _migrateLegacyPrefsIfNeeded(clinicId);
      final localData = await _localDb.getMasterData(_table, clinicId);
      if (localData.isNotEmpty) {
        _conditions = localData.map((item) => OralCondition.fromJson(item)).toList();
      } else {
        _conditions = _defaultConditions();
        // Seeded as already-synced — see the identical note on
        // MedicalConditionProvider._loadConditions: clinic-system has no real shared 'global'
        // catalog, and findById conflict-checks an id across every clinic, so pushing these
        // fixed ids ('o1'..'o10') would only ever succeed for whichever clinic syncs first.
        for (final c in _conditions) {
          await _localDb.saveMasterData(_table, c.toJson(), isSynced: true);
        }
      }
      _pendingSyncIds = await _localDb.getUnsyncedMasterDataIds(_table, clinicId);
    } catch (e) {
      debugPrint('Error loading oral conditions: $e');
      _conditions = [];
    }
    _isLoading = false;
    notifyListeners();
  }

  List<OralCondition> _defaultConditions() => [
        OralCondition(id: 'o1', name: 'Gingivitis', category: 'Gum'),
        OralCondition(id: 'o2', name: 'Periodontitis', category: 'Gum'),
        OralCondition(id: 'o3', name: 'Caries', category: 'Teeth'),
        OralCondition(id: 'o4', name: 'Stomatitis', category: 'Soft Tissue'),
        OralCondition(id: 'o5', name: 'Leukoplakia', category: 'Soft Tissue'),
        OralCondition(id: 'o6', name: 'Oral Candidiasis', category: 'Infectious'),
        OralCondition(id: 'o7', name: 'Herpes Labialis', category: 'Infectious'),
        OralCondition(id: 'o8', name: 'Aphtous Ulcer', category: 'Soft Tissue'),
        OralCondition(id: 'o9', name: 'Xerostomia', category: 'Salivary'),
        OralCondition(id: 'o10', name: 'Bruxism', category: 'Functional'),
      ];

  /// One-time import of the old flat (un-scoped) `SharedPreferences` blob into [_table],
  /// preserving each item's own `clinicId` — see the identical note on
  /// `MedicalConditionProvider._migrateLegacyPrefsIfNeeded`.
  Future<void> _migrateLegacyPrefsIfNeeded(String clinicId) async {
    if (!await _localDb.isMasterDataEmpty(_table, clinicId)) return;
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('oral_conditions_catalog');
    if (data == null) return;
    try {
      final List<dynamic> jsonList = jsonDecode(data);
      for (final e in jsonList) {
        await _localDb.saveMasterData(_table, Map<String, dynamic>.from(e as Map), isSynced: true);
      }
      await prefs.remove('oral_conditions_catalog');
      debugPrint('OralConditionProvider: migrated ${jsonList.length} legacy condition(s) from SharedPreferences');
    } catch (e) {
      debugPrint('OralConditionProvider: legacy migration failed: $e');
    }
  }

  Future<void> addCondition(OralCondition condition) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final conditionWithClinic = condition.copyWith(clinicId: clinicId);
    _conditions.add(conditionWithClinic);
    _pendingSyncIds.add(conditionWithClinic.id);
    await _localDb.saveMasterData(_table, conditionWithClinic.toJson(), isSynced: false);
    notifyListeners();

    try {
      await _api.createOralCondition(clinicId: clinicId, conditionJson: conditionWithClinic.toJson());
      await _markSynced(conditionWithClinic.id);
    } catch (e) {
      debugPrint('OralConditionProvider: create failed for ${condition.id}: $e');
    }
    syncConditionsRemote();
    notifyListeners();
  }

  Future<void> updateCondition(OralCondition updated) async {
    final index = _conditions.indexWhere((c) => c.id == updated.id);
    if (index == -1) return;

    _conditions[index] = updated;
    _pendingSyncIds.add(updated.id);
    await _localDb.saveMasterData(_table, updated.toJson(), isSynced: false);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.updateOralCondition(clinicId: clinicId, conditionId: updated.id, conditionJson: updated.toJson());
      await _markSynced(updated.id);
    } catch (e) {
      debugPrint('OralConditionProvider: update failed for ${updated.id}: $e');
    }
    syncConditionsRemote();
    notifyListeners();
  }

  Future<void> deleteCondition(String id) async {
    _conditions.removeWhere((c) => c.id == id);
    _pendingSyncIds.remove(id);
    await _localDb.deleteMasterData(_table, id);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteOralCondition(clinicId: clinicId, conditionId: id);
    } catch (e) {
      debugPrint('OralConditionProvider: delete failed for $id: $e');
    }
    syncConditionsRemote();
    notifyListeners();
  }

  List<OralCondition> searchConditions(String query) {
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
    _connectivitySub?.cancel();
    super.dispose();
  }
}
