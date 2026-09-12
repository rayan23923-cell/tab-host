import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/notification_service.dart';
import '../models/clinic_user.dart';
import '../providers/permission_provider.dart';
import '../services/firebase_sync_service.dart';
import 'dart:async';
import '../models/lab_request.dart';
import '../models/xray_request.dart';
import '../models/prescription.dart';
import '../models/patient.dart';
import '../models/cosmetic_service.dart';

class NotificationControlProvider with ChangeNotifier {
  bool _initialized = false;
  
  // Settings keys
  static const String keyLabRequests = 'notify_lab_requests';
  static const String keyPharmacyRequests = 'notify_pharmacy_requests';
  static const String keyXRayRequests = 'notify_xray_requests';
  static const String keyCosmeticRequests = 'notify_cosmetic_requests';
  static const String keyResultsReady = 'notify_results_ready';
  static const String keyPatientAssigned = 'notify_patient_assigned';

  // State
  bool labRequests = true;
  bool pharmacyRequests = true;
  bool xrayRequests = true;
  bool cosmeticRequests = true;
  bool resultsReady = true;
  bool patientAssigned = true;

  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final Map<String, StreamSubscription> _subs = {};
  
  // Track known IDs to avoid re-notifying on startup
  final Set<String> _knownRequestIds = {};
  final Map<String, String> _requestStatusMap = {}; // ID -> Status
  bool _isFirstLoad = true;

  NotificationControlProvider() {
    _loadSettings();
  }

  void initListeners(PermissionProvider permissionProvider) {
    if (_subs.isNotEmpty) return; // Already initialized

    _setupListener('lab_requests', (data) {
      final requests = data.map((d) => LabRequest.fromMap(d)).toList();
      for (var r in requests) {
        _handleRequestUpdate(
          id: r.id,
          status: r.status,
          type: 'lab_request',
          title: 'New Lab Request',
          body: 'New request for ${r.patientName}',
          completedTitle: 'Lab Result Ready',
          completedBody: 'Results ready for ${r.patientName}',
          targetDoctorId: r.requestedByDoctorId,
          payload: 'lab_request',
          permissions: permissionProvider,
        );
      }
    });

    _setupListener('xray_requests', (data) {
      final requests = data.map((d) => XRayRequest.fromJson(d)).toList();
      for (var r in requests) {
        _handleRequestUpdate(
          id: r.id,
          status: r.status,
          type: 'xray_request',
          title: 'New X-Ray Request',
          body: 'New request for ${r.patientName}',
          completedTitle: 'X-Ray Result Ready',
          completedBody: 'Results ready for ${r.patientName}',
          targetDoctorId: r.requestedByDoctorId,
          payload: 'xray_request',
          permissions: permissionProvider,
        );
      }
    });

    _setupListener('prescriptions', (data) {
      final requests = data.map((d) => Prescription.fromJson(d)).toList();
      for (var r in requests) {
        _handleRequestUpdate(
          id: r.id,
          status: r.status,
          type: 'pharmacy_request',
          title: 'New Prescription',
          body: 'New prescription for ${r.patientName}',
          completedTitle: 'Prescription Ready',
          completedBody: 'Prescription processed for ${r.patientName}',
          targetDoctorId: r.requestedByDoctorId,
          payload: 'pharmacy_request',
          permissions: permissionProvider,
        );
      }
    });

    _setupListener('cosmetic_sessions', (data) {
      final sessions = data.map((d) => CosmeticSession.fromJson(d)).toList();
      for (var s in sessions) {
        if (!_knownRequestIds.contains(s.id)) {
          _knownRequestIds.add(s.id);
          if (!_isFirstLoad) {
            triggerNotification(
              type: 'cosmetic_request',
              title: 'New Cosmetic Session',
              body: 'Session for ${s.patientName} was added',
              payload: 'cosmetic_request',
              permissions: permissionProvider,
            );
          }
        }
      }
    });

    _setupListener('patients', (data) {
       // Handle patient assignments
       final patients = data.map((d) => Patient.fromJson(d)).toList();
       for (var p in patients) {
          if (p.appointmentDoctorId != null && !_knownRequestIds.contains('assign_${p.id}_${p.appointmentDoctorId}')) {
             if (!_isFirstLoad) {
               triggerNotification(
                 type: 'patient_assigned',
                 title: 'New Patient Assigned',
                 body: 'Patient ${p.name} has been assigned to you',
                 targetDoctorId: p.appointmentDoctorId,
                 payload: 'patient_assigned',
                 permissions: permissionProvider,
               );
             }
             _knownRequestIds.add('assign_${p.id}_${p.appointmentDoctorId}');
          }
       }
    });

    // Mark first load as finished after a short delay to avoid flooding
    Future.delayed(const Duration(seconds: 5), () {
      _isFirstLoad = false;
    });
  }

