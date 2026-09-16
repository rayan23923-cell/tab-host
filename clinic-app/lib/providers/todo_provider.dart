import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/todo_item.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import '../models/clinic_user.dart';
import 'dart:async';

class ToDoProvider with ChangeNotifier {
  static const String _entityType = 'todos';

  List<ToDoItem> _items = [];
  bool _isLoading = false;
  bool _hasMore = true;
  ClinicUser? _currentUser;

  /// Ids of items saved locally that haven't reached clinic-system yet — see the
  /// same field on `NoteProvider` for the full rationale.
  Set<String> _pendingSyncIds = {};

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _loadItems(); // Load local data for the new clinic
      _initCloudListener(); // Re-init with filter
      fetchInitialTodos();
    }
  }

  List<ToDoItem> get items => _items;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;
  StreamSubscription? _connectivitySub;

  ToDoProvider() {
    _loadItems();
    _initRemoteListener();
    _initConnectivityListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncTodos) {
        final List<dynamic> data = command.data['todos'];
        _items = data.map((e) => ToDoItem.fromJson(e)).toList();
        _sortItems();
        for (final t in _items) {
          _localDb.saveEntity(_entityType, t.toJson(), isSynced: true);
        }
        notifyListeners();
      }
    });
  }

  /// Same pattern as `PatientProvider._initConnectivityListener` — flush anything
  /// that couldn't reach clinic-system the moment the network comes back.
  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        syncPendingTodos();
      }
    });
  }

  /// clinic-system has no realtime push yet — re-fetching via
  /// `fetchInitialTodos`/`syncWithCloudBidirectional` is how this stays
  /// current with other devices for now, same documented gap as elsewhere.
  void _initCloudListener() {
    _cloudSub?.cancel();
  }

  Future<void> fetchInitialTodos() async {
    if (_isLoading && _items.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    notifyListeners();

    await _fetchTodos();
  }

  Future<void> fetchMore() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchTodos();
  }

  /// Merges the server's list into [_items] rather than replacing it outright — an
  /// item with a pending local change (in [_pendingSyncIds]) is left alone here so
  /// a routine refresh can't clobber an offline toggle before it's had a chance to
  /// push (see [_reconcileWithServer], which pushes it).
  Future<void> _fetchTodos() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        _hasMore = false;
        return;
      }
      final raw = await _api.listTodoItems(clinicId);
      final fetched = raw.map((item) => ToDoItem.fromJson(ClinicSystemApiService.todoItemResponseToJson(item))).toList();
      for (final t in fetched) {
        if (_pendingSyncIds.contains(t.id)) continue;
        final index = _items.indexWhere((existing) => existing.id == t.id);
        if (index == -1) {
          _items.add(t);
        } else {
          _items[index] = t;
        }
        await _localDb.saveEntity(_entityType, t.toJson(), isSynced: true);
      }
      _sortItems();
      _hasMore = false;
    } catch (e) {
      debugPrint('Error fetching todos: $e');
      _hasMore = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls clinic-system's todo list and pushes any local item it's missing or out
  /// of date on. Shared by the manual "sync now" action ([syncWithCloudBidirectional],
  /// which shows a loading state) and the quiet automatic retry ([syncPendingTodos],
  /// which doesn't).
  Future<String> _reconcileWithServer({required bool showLoading}) async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) {
      debugPrint('ToDoProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listTodoItems(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverTodo = ToDoItem.fromJson(ClinicSystemApiService.todoItemResponseToJson(item));
        serverIds.add(serverTodo.id);
        if (_pendingSyncIds.contains(serverTodo.id)) continue;

        final index = _items.indexWhere((t) => t.id == serverTodo.id);
        if (index == -1) {
          _items.add(serverTodo);
          pulled++;
        } else {
          _items[index] = serverTodo;
        }
        await _localDb.saveEntity(_entityType, serverTodo.toJson(), isSynced: true);
      }

      _sortItems();

      for (final id in _pendingSyncIds.toList()) {
        final index = _items.indexWhere((t) => t.id == id);
        if (index == -1) continue;
        final item = _items[index];
        final itemToSync = item.clinicId.isEmpty ? item.copyWith(clinicId: clinicId) : item;
        try {
          if (serverIds.contains(id)) {
            await _api.updateTodoItemCompleted(clinicId: clinicId, itemId: id, isCompleted: itemToSync.isCompleted);
          } else {
            await _api.createTodoItem(clinicId: clinicId, itemJson: itemToSync.toJson());
          }
          await _markSynced(id);
          pushed++;
        } catch (e) {
          debugPrint('ToDoProvider: push failed for $id: $e');
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Todos): $e');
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
    return 'Todos Synced: pulled $pulled, pushed $pushed';
  }

  Future<String> syncWithCloudBidirectional() => _reconcileWithServer(showLoading: true);

  /// Quiet counterpart of [syncWithCloudBidirectional] fired automatically when
  /// connectivity returns — a no-op unless there's actually something pending.
  Future<void> syncPendingTodos() async {
    if (_pendingSyncIds.isEmpty) return;
    debugPrint('ToDoProvider: connectivity restored, retrying ${_pendingSyncIds.length} unsynced item(s)...');
    await _reconcileWithServer(showLoading: false);
  }

  Future<void> _markSynced(String id) async {
    _pendingSyncIds.remove(id);
    await _localDb.updateEntitySyncStatus(_entityType, id, true);
  }

  void syncTodosRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncTodos,
      data: {'todos': _items.map((e) => e.toJson()).toList()},
    ));
  }

  Future<void> _loadItems() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _migrateLegacyPrefsIfNeeded(clinicId);
      final localData = await _localDb.getEntities(_entityType, clinicId);
      _items = localData.map((e) => ToDoItem.fromJson(e)).toList();
      _sortItems();
      _pendingSyncIds = await _localDb.getUnsyncedEntityIds(_entityType, clinicId);
    } catch (e) {
      debugPrint('Error loading todos: $e');
      _items = [];
    }
    notifyListeners();
  }

  /// One-time import of the old whole-list `SharedPreferences` blob (which,
  /// unlike notes, was never clinic-scoped) into the per-record `entity_cache`
  /// table under whichever clinic loads first. Existing items are trusted to
  /// have already reached the server, so they're marked synced rather than
  /// re-pushed as new.
  Future<void> _migrateLegacyPrefsIfNeeded(String clinicId) async {
    if (!await _localDb.isEntityCacheEmpty(_entityType, clinicId)) return;
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('todo_items');
    if (data == null) return;
    try {
      final List<dynamic> jsonList = jsonDecode(data);
      for (final e in jsonList) {
        final json = Map<String, dynamic>.from(e as Map);
        json['clinicId'] = clinicId;
        await _localDb.saveEntity(_entityType, json, isSynced: true);
      }
      await prefs.remove('todo_items');
      debugPrint('ToDoProvider: migrated ${jsonList.length} legacy item(s) from SharedPreferences');
    } catch (e) {
      debugPrint('ToDoProvider: legacy migration failed: $e');
    }
  }

  Future<void> addItem(String title) async {
    if (title.trim().isEmpty) return;

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final newItem = ToDoItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      createdAt: DateTime.now(),
      clinicId: clinicId,
    );

    _items.insert(0, newItem);
    _pendingSyncIds.add(newItem.id);
    await _localDb.saveEntity(_entityType, newItem.toJson(), isSynced: false);
    notifyListeners();

    try {
      await _api.createTodoItem(clinicId: clinicId, itemJson: newItem.toJson());
      await _markSynced(newItem.id);
    } catch (e) {
      debugPrint('ToDoProvider: create failed for ${newItem.id}: $e');
    }
    syncTodosRemote();
    notifyListeners();
  }

  Future<void> toggleItem(String id) async {
    final index = _items.indexWhere((item) => item.id == id);
    if (index == -1) return;

    _items[index].isCompleted = !_items[index].isCompleted;
    _sortItems();
    _pendingSyncIds.add(id);
    await _localDb.saveEntity(_entityType, _items[index].toJson(), isSynced: false);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.updateTodoItemCompleted(clinicId: clinicId, itemId: id, isCompleted: _items[index].isCompleted);
      await _markSynced(id);
    } catch (e) {
      debugPrint('ToDoProvider: toggle failed for $id: $e');
    }
    syncTodosRemote();
    notifyListeners();
  }

  Future<void> deleteItem(String id) async {
    _items.removeWhere((item) => item.id == id);
    _pendingSyncIds.remove(id);
    await _localDb.deleteEntity(_entityType, id);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteTodoItem(clinicId: clinicId, itemId: id);
    } catch (e) {
      debugPrint('ToDoProvider: delete failed for $id: $e');
    }
    syncTodosRemote();
    notifyListeners();
  }

  void _sortItems() {
    _items.sort((a, b) {
      if (a.isCompleted == b.isCompleted) {
        return b.createdAt.compareTo(a.createdAt); // Newest first
      }
      return a.isCompleted ? 1 : -1; // Completed last
    });
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _cloudSub?.cancel();
    _connectivitySub?.cancel();
    super.dispose();
  }
}
