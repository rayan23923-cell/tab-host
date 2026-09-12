import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/activity_log.dart';
import '../services/firebase_sync_service.dart';
import '../services/auth_service.dart';
import '../models/clinic_user.dart';

class LogProvider with ChangeNotifier {
  List<ActivityLog> _logs = [];
  bool _isLoading = false;
  bool _hasMore = true;
  DocumentSnapshot? _lastSnapshot;
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final AuthService _auth = AuthService();
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _logs.clear();
      _lastSnapshot = null;
      _hasMore = true;
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         fetchInitialLogs();
         syncLogs();
      } else {
         debugPrint('LogProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  List<ActivityLog> get logs => List.unmodifiable(_logs);
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;

  LogProvider() {
    // Initial fetch moved to updateCurrentUser to ensure filter is applied
  }

  Future<void> fetchInitialLogs() async {
    if (_isLoading) return;
    _isLoading = true;
    _hasMore = true;
    _lastSnapshot = null;
    _logs = [];
    notifyListeners();

    await _fetchLogs();
  }

  Future<void> fetchMoreLogs() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchLogs();
  }

  String? _filterUserId;

  void setFilterUser(String? userId) {
    _filterUserId = userId;
    fetchInitialLogs();
  }

  Future<void> _fetchLogs() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'activity_logs',
        limit: 20,
        startAfter: _lastSnapshot,
        orderByField: 'timestamp',
        descending: true,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
        additionalFilters: _filterUserId != null ? {'userId': _filterUserId} : null,
      );

      if (snapshot.docs.isNotEmpty) {
        final newLogs = snapshot.docs.map((doc) => ActivityLog.fromJson(doc.data())).toList();
        _logs.addAll(newLogs);
        _lastSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 20) {
          _hasMore = false;
        }
      } else {
        _hasMore = false;
      }
    } catch (e) {
      debugPrint('Error fetching logs: $e');
      _hasMore = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addLog({
    required String action,
    required String entityType,
    required String entityId,
    required String details,
  }) async {
    final user = _auth.currentUser;
    final userName = user?.email ?? 'System/Admin';
    final userId = user?.uid;

    final log = ActivityLog(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      userName: userName,
      action: action,
      entityType: entityType,
      entityId: entityId,
      details: details,
      timestamp: DateTime.now(),
      clinicId: _currentUser?.clinicId ?? 'main_clinic',
    );

    _logs.insert(0, log);
    notifyListeners();

    await _firebaseSync.syncData('activity_logs', log.id, log.toJson());
  }

  Future<void> syncLogs() async {
    _isLoading = true;
    notifyListeners();
    try {
      final data = await _firebaseSync.fetchCollection(
        'activity_logs',
        clinicId: _currentUser?.clinicId ?? 'main_clinic'
      );
      if (data != null && data.isNotEmpty) {
        _logs = data.map((item) => ActivityLog.fromJson(item)).toList();
        _logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      }
    } catch (e) {
      debugPrint('Error syncing logs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
  
  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('LogProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    try {
        await fetchInitialLogs();
        await syncLogs();
        return "Logs synced";
    } catch (e) {
        return "Log sync error: $e";
    }
  }
}
