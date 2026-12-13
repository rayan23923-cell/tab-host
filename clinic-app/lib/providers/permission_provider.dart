import 'dart:convert';
import '../utils/permission_constants.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/clinic_user.dart';
import '../models/clinic.dart';
import '../services/firestore_service.dart';
import '../services/auth_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/firebase_guard.dart';
import 'dart:async';

/// Returned by [PermissionProvider.addUser] when the account was kept on this device because the
/// server could not be reached; it is sent automatically on the next sync.
const String kUserSavedOffline = 'SAVED_OFFLINE';

enum UserRole { admin, doctor, reception, accountant, pharmacist, laboratory, cosmetic, xrayTechnician, dentist }

class PermissionProvider with ChangeNotifier {
  ClinicUser? _currentUser;
  List<ClinicUser> _users = [];
  Map<UserRole, List<String>> _roleTemplates = {};
  Clinic? _currentClinic;
  Clinic? _controlledClinic;
  String? _originalClinicId;
  List<ClinicUser> _savedUsers = [];
  
  ClinicUser? get currentUser => _currentUser;
  List<ClinicUser> get users => _users;
  Map<UserRole, List<String>> get roleTemplates => _roleTemplates;
  Clinic? get currentClinic => _currentClinic;
  Clinic? get controlledClinic => _controlledClinic;
  List<ClinicUser> get savedUsers => _savedUsers;
  
  bool _isSyncing = false;
  bool _hasLocalChanges = false;
  bool _isInitialized = false;
  bool _isInitializing = false;
  String? _authError;
  
  bool get isSyncing => _isSyncing;
  bool get hasLocalChanges => _hasLocalChanges;
  bool get isInitialized => _isInitialized;
  String? get authError => _authError;
  
  bool get isCloudAuthenticated => safeFirebaseUser != null;

  final ClinicSystemApiService _api = ClinicSystemApiService();
  StreamSubscription? _cloudSub;

  bool get isClinicActive => _currentClinic?.isActive ?? true;
  
  bool get canModifyData {
    if (_currentUser == null) return false;
    // A super-admin used to need _controlledClinic set via enterClinic() (SuperAdminDashboard,
    // a Firestore-based multi-clinic SaaS screen with no route anywhere in this app) before they
    // could edit anything — permanently locking out every super-admin account on this
    // clinic-system-backed, single-clinic deployment. Treat them like any other user instead.
    return isClinicActive;
  }

  static List<String> get allFeatures {
    final Set<String> perms = {};
    for (var group in kPermissionGroups) {
      perms.addAll(group.allPermissions);
    }
    return perms.toList();
  }

  PermissionProvider() {
    // Lets the API client log the signed-in user back in by itself when the server has dropped
    // the session (e.g. the refresh token was refused), instead of every sync stalling silently.
    ClinicSystemApiService.sessionCredentials = () {
      final u = _currentUser;
      if (u == null || u.email.isEmpty || u.password.isEmpty) return null;
      return (email: u.email, password: u.password);
    };
  }

