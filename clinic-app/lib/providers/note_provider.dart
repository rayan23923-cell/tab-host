import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/note.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import '../models/clinic_user.dart';
import 'dart:async';

class NoteProvider with ChangeNotifier {
  List<Note> _notes = [];
  bool _isLoading = false;
  bool _hasMore = true;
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
  final ClinicSystemApiService _api = ClinicSystemApiService();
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

  /// clinic-system has no realtime push yet — re-fetching via
  /// `fetchInitialNotes`/`syncWithCloudBidirectional` is how this stays
  /// current with other devices for now, same documented gap as elsewhere.
  void _initCloudListener() {
    _cloudSub?.cancel();
  }

  Future<void> fetchInitialNotes() async {
    if (_isLoading && _notes.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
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
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        _hasMore = false;
        return;
      }
      final raw = await _api.listNotes(clinicId);
      _notes = raw.map((item) => Note.fromJson(ClinicSystemApiService.noteResponseToJson(item))).toList();
      _sortNotes();
      _hasMore = false;
      await _saveNotes();
    } catch (e) {
      debugPrint('Error fetching notes: $e');
      _hasMore = false;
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
      final raw = await _api.listNotes(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
         final serverNote = Note.fromJson(ClinicSystemApiService.noteResponseToJson(item));
         serverIds.add(serverNote.id);

         final index = _notes.indexWhere((n) => n.id == serverNote.id);
         if (index == -1) {
           _notes.add(serverNote);
           pulled++;
         } else {
           _notes[index] = serverNote;
         }
      }

      _sortNotes();
      await _saveNotes();

      for (var n in _notes) {
        if (!serverIds.contains(n.id)) {
          final noteToSync = n.clinicId.isEmpty ? n.copyWith(clinicId: clinicId) : n;
          try {
            await _api.createNote(clinicId: clinicId, noteJson: noteToSync.toJson());
            pushed++;
          } catch (e) {
            debugPrint('NoteProvider: push failed for ${n.id}: $e');
          }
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
    _api.createNote(clinicId: clinicId, noteJson: newNote.toJson()).catchError((e) {
      debugPrint('NoteProvider: create failed for ${newNote.id}: $e');
      return <String, dynamic>{};
    });
    syncNotesRemote();
    notifyListeners();
  }

  void updateNote(String id, String title, String content) {
    final index = _notes.indexWhere((n) => n.id == id);
    if (index != -1) {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      final updated = Note(
        id: id,
        title: title,
        content: content,
        updatedAt: DateTime.now(),
        clinicId: clinicId,
      );
      _notes[index] = updated;
      _sortNotes();
      _saveNotes();
      _api.updateNote(clinicId: clinicId, noteId: id, title: title, content: content).catchError((e) {
        debugPrint('NoteProvider: update failed for $id: $e');
        return <String, dynamic>{};
      });
      syncNotesRemote();
      notifyListeners();
    }
  }

  void deleteNote(String id) {
    _notes.removeWhere((n) => n.id == id);
    _saveNotes();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _api.deleteNote(clinicId: clinicId, noteId: id).catchError((e) {
      debugPrint('NoteProvider: delete failed for $id: $e');
    });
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