  void _setupListener(String collection, Function(List<Map<String, dynamic>>) onData) {
    _subs[collection] = _firebaseSync.getCollectionStream(collection).listen((data) {
      onData(data);
    });
  }

  void _handleRequestUpdate({
    required String id,
    required String status,
    required String type,
    required String title,
    required String body,
    required String completedTitle,
    required String completedBody,
    String? targetDoctorId,
    String? payload,
    required PermissionProvider permissions,
  }) {
    final bool isNew = !_knownRequestIds.contains(id);
    final String? oldStatus = _requestStatusMap[id];
    
    if (isNew) {
      _knownRequestIds.add(id);
      _requestStatusMap[id] = status;
      
      if (!_isFirstLoad && status == 'pending') {
        triggerNotification(
          type: type,
          title: title,
          body: body,
          payload: payload,
          permissions: permissions,
        );
      }
    } else if (oldStatus != status) {
      _requestStatusMap[id] = status;
      
      if (!_isFirstLoad && status == 'completed') {
        triggerNotification(
          type: 'result_ready',
          title: completedTitle,
          body: completedBody,
          targetDoctorId: targetDoctorId,
          permissions: permissions,
        );
      }
    }
  }

  @override
  void dispose() {
    for (var sub in _subs.values) {
      sub.cancel();
    }
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    labRequests = prefs.getBool(keyLabRequests) ?? true;
    pharmacyRequests = prefs.getBool(keyPharmacyRequests) ?? true;
    xrayRequests = prefs.getBool(keyXRayRequests) ?? true;
    cosmeticRequests = prefs.getBool(keyCosmeticRequests) ?? true;
    resultsReady = prefs.getBool(keyResultsReady) ?? true;
    patientAssigned = prefs.getBool(keyPatientAssigned) ?? true;
    _initialized = true;
    notifyListeners();
  }

  Future<void> updateSetting(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    
    switch (key) {
      case keyLabRequests: labRequests = value; break;
      case keyPharmacyRequests: pharmacyRequests = value; break;
      case keyXRayRequests: xrayRequests = value; break;
      case keyCosmeticRequests: cosmeticRequests = value; break;
      case keyResultsReady: resultsReady = value; break;
      case keyPatientAssigned: patientAssigned = value; break;
    }
    notifyListeners();
  }

  /// Central logic to determine if a notification should be shown
  void triggerNotification({
    required String type, // 'lab_request', 'result_ready', 'assignment', etc.
    required String title,
    required String body,
    String? payload,
    String? targetDoctorId,
    required PermissionProvider permissions,
  }) {
    if (!_initialized) return;

    final user = permissions.currentUser;
    if (user == null) return;

    bool shouldnotify = false;

    switch (type) {
      case 'lab_request':
        // Notify if user can access Lab and has notification enabled
        if (labRequests && permissions.canAccess('lab')) shouldnotify = true;
        break;
      case 'pharmacy_request':
        if (pharmacyRequests && permissions.canAccess('pharmacy')) shouldnotify = true;
        break;
      case 'xray_request':
        if (xrayRequests && permissions.canAccess('x_ray')) shouldnotify = true;
        break;
      case 'cosmetic_request':
        if (cosmeticRequests && permissions.canAccess('cosmetic')) shouldnotify = true;
        break;
      case 'result_ready':
        // Notify the specific doctor who requested it
        if (resultsReady && targetDoctorId == user.id) shouldnotify = true;
        break;
      case 'patient_assigned':
        // Notify if designated to the user
        if (patientAssigned && targetDoctorId == user.id) shouldnotify = true;
        break;
    }

    if (shouldnotify) {
      NotificationService.showLocalNotification(
        id: DateTime.now().millisecondsSinceEpoch.hashCode,
        title: title,
        body: body,
        payload: payload,
      );
    }
  }
}