  Future<void> initialize() async {
    if (_isInitialized || _isInitializing) return;
    _isInitializing = true;
    try {
      debugPrint('PermissionProvider: Initializing (Recovered Step 1)...');
      await _loadData();
      debugPrint('PermissionProvider: _loadData finished. Current user: ${_currentUser?.id}');
      if (_currentUser != null) {
        debugPrint('PermissionProvider: Checking Firebase Auth session...');
        final auth = AuthService();
        final firebaseUser = safeFirebaseUser;
        if (firebaseUser == null) {
          debugPrint('PermissionProvider: No Firebase session. Attempting cloudLogin for ${_currentUser!.username}');
          if (await auth.isConnected()) {
             debugPrint('PermissionProvider: Online. Starting cloudLogin...');
            final credential = await auth.cloudLogin(
              _currentUser!.username, _currentUser!.password, 
              targetEmail: _currentUser!.email.isNotEmpty ? _currentUser!.email : null
            ).timeout(const Duration(seconds: 45), onTimeout: () {
              debugPrint('PermissionProvider: cloudLogin timeout (45s reached)');
              return null;
            });
            if (credential?.user != null) {
              final uid = credential!.user!.uid;
              await credential.user!.getIdToken(true);
              if (_currentUser!.id != uid) await updateUserId(_currentUser!.id, uid);
              // Ensure profile exists for all users
              if (_currentUser!.id.isNotEmpty) await FirestoreService().ensureProfileExists(_currentUser!);
              debugPrint('PermissionProvider: Cloud login successful');
            } else {
              debugPrint('PermissionProvider: Cloud login yielded no user (possibly error occurred)');
            }
          } else {
            debugPrint('PermissionProvider: Offline, skipping cloudLogin');
          }
        } else {
          debugPrint('PermissionProvider: Found existing Firebase session: ${firebaseUser.uid}');
          try {
            await firebaseUser.getIdToken(true);
          } catch (e) {
            debugPrint('PermissionProvider: Failed to refresh token: $e. Retrying cloudLogin...');
            await auth.cloudLogin(
              _currentUser!.username, _currentUser!.password, 
              targetEmail: _currentUser!.email.isNotEmpty ? _currentUser!.email : null
            );
          }
          if (_currentUser!.id != firebaseUser.uid) await updateUserId(_currentUser!.id, firebaseUser.uid);
          // Ensure profile exists for all users to satisfy security rules (e.g. check clinicId)
          if (_currentUser!.id.isNotEmpty) {
            await FirestoreService().ensureProfileExists(_currentUser!);
          }
        }
      }
      debugPrint('PermissionProvider: Initializing cloud listener...');
      _initCloudListener();
      _isInitialized = true;
      debugPrint('PermissionProvider: Initialized successfully');
    } catch (e) {
      debugPrint('PermissionProvider Init Error: $e');
      _authError = e.toString();
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
  }

  Future<bool> reAuthenticate() async {
    if (_currentUser == null) return false;
    _isInitializing = true;
    _authError = null;
    notifyListeners();
    
    try {
      final auth = AuthService();
      final credential = await auth.cloudLogin(
        _currentUser!.username, _currentUser!.password, 
        targetEmail: _currentUser!.email.isNotEmpty ? _currentUser!.email : null
      );
      
      if (credential?.user != null) {
        await credential!.user!.getIdToken(true);
        if (_currentUser!.id != credential.user!.uid) {
          await updateUserId(_currentUser!.id, credential.user!.uid);
        }
        await FirestoreService().ensureProfileExists(_currentUser!);
        _authError = null;
        notifyListeners();
        return true;
      }
    } catch (e) {
      _authError = e.toString();
      debugPrint('PermissionProvider: Re-auth failed: $e');
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
    return false;
  }

  /// clinic-system has no realtime push yet — these one-shot fetches are how staff accounts and
  /// role templates stay current with other devices for now, same documented gap as every other
  /// provider already migrated off Firestore.
  void _initCloudListener() {
    _cloudSub?.cancel();
    _fetchUsersFromApi();
    _fetchRoleTemplatesFromApi();
  }

  Future<void> _fetchUsersFromApi() async {
    final clinicId = _currentUser?.clinicId;
    // 'main_clinic' is the on-prem server's real clinic id (AdminBootstrap.DEFAULT_CLINIC_ID), so
    // it syncs like any other. Skipping it used to keep every staff account added on the default
    // clinic on this device only: the server never had it, so it could not be found or log in.
    if (clinicId == null || !_api.isLoggedIn) return;
    await _pushUnsyncedUsers(clinicId);
    try {
      final raw = await _api.listClinicUsers(clinicId);
      // Only active accounts are kept locally — a deactivated user (see [deleteUser]) should
      // not reappear in the visible list just because another device re-fetched.
      final serverUsers = raw
          .map((item) => ClinicUser.fromMap(ClinicSystemApiService.clinicUserResponseToJson(item)))
          .where((u) => u.isActive)
          .toList();
      bool changed = await _collapseDuplicateUsers(serverIds: {for (final su in serverUsers) su.id});
      for (var su in serverUsers) {
        final index = _indexForServerUser(su);
        if (index == -1) {
          _users.add(su);
          changed = true;
        } else if (_users[index].toMap().toString() != su.toMap().toString()) {
          // The server never returns a plaintext password (only a hash) — keep whatever this
          // device already has cached for offline/local login instead of blanking it out.
          await _takeServerId(index, su);
          changed = true;
        }
      }
      if (await _collapseDuplicateUsers(serverIds: {for (final su in serverUsers) su.id})) changed = true;
      if (changed) {
        await _saveUsers();
        _updateSavedUsersFromList();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('PermissionProvider: Error fetching users: $e');
    }
  }

  /// Re-reads the staff list from the server (and sends accounts still waiting on this device).
  Future<void> refreshUsersFromServer() => _fetchUsersFromApi();

  /// The local account the server's [su] stands for: the same id, or else the same username
  /// (an account made on this device whose server copy came back with another id).
  int _indexForServerUser(ClinicUser su) {
    final byId = _users.indexWhere((u) => u.id == su.id);
    if (byId != -1) return byId;
    final name = su.username.trim().toLowerCase();
    if (name.isEmpty) return -1;
    return _users.indexWhere((u) => u.username.trim().toLowerCase() == name && !u.isSuperAdmin);
  }

  /// Replaces the local account at [index] with the server's copy, keeping the password cached on
  /// this device (the server never sends it) and following the server's id if it differs.
  Future<void> _takeServerId(int index, ClinicUser su) async {
    final old = _users[index];
    _users[index] = su.copyWith(password: su.password.isNotEmpty ? su.password : old.password);
    if (old.id != su.id && _currentUser?.id == old.id) {
      _currentUser = _currentUser!.copyWith(id: su.id);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_user_id', su.id);
    }
  }

  /// Keeps each username once in [_users]; true when something was removed.
  Future<bool> _collapseDuplicateUsers({Set<String> serverIds = const {}}) async {
    final collapsed = collapseDuplicateUsers(_users, serverIds: serverIds, keepId: _currentUser?.id);
    if (collapsed.length == _users.length) return false;
    final currentName = _currentUser?.username.trim().toLowerCase();
    _users = collapsed;
    if (_currentUser != null && !_users.any((u) => u.id == _currentUser!.id)) {
      final kept = _users.cast<ClinicUser?>().firstWhere((u) => u!.username.trim().toLowerCase() == currentName, orElse: () => null);
      if (kept != null) {
        _currentUser = _currentUser!.copyWith(id: kept.id);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_user_id', kept.id);
      }
    }
    return true;
  }

  /// [users] with each username once. Usernames are unique in a clinic (see [addUser]), so two
  /// entries with one name are the same person. The copy kept is the server's (its id in
  /// [serverIds]), else [keepId], else one with a server-made id rather than a device-made
  /// number, else the first; a password cached on any copy is kept.
  static List<ClinicUser> collapseDuplicateUsers(List<ClinicUser> users, {Set<String> serverIds = const {}, String? keepId}) {
    int rank(ClinicUser u) {
      if (serverIds.contains(u.id)) return 0;
      if (keepId != null && u.id == keepId) return 1;
      if (!RegExp(r'^\d+$').hasMatch(u.id)) return 2;
      return 3;
    }

    final groups = <String, List<ClinicUser>>{};
    final order = <String>[];
    for (final u in users) {
      final name = u.username.trim().toLowerCase();
      final groupKey = name.isEmpty ? 'id:${u.id}' : name;
      if (!groups.containsKey(groupKey)) order.add(groupKey);
      (groups[groupKey] ??= []).add(u);
    }
    if (order.length == users.length) return users;
    final out = <ClinicUser>[];
    for (final k in order) {
      final group = groups[k]!;
      var best = group.first;
      for (final u in group) {
        if (rank(u) < rank(best)) best = u;
      }
      if (best.password.isEmpty) {
        final withPassword = group.where((u) => u.password.isNotEmpty);
        if (withPassword.isNotEmpty) best = best.copyWith(password: withPassword.first.password);
      }
      out.add(best);
    }
    return out;
  }

  void _updateSavedUsersFromList() {
    bool changed = false;
    for (int i = 0; i < _savedUsers.length; i++) {
      final updated = _users.cast<ClinicUser?>().firstWhere((u) => u?.id == _savedUsers[i].id, orElse: () => null);
      if (updated != null && _savedUsers[i].toMap().toString() != updated.toMap().toString()) {
        _savedUsers[i] = updated; changed = true;
      }
    }
    if (changed) _saveSavedUserSessions();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    await _loadRoleTemplates();
    final lastClinicId = prefs.getString('last_clinic_id') ?? 'main_clinic';
    
    // Backward compatibility for saved user sessions
    String? savedJson = prefs.getString('saved_user_sessions_$lastClinicId');
    if (savedJson == null) {
      // Try old key if new key doesn't exist
      savedJson = prefs.getString('saved_user_sessions');
      if (savedJson != null) {
        debugPrint('PermissionProvider: Migrated saved sessions to $lastClinicId');
        await prefs.setString('saved_user_sessions_$lastClinicId', savedJson);
      }
    }
    if (savedJson != null) {
      _savedUsers = (jsonDecode(savedJson) as List).map((u) => ClinicUser.fromMap(u)).toList();
    }
    
    // Backward compatibility for clinic users
    String? usersJson = prefs.getString('clinic_users_$lastClinicId');
    if (usersJson == null) {
      usersJson = prefs.getString('clinic_users');
      if (usersJson != null) {
        debugPrint('PermissionProvider: Migrated clinic users to $lastClinicId');
        await prefs.setString('clinic_users_$lastClinicId', usersJson);
      }
    }
    if (usersJson != null) {
      _users = (jsonDecode(usersJson) as List).map((u) => ClinicUser.fromMap(u)).toList();
      // Older builds could keep one account twice (a copy made on this device and the server's);
      // it showed as the same doctor twice in the treatment window.
      final collapsed = collapseDuplicateUsers(_users, keepId: prefs.getString('last_user_id'));
      if (collapsed.length != _users.length) {
        _users = collapsed;
        await prefs.setString('clinic_users_$lastClinicId', jsonEncode(_users.map((u) => u.toMap()).toList()));
      }
    }
    
    // Older builds seeded a hard-coded local "superadmin" account (known username and password, every
    // permission) on each install, which let anyone log in on the device without the server. It is removed
    // here, including from the saved logins, so it can no longer be used. Only that exact seeded account
    // goes: a real superadmin created on the server (isSuperAdmin, a different id) is untouched.
    bool isSeededSuperAdmin(ClinicUser u) => u.id == 'superadmin_id' && u.email == 'master.superadmin@azo-clinic.com';
    final hadSeeded = _users.any(isSeededSuperAdmin) || _savedUsers.any(isSeededSuperAdmin);
    if (hadSeeded) {
      _users.removeWhere(isSeededSuperAdmin);
      _savedUsers.removeWhere(isSeededSuperAdmin);
      // Written under the same clinic-scoped keys they were read from above (no current user yet at this point).
      await prefs.setString('clinic_users_$lastClinicId', jsonEncode(_users.map((u) => u.toMap()).toList()));
      await prefs.setString('saved_user_sessions_$lastClinicId', jsonEncode(_savedUsers.map((u) => u.toMap()).toList()));
    }

    // An old cleanup here deleted every local "admin" account whose password was 'admin' or
    // '79133133' on each start. Real server admins use those passwords too, so their account vanished
    // from this device at every launch: the saved login could no longer be found and the app asked
    // for the password again each time it was opened. Server accounts are no longer touched; the
    // only account still removed is the old seeded local superadmin above.

    bool changed = false;
    for (int i = 0; i < _users.length; i++) {
        if (_users[i].defaultRole == UserRole.admin && _users[i].permissions.length != allFeatures.length) {
            _users[i] = _users[i].copyWith(permissions: List.from(allFeatures));
            changed = true;
        }
        if (_users[i].defaultRole == UserRole.doctor || _users[i].defaultRole == UserRole.dentist) {
            if (!_users[i].permissions.contains('patients_view_all')) {
                _users[i].permissions.add('patients_view_all');
                changed = true;
            }
            if (_users[i].permissions.contains('stock')) { _users[i].permissions.remove('stock'); changed = true; }
            if (_users[i].permissions.contains('services')) { _users[i].permissions.remove('services'); changed = true; }
        }
    }
    if (changed) await _saveUsers();

    final lastId = prefs.getString('last_user_id');
    if (lastId != null) {
      _currentUser = _users.cast<ClinicUser?>().firstWhere((u) => u?.id == lastId, orElse: () => null);
      // Stay signed in even if the user list lost this account (older builds removed it, see
      // above): the saved login on this device still has it, so put it back instead of asking
      // for the password again.
      if (_currentUser == null) {
        final saved = _savedUsers.cast<ClinicUser?>().firstWhere((u) => u?.id == lastId, orElse: () => null);
        if (saved != null) {
          _currentUser = saved.defaultRole == UserRole.admin ? saved.copyWith(permissions: List.from(allFeatures)) : saved;
          _users.add(_currentUser!);
          await _saveUsers();
        }
      }
    }
    notifyListeners();
  }

  Future<void> _saveUsers() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clinic_users_$clinicId', jsonEncode(_users.map((u) => u.toMap()).toList()));
  }

  Future<void> setCurrentUser(ClinicUser user) async {
    ClinicUser u = user.defaultRole == UserRole.admin ? user.copyWith(permissions: List.from(allFeatures)) : user;
    _currentUser = u;
    _controlledClinic = null;
    _originalClinicId = null;
    final idx = _users.indexWhere((usr) => usr.id == u.id);
    if (idx == -1) _users.add(u); else _users[idx] = u;
    await _saveUsers();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_user_id', u.id);
    await prefs.setString('last_clinic_id', u.clinicId);
    // The app language is chosen on this device (login screen / settings) and kept there. The
    // account's own `language` is 'en' unless someone set it, and copying it here switched every
    // login back to English on the next start, whatever language had been picked.
    await _loadClinicStatus(u.clinicId);
    syncUserGlobally(u);
    await saveUserSession(u);
    _fetchUsersFromApi();
    _fetchRoleTemplatesFromApi();
    notifyListeners();
  }

  Future<void> saveUserSession(ClinicUser user) async {
    _savedUsers.removeWhere((u) => u.id == user.id);
    _savedUsers.insert(0, user);
    if (_savedUsers.length > 5) _savedUsers = _savedUsers.sublist(0, 5);
    await _saveSavedUserSessions();
    notifyListeners();
  }

  Future<void> _saveSavedUserSessions() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_user_sessions_$clinicId', jsonEncode(_savedUsers.map((u) => u.toMap()).toList()));
  }

  Future<void> forgetUserSession(String userId) async {
    _savedUsers.removeWhere((u) => u.id == userId);
    await _saveSavedUserSessions();
    notifyListeners();
  }
  
  Future<void> _loadClinicStatus(String cid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cJson = prefs.getString('clinics');
      if (cJson != null) {
        final List clinics = (jsonDecode(cJson) as List).map((c) => Clinic.fromMap(c)).toList();
        _currentClinic = clinics.cast<Clinic?>().firstWhere((c) => c?.id == cid, orElse: () => null);
      }
    } catch (_) {}
  }

