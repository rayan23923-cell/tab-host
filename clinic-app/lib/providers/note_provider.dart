import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/note.dart';
import '../models/remote_command.dart';
import '../services/remote_sync_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import '../models/clinic_user.dart';
import 'dart:async';

class NoteProvider with ChangeNotifier {
  static const String _entityType = 'notes';

  List<Note> _notes = [];
  bool _isLoading = false;
  bool _hasMore = true;
  ClinicUser? _currentUser;

  /// Ids of notes saved locally that haven't reached clinic-system yet (a failed
  /// create/update, or one made while offline) — seeded from the local DB at load
  /// time, drained as pushes succeed, and retried automatically once connectivity
  /// returns (see [_initConnectivityListener]).
  Set<String> _pendingSyncIds = {};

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
  final LocalDbService _localDb = LocalDbService();
  StreamSubscription? _remoteSub;
  StreamSubscription? _cloudSub;
  StreamSubscription? _connectivitySub;

  NoteProvider() {
    _loadNotes();
    _initRemoteListener();
    _initConnectivityListener();
    // Cloud listener init moved to updateCurrentUser to ensure filter is applied
  }

  void _initRemoteListener() {
    _remoteSub = _remoteService.onCommandReceived.listen((command) {
      if (command.type == RemoteCommandType.syncNotes) {
        final List<dynamic> data = command.data['notes'];
        _notes = data.map((e) => Note.fromJson(e)).toList();
        _sortNotes();
        for (final n in _notes) {
          _localDb.saveEntity(_entityType, n.toJson(), isSynced: true);
        }
        notifyListeners();
      }
    });
  }

  /// Same pattern as `PatientProvider._initConnectivityListener` — flush anything
  /// that couldn't reach clinic-system the moment the network comes back, instead
  /// of waiting for someone to open the Notes tab again.
  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        syncPendingNotes();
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

