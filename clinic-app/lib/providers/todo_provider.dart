import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/todo_item.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import '../models/clinic_user.dart';
import 'dart:async';

class ToDoProvider with ChangeNotifier {
  List<ToDoItem> _items = [];
  bool _isLoading = false;
  bool _hasMore = true;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      // Clear items from previous clinic
      _items.clear();
      _hasMore = true;
      _initCloudListener(); // Re-init with filter
      fetchInitialTodos();
    }
  }

  List<ToDoItem> get items => _items;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final ClinicSystemApiService _api = ClinicSystemApiService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;

  ToDoProvider() {
    _loadItems();
    _initRemoteListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncTodos) {
        final List<dynamic> data = command.data['todos'];
        _items = data.map((e) => ToDoItem.fromJson(e)).toList();
        _sortItems();
        _saveItems();
        notifyListeners();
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

  Future<void> _fetchTodos() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        _hasMore = false;
        return;
      }
      final raw = await _api.listTodoItems(clinicId);
      _items = raw.map((item) => ToDoItem.fromJson(ClinicSystemApiService.todoItemResponseToJson(item))).toList();
      _sortItems();
      _hasMore = false;
      await _saveItems();
    } catch (e) {
      debugPrint('Error fetching todos: $e');
      _hasMore = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('ToDoProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listTodoItems(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
         final serverTodo = ToDoItem.fromJson(ClinicSystemApiService.todoItemResponseToJson(item));
         serverIds.add(serverTodo.id);

         final index = _items.indexWhere((t) => t.id == serverTodo.id);
         if (index == -1) {
           _items.add(serverTodo);
           pulled++;
         } else {
           _items[index] = serverTodo;
         }
      }

      _sortItems();
      await _saveItems();

      for (var t in _items) {
        if (!serverIds.contains(t.id)) {
          final todoToSync = t.clinicId.isEmpty ? t.copyWith(clinicId: clinicId) : t;
          try {
            await _api.createTodoItem(clinicId: clinicId, itemJson: todoToSync.toJson());
            pushed++;
          } catch (e) {
            debugPrint('ToDoProvider: push failed for ${t.id}: $e');
          }
        }
      }

    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Todos): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }

    _isLoading = false;
    notifyListeners();
    return 'Todos Synced: pulled $pulled, pushed $pushed';
  }

  void syncTodosRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncTodos,
      data: {'todos': _items.map((e) => e.toJson()).toList()},
    ));
  }

  Future<void> _loadItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? data = prefs.getString('todo_items');
      if (data != null) {
        final List<dynamic> jsonList = jsonDecode(data);
        _items = jsonList.map((e) => ToDoItem.fromJson(e)).toList();
        _sortItems();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading todos: $e');
    }
  }

  Future<void> _saveItems() async {
    final prefs = await SharedPreferences.getInstance();
    final String data = jsonEncode(_items.map((e) => e.toJson()).toList());
    await prefs.setString('todo_items', data);
  }

  void addItem(String title) {
    if (title.trim().isEmpty) return;

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final newItem = ToDoItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      createdAt: DateTime.now(),
      clinicId: clinicId,
    );

    _items.insert(0, newItem);
    _saveItems();
    _api.createTodoItem(clinicId: clinicId, itemJson: newItem.toJson()).catchError((e) {
      debugPrint('ToDoProvider: create failed for ${newItem.id}: $e');
      return <String, dynamic>{};
    });
    syncTodosRemote();
    notifyListeners();
  }

  void toggleItem(String id) {
    final index = _items.indexWhere((item) => item.id == id);
    if (index != -1) {
      _items[index].isCompleted = !_items[index].isCompleted;
      _sortItems();
      _saveItems();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      _api.updateTodoItemCompleted(clinicId: clinicId, itemId: id, isCompleted: _items[index].isCompleted).catchError((e) {
        debugPrint('ToDoProvider: toggle failed for $id: $e');
        return <String, dynamic>{};
      });
      syncTodosRemote();
      notifyListeners();
    }
  }

  void deleteItem(String id) {
    _items.removeWhere((item) => item.id == id);
    _saveItems();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _api.deleteTodoItem(clinicId: clinicId, itemId: id).catchError((e) {
      debugPrint('ToDoProvider: delete failed for $id: $e');
    });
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
    super.dispose();
  }
}