  void enterClinic(Clinic clinic) {
    if (_currentUser == null) return;
    if (_originalClinicId == null) _originalClinicId = _currentUser!.clinicId;
    _controlledClinic = clinic;
    _currentClinic = clinic;
    _currentUser = _currentUser!.copyWith(clinicId: clinic.id, defaultRole: UserRole.admin, permissions: List.from(allFeatures));
    notifyListeners();
  }

  Future<void> exitClinic() async {
    if (_originalClinicId != null && _currentUser?.isSuperAdmin == true) {
      _currentUser = _currentUser!.copyWith(clinicId: _originalClinicId);
      await _loadClinicStatus(_originalClinicId!);
      _originalClinicId = null;
    }
    _controlledClinic = null;
    notifyListeners();
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null) return 'Sync Skipped: Clinic Not Ready';

    _isSyncing = true;
    notifyListeners();
    int pulled = 0; int pushed = 0;
    try {
      final raw = await _api.listClinicUsers(clinicId);
      final serverUsers = raw
          .map((item) => ClinicUser.fromMap(ClinicSystemApiService.clinicUserResponseToJson(item)))
          .where((u) => u.isActive)
          .toList();
      final Set<String> serverIds = {};
      for (var su in serverUsers) {
        serverIds.add(su.id);
        final index = _indexForServerUser(su);
        if (index == -1) { _users.add(su); pulled++; } else { await _takeServerId(index, su); }
      }
      await _collapseDuplicateUsers(serverIds: serverIds);
      await _saveUsers();
      for (var u in _users) {
        if (!serverIds.contains(u.id) && !u.isSuperAdmin) {
          try {
            final created = await _api.createClinicUser(
              clinicId: clinicId,
              username: u.username,
              email: u.email,
              password: u.password,
              defaultRole: u.defaultRole.name,
              permissions: u.permissions,
            );
            final serverId = created['id'] as String;
            if (serverId != u.id) await updateUserId(u.id, serverId);
            pushed++;
          } catch (e) {
            debugPrint('PermissionProvider: push failed for user ${u.username}: $e');
          }
        }
      }
    } catch (e) {
      _isSyncing = false; notifyListeners();
      return 'Sync Error: $e';
    }
    _isSyncing = false; notifyListeners();
    return 'Users Synced: pulled $pulled, pushed $pushed';
  }

  Future<void> syncUserGlobally(ClinicUser user) async {
    try { if (await AuthService().isConnected()) await FirestoreService().saveUserProfile(user); } catch (_) {}
    _hasLocalChanges = true;
  }

  /// Creates the staff account through clinic-system. The server always mints its own id
  /// (unlike most other domains here, it never accepts a client-supplied one), so [user]'s
  /// locally-generated id is reconciled to the real one via [updateUserId] once the request
  /// succeeds.
  ///
  /// Returns null when the server stored the account. When the server refuses it (e.g. the
  /// username or email is already used) the local copy is dropped again and the server's reason
  /// is returned, so the screen can say why instead of showing a user that doesn't exist. When
  /// the server can't be reached the account stays on this device and [kUserSavedOffline] is
  /// returned; it is sent on the next successful sync ([_pushUnsyncedUsers]).
  Future<String?> addUser(ClinicUser user) async {
    ClinicUser u = user.defaultRole == UserRole.admin ? user.copyWith(permissions: List.from(allFeatures)) : user;
    u = u.copyWith(username: u.username.trim(), email: u.email.trim());
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final dup = _users.any((x) => x.id != u.id && x.username.trim().toLowerCase() == u.username.toLowerCase());
    if (dup) return 'USERNAME_TAKEN';
    _users.add(u); _hasLocalChanges = true; await _saveUsers();
    notifyListeners();
    String? result;
    try {
      await _createOnServer(clinicId, u);
    } on ClinicSystemApiException catch (e) {
      debugPrint('PermissionProvider: create user failed for ${u.username}: $e');
      if (e.statusCode != null && e.statusCode! >= 400 && e.statusCode! < 500 && e.statusCode != 401) {
        _users.removeWhere((x) => x.id == u.id);
        await _saveUsers();
        result = e.code;
      } else {
        result = kUserSavedOffline;
      }
    } catch (e) {
      debugPrint('PermissionProvider: create user failed for ${u.username}: $e');
      result = kUserSavedOffline;
    }
    notifyListeners();
    return result;
  }

  Future<void> _createOnServer(String clinicId, ClinicUser u) async {
    final created = await _api.createClinicUser(
      clinicId: clinicId,
      username: u.username,
      email: u.email,
      password: u.password,
      defaultRole: u.defaultRole.name,
      permissions: u.permissions,
    );
    final serverId = created['id'] as String;
    if (serverId != u.id) await updateUserId(u.id, serverId);
    // The server fills in a placeholder email for username-only accounts; keep it in step.
    final serverEmail = created['email'] as String?;
    final idx = _users.indexWhere((x) => x.id == serverId);
    if (idx != -1 && serverEmail != null && _users[idx].email != serverEmail) {
      _users[idx] = _users[idx].copyWith(email: serverEmail);
      await _saveUsers();
    }
  }

  /// Accounts added while the server was unreachable (or by older builds that never sent
  /// accounts of the default clinic) still carry the device-made numeric id. Send them now.
  Future<void> _pushUnsyncedUsers(String clinicId) async {
    final pending = _users.where((u) => !u.isSuperAdmin && u.password.isNotEmpty && RegExp(r'^\d+$').hasMatch(u.id)).toList();
    for (final u in pending) {
      try {
        await _createOnServer(clinicId, u);
      } catch (e) {
        debugPrint('PermissionProvider: push of pending user ${u.username} failed: $e');
      }
    }
  }

  Future<void> updateUser(ClinicUser user) async {
    final idx = _users.indexWhere((u) => u.id == user.id);
    if (idx == -1) return;
    final oldEmail = _users[idx].email;
    ClinicUser u = user.defaultRole == UserRole.admin ? user.copyWith(permissions: List.from(allFeatures)) : user;
    _users[idx] = u;
    if (_currentUser?.id == u.id) _currentUser = u;
    _hasLocalChanges = true; await _saveUsers();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    {
      try {
        await _api.updateClinicUser(
          clinicId: clinicId,
          userId: u.id,
          username: u.username,
          email: u.email,
          defaultRole: u.defaultRole.name,
          permissions: u.permissions,
          isActive: u.isActive,
          language: u.language,
        );
      } catch (e) {
        debugPrint('PermissionProvider: update user failed for ${u.username}: $e');
      }
    }
    if (oldEmail != u.email && u.email.contains('@')) {
      final auth = AuthService();
      if (auth.currentUser?.uid == u.id) {
        try { await auth.updateEmail(u.email); } catch (_) {}
      }
    }
    notifyListeners();
  }

  ClinicUser? findUserByUsernameOrEmail(String identifier) {
    try {
      return _users.firstWhere((u) => u.username.toLowerCase() == identifier.toLowerCase() || u.email.toLowerCase() == identifier.toLowerCase());
    } catch (_) { return null; }
  }

  /// clinic-system has no hard-delete for staff accounts (their id may be referenced by
  /// patients, prescriptions, ...) — this deactivates the account server-side (`isActive:
  /// false`) instead, matching the server's own design, while still removing it from this
  /// device's visible list immediately.
  Future<void> deleteUser(String id) async {
    final idx = _users.indexWhere((u) => u.id == id);
    if (idx == -1) return;
    final user = _users[idx];
    _users.removeAt(idx);
    if (_currentUser?.id == id && _users.isNotEmpty) _currentUser = _users.first;
    _hasLocalChanges = true;
    await _saveUsers();
    final clinicId = _currentUser?.clinicId ?? user.clinicId;
    {
      try {
        await _api.updateClinicUser(
          clinicId: clinicId,
          userId: user.id,
          username: user.username,
          email: user.email,
          defaultRole: user.defaultRole.name,
          permissions: user.permissions,
          isActive: false,
          language: user.language,
        );
      } catch (e) {
        debugPrint('PermissionProvider: deactivate user failed for ${user.username}: $e');
      }
    }
    notifyListeners();
  }

  /// Uploads [imageFile] to clinic-system as [userId]'s avatar (self, or any user when the
  /// caller holds `system_users`, matching the server's own authorization) and stores the
  /// returned server path locally. Returns false (and leaves the user unchanged) if there's no
  /// real clinic-system clinic yet or the upload fails — same "swallow and log" treatment as
  /// every other background sync call in this provider.
  Future<bool> updateProfileImage(String userId, File imageFile) async {
    final index = _users.indexWhere((u) => u.id == userId);
    if (index == -1) return false;

    // The super-admin account (see _loadData) is local-only — it has no matching record on the
    // clinic-system server, so the server-side avatar upload always fails for it. Save the
    // picture on-device instead, the same way patient photos fall back to a local file path
    // when there's no server copy to point at.
    if (_users[index].isSuperAdmin) {
      try {
        final localPath = await _saveProfileImageLocally(userId, imageFile);
        final updatedUser = _users[index].copyWith(profileImage: localPath);
        _users[index] = updatedUser;
        if (_currentUser?.id == userId) _currentUser = updatedUser;
        await _saveUsers();
        notifyListeners();
        return true;
      } catch (e) {
        debugPrint('PermissionProvider: local profile image save failed for $userId: $e');
        return false;
      }
    }

    final clinicId = _currentUser?.clinicId;
    // 'main_clinic' is clinic-system's real, working clinic id for this on-prem deployment —
    // not the legacy Firebase placeholder it looks like — so it must not be excluded here.
    if (clinicId == null) return false;
    try {
      final response = await _api.uploadUserProfileImage(clinicId: clinicId, userId: userId, file: imageFile);
      final imagePath = response['profileImage'] as String?;
      final updatedUser = _users[index].copyWith(profileImage: imagePath);
      _users[index] = updatedUser;
      if (_currentUser?.id == userId) _currentUser = updatedUser;
      await _saveUsers();
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('PermissionProvider: profile image upload failed for $userId: $e');
      return false;
    }
  }

  Future<String> _saveProfileImageLocally(String userId, File file) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/profile_images');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    // Named by user id (not a timestamp) so re-uploading overwrites the previous picture
    // instead of accumulating orphaned files on-device. Flutter's image cache keys FileImage by
    // path, so without evicting it here a re-upload would keep showing the old bytes until the
    // cache happened to clear on its own.
    final savedImage = await file.copy('${dir.path}/$userId${p.extension(file.path)}');
    await FileImage(savedImage).evict();
    return savedImage.path;
  }

  Future<void> updateUserId(String oldId, String newId) async {
    final idx = _users.indexWhere((u) => u.id == oldId);
    if (idx != -1) {
      _users[idx] = _users[idx].copyWith(id: newId);
      if (_currentUser?.id == oldId) {
        _currentUser = _users[idx];
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_user_id', newId);
      }
      await _saveUsers();
    }
    notifyListeners();
  }

  bool canAccess(String feature) {
    if (_currentUser == null) return false;
    if (_currentUser!.defaultRole == UserRole.admin || _currentUser!.permissions.contains('admin')) return true;
    return _currentUser!.permissions.contains(feature);
  }

  Future<void> _loadRoleTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    final tJson = prefs.getString('role_templates');
    if (tJson != null) {
      final decoded = jsonDecode(tJson) as Map;
      _roleTemplates = decoded.map((k, v) => MapEntry(UserRole.values[int.parse(k.toString())], List<String>.from(v)));
    }
    if (_roleTemplates.isEmpty || _areTemplatesOutdated()) {
       _roleTemplates = {
          UserRole.admin: List.from(allFeatures),
          UserRole.doctor: ['patients', 'patients_view_all', 'patients_create', 'prescription', 'history', 'queue', 'catalog', 'medical_conditions', 'notes', 'messages', 'todo', 'appointments', 'expenses', 'logs', 'patient_tabs_basic', 'patient_tabs_anamnesis', 'patient_tabs_photos', 'patient_tabs_radiographs', 'patient_tabs_stl', 'patient_tabs_dental_chart', 'patient_tabs_perio', 'patient_tabs_ortho', 'patient_tabs_oral_exam', 'patient_tabs_treatment_plan', 'patient_tabs_prescription', 'patient_tabs_ratings', 'patient_tabs_follow_ups', 'patient_tabs_costs', 'patient_tabs_xray', 'laboratory_view', 'cosmetic_view', 'patients_list', 'lab_tabs_requests', 'lab_tabs_catalog', 'lab_tabs_groups', 'lab_tabs_offers', 'lab_tabs_calculators', 'xray_tabs_catalog', 'xray_tabs_pending', 'xray_tabs_completed', 'pharmacy', 'pharmacy_tabs_inventory', 'pharmacy_tabs_sales', 'pharmacy_tabs_smart_add', 'pharmacy_tabs_drug_cats', 'pharmacy_tabs_form_cats', 'pharmacy_tabs_boxes', 'pharmacy_tabs_pending', 'pharmacy_tabs_alerts', 'pharmacy_tabs_history', 'pharmacy_tabs_label', 'x_ray', 'cosmetic', 'cosmetic_create', 'cosmetic_edit', 'cosmetic_delete', 'cosmetic_tabs_laser', 'cosmetic_tabs_botox', 'cosmetic_tabs_filler', 'cosmetic_tabs_skincare', 'inventory_todo', 'dashboard_todo', 'printers', 'templates'],
          UserRole.reception: ['patients', 'patients_create', 'patients_list', 'queue', 'history', 'appointments', 'todo', 'notes', 'messages', 'patient_tabs_basic', 'patient_tabs_follow_ups', 'lab_tabs_requests', 'xray_tabs_pending'],
          UserRole.accountant: ['cost', 'history', 'services', 'notes', 'expenses', 'patient_tabs_costs', 'acc_tabs_incoming', 'acc_tabs_pending', 'acc_tabs_completed'],
          UserRole.pharmacist: pharmacistPermissions,
          UserRole.laboratory: ['patients', 'patients_list', 'queue', 'laboratory', 'laboratory_create', 'laboratory_edit', 'laboratory_delete', 'lab_tabs_requests', 'lab_tabs_catalog', 'lab_tabs_groups', 'lab_tabs_offers', 'lab_tabs_calculators', 'patient_tabs_basic', 'patient_tabs_xray', 'laboratory_view', 'x_ray', 'logs'],
          UserRole.cosmetic: ['patients', 'patients_list', 'queue', 'cosmetic', 'cosmetic_create', 'cosmetic_edit', 'cosmetic_delete', 'cosmetic_tabs_laser', 'cosmetic_tabs_botox', 'cosmetic_tabs_filler', 'cosmetic_tabs_skincare', 'patient_tabs_basic', 'patient_tabs_photos', 'cosmetic_view', 'logs'],
          UserRole.xrayTechnician: ['patients', 'patients_list', 'queue', 'x_ray', 'x_ray_create', 'x_ray_edit', 'x_ray_delete', 'xray_tabs_catalog', 'xray_tabs_pending', 'xray_tabs_completed', 'patient_tabs_basic', 'patient_tabs_xray', 'patient_tabs_stl', 'logs'],
          UserRole.dentist: ['patients', 'patients_view_all', 'patients_create', 'prescription', 'history', 'queue', 'catalog', 'medical_conditions', 'notes', 'messages', 'todo', 'appointments', 'expenses', 'logs', 'patient_tabs_basic', 'patient_tabs_anamnesis', 'patient_tabs_photos', 'patient_tabs_radiographs', 'patient_tabs_stl', 'patient_tabs_dental_chart', 'patient_tabs_perio', 'patient_tabs_ortho', 'patient_tabs_oral_exam', 'patient_tabs_treatment_plan', 'patient_tabs_prescription', 'patient_tabs_ratings', 'patient_tabs_follow_ups', 'patient_tabs_costs', 'patient_tabs_xray', 'laboratory_view', 'cosmetic_view', 'patients_list', 'lab_tabs_requests', 'lab_tabs_catalog', 'lab_tabs_groups', 'lab_tabs_offers', 'lab_tabs_calculators', 'xray_tabs_catalog', 'xray_tabs_pending', 'xray_tabs_completed', 'pharmacy', 'x_ray', 'inventory_todo', 'dashboard_todo', 'printers', 'templates'],
       };
       await _saveRoleTemplates();
    }
  }

  Future<void> _saveRoleTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('role_templates', jsonEncode(_roleTemplates.map((k, v) => MapEntry(k.index.toString(), v))));
  }

  /// Everything a pharmacist works with: the whole pharmacy (selling, stock, receiving, returns,
  /// debts, suppliers, shift, counts, prices, reports, settings), the drug catalogue and stock,
  /// and the queue and patient list to fill prescriptions.
  static const pharmacistPermissions = [
    'pharmacy', 'pharmacy_create', 'pharmacy_edit',
    'pharmacy_tabs_alerts', 'pharmacy_tabs_sales', 'pharmacy_tabs_pending', 'pharmacy_tabs_inventory',
    'pharmacy_tabs_smart_add', 'pharmacy_tabs_history', 'pharmacy_tabs_drug_cats', 'pharmacy_tabs_form_cats',
    'pharmacy_tabs_boxes', 'pharmacy_tabs_suppliers', 'pharmacy_tabs_label',
    'pharmacy_returns', 'pharmacy_customers', 'pharmacy_supplier_accounts', 'pharmacy_shift',
    'pharmacy_insights', 'pharmacy_stock_count', 'pharmacy_price_tools', 'pharmacy_settings',
    'stock', 'catalog', 'patients', 'patients_list', 'queue', 'inventory_todo', 'messages', 'notes', 'todo', 'printers',
  ];

  bool _areTemplatesOutdated() {
    // The pharmacist template could not even open the pharmacy: refresh it on cached devices.
    if (!(_roleTemplates[UserRole.pharmacist] ?? const []).contains('pharmacy_shift')) return true;
    final admin = _roleTemplates[UserRole.admin] ?? [];
    if (!admin.contains('clinic_info') || !admin.contains('archived_patients')) return true;
    if (!_roleTemplates.containsKey(UserRole.laboratory) || !_roleTemplates.containsKey(UserRole.dentist)) return true;
    // Doctor/dentist used to carry admin-adjacent permissions (system_users, subscription,
    // printing_settings) and lack patients_create entirely — force a refresh onto already
    // cached devices, not just fresh installs.
    final doctor = _roleTemplates[UserRole.doctor] ?? [];
    if (doctor.contains('system_users') || !doctor.contains('patients_create')) return true;
    // Staff messaging is new — force a refresh so already-cached doctor/reception templates
    // pick up the 'messages' permission instead of only granting it on a fresh install.
    final reception = _roleTemplates[UserRole.reception] ?? [];
    if (!doctor.contains('messages') || !reception.contains('messages')) return true;
    // The STL/3D scans tab is new — force a refresh so already-cached doctor/dentist/xray
    // technician templates pick up 'patient_tabs_stl' instead of only granting it on a fresh install.
    final xrayTechnician = _roleTemplates[UserRole.xrayTechnician] ?? [];
    if (!doctor.contains('patient_tabs_stl') || !xrayTechnician.contains('patient_tabs_stl')) return true;
    // The periodontal chart tab is new: same refresh for doctor/dentist templates.
    final dentist = _roleTemplates[UserRole.dentist] ?? [];
    if (!doctor.contains('patient_tabs_perio') || !dentist.contains('patient_tabs_perio')) return true;
    // The orthodontic chart tab is new too.
    if (!doctor.contains('patient_tabs_ortho') || !dentist.contains('patient_tabs_ortho')) return true;
    return false;
  }

  Future<void> updateRoleTemplate(UserRole role, List<String> permissions) async {
    _roleTemplates[role] = List.from(permissions);
    await _saveRoleTemplates();
    final clinicId = _currentUser?.clinicId;
    if (clinicId != null) {
      try {
        await _api.upsertRoleTemplate(clinicId: clinicId, role: role.name, permissions: permissions);
      } catch (e) {
        debugPrint('PermissionProvider: sync role template failed for ${role.name}: $e');
      }
    }
    notifyListeners();
  }

  /// Only a clinic's own *customizations* live server-side — a role with no row there simply
  /// hasn't been customized yet, so the built-in default from [_loadRoleTemplates] above is left
  /// untouched for it. See `ClinicSystemApiService.listRoleTemplates`'s doc comment.
  Future<void> _fetchRoleTemplatesFromApi() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || !_api.isLoggedIn) return;
    try {
      final raw = await _api.listRoleTemplates(clinicId);
      if (raw.isEmpty) return;
      for (var row in raw) {
        final dartRoleName = ClinicSystemApiService.serverRoleNameToDartName(row['role'] as String);
        final role = UserRole.values.firstWhere((r) => r.name == dartRoleName, orElse: () => UserRole.reception);
        _roleTemplates[role] = List<String>.from(row['permissions'] ?? []);
      }
      await _saveRoleTemplates();
      notifyListeners();
    } catch (e) {
      debugPrint('PermissionProvider: Error fetching role templates: $e');
    }
  }

  List<String> getRoleNameForEnum(UserRole role) => [role.toString().split('.').last];
  List<String> getRoleTemplate(UserRole role) => List.from(_roleTemplates[role] ?? []);
  List<String> getDefaultPermissions(UserRole role) => getRoleTemplate(role);
  String getRoleName() => _currentUser == null ? 'NONE' : _currentUser!.defaultRole.toString().split('.').last.toUpperCase();

  Future<void> logout() async {
    _currentUser = null; _controlledClinic = null; _originalClinicId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('last_user_id');
    try { await AuthService().signOut(); } catch (e) {}
    notifyListeners();
  }

  @override
  void dispose() { _cloudSub?.cancel(); super.dispose(); }
}