  /// Merges the server's list into [_notes] rather than replacing it outright —
  /// a note with a pending local edit (in [_pendingSyncIds]) is left alone here so
  /// a routine refresh can't clobber an offline edit before it's had a chance to
  /// push (see [_reconcileWithServer], which pushes it).
  Future<void> _fetchNotes() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        _hasMore = false;
        return;
      }
      final raw = await _api.listNotes(clinicId);
      final fetched = raw.map((item) => Note.fromJson(ClinicSystemApiService.noteResponseToJson(item))).toList();
      for (final n in fetched) {
        if (_pendingSyncIds.contains(n.id)) continue;
        final index = _notes.indexWhere((existing) => existing.id == n.id);
        if (index == -1) {
          _notes.add(n);
        } else {
          _notes[index] = n;
        }
        await _localDb.saveEntity(_entityType, n.toJson(), isSynced: true);
      }
      _sortNotes();
      _hasMore = false;
    } catch (e) {
      debugPrint('Error fetching notes: $e');
      _hasMore = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls clinic-system's note list and pushes any local note it's missing or
  /// out of date on. Shared by the manual "sync now" action ([syncWithCloudBidirectional],
  /// which shows a loading state) and the quiet automatic retry ([syncPendingNotes],
  /// which doesn't).
  Future<String> _reconcileWithServer({required bool showLoading}) async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) {
      debugPrint('NoteProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listNotes(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverNote = Note.fromJson(ClinicSystemApiService.noteResponseToJson(item));
        serverIds.add(serverNote.id);
        // A pending local edit is newer than whatever the server has — keep it and
        // push it below instead of overwriting it with the stale server copy.
        if (_pendingSyncIds.contains(serverNote.id)) continue;

        final index = _notes.indexWhere((n) => n.id == serverNote.id);
        if (index == -1) {
          _notes.add(serverNote);
          pulled++;
        } else {
          _notes[index] = serverNote;
        }
        await _localDb.saveEntity(_entityType, serverNote.toJson(), isSynced: true);
      }

      _sortNotes();

      for (final id in _pendingSyncIds.toList()) {
        final index = _notes.indexWhere((n) => n.id == id);
        if (index == -1) continue;
        final note = _notes[index];
        final noteToSync = note.clinicId.isEmpty ? note.copyWith(clinicId: clinicId) : note;
        try {
          if (serverIds.contains(id)) {
            await _api.updateNote(clinicId: clinicId, noteId: id, title: noteToSync.title, content: noteToSync.content);
          } else {
            await _api.createNote(clinicId: clinicId, noteJson: noteToSync.toJson());
          }
          await _markSynced(id);
          pushed++;
        } catch (e) {
          debugPrint('NoteProvider: push failed for $id: $e');
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Notes): $e');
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
    return 'Notes Synced: pulled $pulled, pushed $pushed';
  }

  Future<String> syncWithCloudBidirectional() => _reconcileWithServer(showLoading: true);

  /// Quiet counterpart of [syncWithCloudBidirectional] fired automatically when
  /// connectivity returns — a no-op unless there's actually something pending.
  Future<void> syncPendingNotes() async {
    if (_pendingSyncIds.isEmpty) return;
    debugPrint('NoteProvider: connectivity restored, retrying ${_pendingSyncIds.length} unsynced note(s)...');
    await _reconcileWithServer(showLoading: false);
  }

  Future<void> _markSynced(String id) async {
    _pendingSyncIds.remove(id);
    await _localDb.updateEntitySyncStatus(_entityType, id, true);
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
      await _migrateLegacyPrefsIfNeeded(clinicId);
      final localData = await _localDb.getEntities(_entityType, clinicId);
      _notes = localData.map((e) => Note.fromJson(e)).toList();
      _sortNotes();
      _pendingSyncIds = await _localDb.getUnsyncedEntityIds(_entityType, clinicId);
    } catch (e) {
      debugPrint('Error loading notes: $e');
      _notes = [];
    }
    notifyListeners();
  }

  /// One-time import of the old whole-list `SharedPreferences` blob into the
  /// per-record `entity_cache` table, for installs upgrading from before this
  /// provider had per-note offline sync. Existing notes are trusted to have
  /// already reached the server (that's what the old fire-and-forget API calls
  /// were for) so they're marked synced rather than re-pushed as new.
  Future<void> _migrateLegacyPrefsIfNeeded(String clinicId) async {
    if (!await _localDb.isEntityCacheEmpty(_entityType, clinicId)) return;
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('notes_$clinicId');
    if (data == null) return;
    try {
      final List<dynamic> jsonList = jsonDecode(data);
      for (final e in jsonList) {
        await _localDb.saveEntity(_entityType, Map<String, dynamic>.from(e as Map), isSynced: true);
      }
      await prefs.remove('notes_$clinicId');
      debugPrint('NoteProvider: migrated ${jsonList.length} legacy note(s) from SharedPreferences');
    } catch (e) {
      debugPrint('NoteProvider: legacy migration failed: $e');
    }
  }

  Future<void> addNote(String title, String content) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final newNote = Note(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      content: content,
      updatedAt: DateTime.now(),
      clinicId: clinicId,
    );
    _notes.insert(0, newNote);
    _pendingSyncIds.add(newNote.id);
    await _localDb.saveEntity(_entityType, newNote.toJson(), isSynced: false);
    notifyListeners();

    try {
      await _api.createNote(clinicId: clinicId, noteJson: newNote.toJson());
      await _markSynced(newNote.id);
    } catch (e) {
      debugPrint('NoteProvider: create failed for ${newNote.id}: $e');
    }
    syncNotesRemote();
    notifyListeners();
  }

  Future<void> updateNote(String id, String title, String content) async {
    final index = _notes.indexWhere((n) => n.id == id);
    if (index == -1) return;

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
    _pendingSyncIds.add(id);
    await _localDb.saveEntity(_entityType, updated.toJson(), isSynced: false);
    notifyListeners();

    try {
      await _api.updateNote(clinicId: clinicId, noteId: id, title: title, content: content);
      await _markSynced(id);
    } catch (e) {
      debugPrint('NoteProvider: update failed for $id: $e');
    }
    syncNotesRemote();
    notifyListeners();
  }

  Future<void> deleteNote(String id) async {
    _notes.removeWhere((n) => n.id == id);
    _pendingSyncIds.remove(id);
    await _localDb.deleteEntity(_entityType, id);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteNote(clinicId: clinicId, noteId: id);
    } catch (e) {
      debugPrint('NoteProvider: delete failed for $id: $e');
    }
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
    _connectivitySub?.cancel();
    super.dispose();
  }
}
