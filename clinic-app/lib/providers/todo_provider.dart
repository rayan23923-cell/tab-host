import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/todo_item.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import '../models/clinic_user.dart';
import 'dart:async';

class ToDoProvider with ChangeNotifier {
  List<ToDoItem> _items = [];
  bool _isLoading = false;
  bool _hasMore = true;
  DocumentSnapshot? _lastSnapshot;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      // Clear items from previous clinic
      _items.clear();
      _lastSnapshot = null;
      _hasMore = true;
      _initCloudListener(); // Re-init with filter
      fetchInitialTodos();
    }
  }

  List<ToDoItem> get items => _items;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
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

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('ToDoProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    _cloudSub = _firebaseSync.getCollectionStream(
      'todos',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        bool changed = false;
        final Set<String> cloudIds = {};
        
        for (var item in data) {
           final cloudTodo = ToDoItem.fromJson(item);
           cloudIds.add(cloudTodo.id);
           
           final index = _items.indexWhere((t) => t.id == cloudTodo.id);
           if (index == -1) {
             _items.add(cloudTodo);
             changed = true;
           } else {
             _items[index] = cloudTodo;
             changed = true;
           }
        }
        
        final idsToRemove = _items.where((t) => !cloudIds.contains(t.id)).map((t) => t.id).toList();
        if (idsToRemove.isNotEmpty) {
          _items.removeWhere((t) => idsToRemove.contains(t.id));
          changed = true;
        }

        if (changed) {
          _sortItems();
          _saveItems();
          notifyListeners();
        }
      }
    }, onError: (e) => debugPrint('ToDoProvider: Cloud stream error: $e'));
  }

  Future<void> fetchInitialTodos() async {
    if (_isLoading && _items.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    _lastSnapshot = null;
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
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'todos',
        limit: 30,
        startAfter: _lastSnapshot,
        orderByField: 'createdAt',
        descending: true,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newItems = snapshot.docs.map((doc) => ToDoItem.fromJson(doc.data())).toList();
        
        for (var item in newItems) {
          final index = _items.indexWhere((ti) => ti.id == item.id);
          if (index == -1) {
            _items.add(item);
          } else {
            _items[index] = item;
          }
        }
        
        _lastSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 30) {
          _hasMore = false;
        }
      } else {
        _hasMore = false;
      }
      
      _sortItems();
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
      final cloudData = await _firebaseSync.fetchCollection(
        'todos',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('TodoProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudTodo = ToDoItem.fromJson(item);
         cloudIds.add(cloudTodo.id);
         
         final index = _items.indexWhere((t) => t.id == cloudTodo.id);
         if (index == -1) {
           _items.add(cloudTodo);
           pulled++;
         } else {
           _items[index] = cloudTodo;
         }
      }
      
      _sortItems();
      await _saveItems();
      
      for (var t in _items) {
        if (!cloudIds.contains(t.id)) {
          final todoToSync = t.clinicId.isEmpty ? t.copyWith(clinicId: clinicId) : t;
          await _firebaseSync.syncData('todos', t.id, todoToSync.toJson());
          pushed++;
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
    _firebaseSync.syncData('todos', newItem.id, newItem.toJson());
    syncTodosRemote();
    notifyListeners();
  }

  void toggleItem(String id) {
    final index = _items.indexWhere((item) => item.id == id);
    if (index != -1) {
      _items[index].isCompleted = !_items[index].isCompleted;
      _sortItems();
      _saveItems();
      _firebaseSync.syncData('todos', id, _items[index].toJson());
      syncTodosRemote();
      notifyListeners();
    }
  }

  void deleteItem(String id) {
    _items.removeWhere((item) => item.id == id);
    _saveItems();
    _firebaseSync.deleteData('todos', id);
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
