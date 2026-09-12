import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/note.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import '../models/clinic_user.dart';
import 'dart:async';

class NoteProvider with ChangeNotifier {
  List<Note> _notes = [];
  bool _isLoading = false;
  bool _hasMore = true;
  DocumentSnapshot? _lastSnapshot;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _loadNotes(); // Load local data for the new clinic
      _initCloudListener(); // Re-init with filter
      fetchInitialNotes();
    }
  }

  List<Note> get notes => _notes;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  final RemoteSyncService _remoteService = RemoteSyncService();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;

  NoteProvider() {
    _loadNotes();
    _initRemoteListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncNotes) {
        final List<dynamic> data = command.data['notes'];
        _notes = data.map((e) => Note.fromJson(e)).toList();
        _sortNotes();
        _saveNotes();
        notifyListeners();
      }
    });
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('NoteProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    _cloudSub = _firebaseSync.getCollectionStream(
      'notes',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        bool changed = false;
        final Set<String> cloudIds = {};
        
        for (var item in data) {
           final cloudNote = Note.fromJson(item);
           cloudIds.add(cloudNote.id);
           
           final index = _notes.indexWhere((n) => n.id == cloudNote.id);
           if (index == -1) {
             _notes.add(cloudNote);
             changed = true;
           } else {
             _notes[index] = cloudNote;
             changed = true;
           }
        }
        
        final idsToRemove = _notes.where((n) => !cloudIds.contains(n.id)).map((n) => n.id).toList();
        if (idsToRemove.isNotEmpty) {
          _notes.removeWhere((n) => idsToRemove.contains(n.id));
          changed = true;
        }

        if (changed) {
          _sortNotes();
          _saveNotes();
          notifyListeners();
        }
      }
    }, onError: (e) => debugPrint('NoteProvider: Cloud stream error: $e'));
  }

  Future<void> fetchInitialNotes() async {
    if (_isLoading && _notes.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    _lastSnapshot = null;
    notifyListeners();

    await _fetchNotes();
  }

  Future<void> fetchMore() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchNotes();
  }

  Future<void> _fetchNotes() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'notes',
        limit: 20,
        startAfter: _lastSnapshot,
        orderByField: 'updatedAt',
        descending: true,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newItems = snapshot.docs.map((doc) => Note.fromJson(doc.data())).toList();
        
        for (var item in newItems) {
          final index = _notes.indexWhere((n) => n.id == item.id);
          if (index == -1) {
            _notes.add(item);
          } else {
            _notes[index] = item;
          }
        }
        
        _lastSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 20) {
          _hasMore = false;
        }
      } else {
        _hasMore = false;
      }
      
      _sortNotes();
      await _saveNotes();
    } catch (e) {
      debugPrint('Error fetching notes: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('NoteProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;
    
    try {
      final cloudData = await _firebaseSync.fetchCollection(
        'notes',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('NoteProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudNote = Note.fromJson(item);
         cloudIds.add(cloudNote.id);
         
         final index = _notes.indexWhere((n) => n.id == cloudNote.id);
         if (index == -1) {
           _notes.add(cloudNote);
           pulled++;
         } else {
           _notes[index] = cloudNote;
         }
      }
      
      _sortNotes();
      await _saveNotes();
      
      for (var n in _notes) {
        if (!cloudIds.contains(n.id)) {
          final noteToSync = n.clinicId.isEmpty ? n.copyWith(clinicId: clinicId) : n;
          await _firebaseSync.syncData('notes', n.id, noteToSync.toJson());
          pushed++;
        }
      }
      
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Notes): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }
    
    _isLoading = false;
    notifyListeners();
    return 'Notes Synced: pulled $pulled, pushed $pushed';
  }

  void syncNotesRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncNotes,
      data: {'notes': _notes.map((e) => e.toJson()).toList()},
    ));
  }

  Future<void> _loadNotes() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? data = prefs.getString('notes_$clinicId');
      if (data != null) {
        final List<dynamic> jsonList = jsonDecode(data);
        _notes = jsonList.map((e) => Note.fromJson(e)).toList();
        _sortNotes();
        notifyListeners();
      } else {
        _notes = [];
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading notes: $e');
    }
  }

  Future<void> _saveNotes() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    final String data = jsonEncode(_notes.map((e) => e.toJson()).toList());
    await prefs.setString('notes_$clinicId', data);
  }

  void addNote(String title, String content) {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final newNote = Note(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      content: content,
      updatedAt: DateTime.now(),
      clinicId: clinicId,
    );
    _notes.insert(0, newNote);
    _saveNotes();
    _firebaseSync.syncData('notes', newNote.id, newNote.toJson());
    syncNotesRemote();
    notifyListeners();
  }

  void updateNote(String id, String title, String content) {
    final index = _notes.indexWhere((n) => n.id == id);
    if (index != -1) {
      final updated = Note(
        id: id,
        title: title,
        content: content,
        updatedAt: DateTime.now(),
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );
      _notes[index] = updated;
      _sortNotes();
      _saveNotes();
      _firebaseSync.syncData('notes', id, updated.toJson());
      syncNotesRemote();
      notifyListeners();
    }
  }

  void deleteNote(String id) {
    _notes.removeWhere((n) => n.id == id);
    _saveNotes();
    _firebaseSync.deleteData('notes', id);
    syncNotesRemote();
    notifyListeners();
  }

  void _sortNotes() {
    _notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _cloudSub?.cancel();
    super.dispose();
  }
}
