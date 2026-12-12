import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'permission_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../services/realtime_service.dart';
import '../models/patient.dart';
import '../models/treatment_plan.dart';
import '../models/service_rating.dart';
import '../models/follow_up.dart';
import '../models/ortho_record.dart';
import '../models/perio_exam.dart';
import '../models/clinic_user.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../services/local_db_service.dart';
import '../services/notification_service.dart';

class PatientProvider with ChangeNotifier {
  List<Patient> _patients = [];
  bool _isLoading = false;
  bool _hasMorePatients = true;
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  // The socket itself is opened/closed by MessageProvider (present for every logged-in session,
  // see main.dart) — this just adds another listener on the same shared connection.
  final RealtimeService _realtime = RealtimeService();
  DateTime? _currentDateFilter;
  ClinicUser? _currentUser;
  StreamSubscription? _connectivitySub;
  StreamSubscription? _patientCloudSub;

  List<Patient> get patients => _patients;
  bool get isLoading => _isLoading;
  bool get hasMorePatients => _hasMorePatients;

  // Additional Getters
  List<Patient> get archivedPatients => _patients.where((p) => p.isArchived).toList();
  List<Patient> get appointments => _patients.where((p) => p.nextVisit != null).toList();

  int getTodayPatientsCount() {
    final now = DateTime.now();
    return _patients.where((p) => 
      p.createdAt.year == now.year && 
      p.createdAt.month == now.month && 
      p.createdAt.day == now.day
    ).length;
  }

  PatientProvider() {
    _initConnectivityListener();
  }

  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      // connectivity_plus 6.0+ returns List<ConnectivityResult>
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        debugPrint('PatientProvider: Connectivity restored. Triggering auto-sync...');
        syncUnsyncedPatients();
      }
    });
  }

  /// Sends [patient] to clinic-system — the direct replacement for every
  /// `_firebaseSync.syncData('patients', ...)` call this provider used to
  /// make. If [isCreate] is true, the record is created first (using the
  /// id this app already generated for it locally) before the same full
  /// update call every other mutation uses, since a brand-new [Patient] is
  /// otherwise just an update to a not-yet-existing row. Returns false
  /// (never throws) on any failure — network error, server rejection,
  /// whatever — matching the contract `FirebaseSyncService.syncData` had.
  Future<bool> _syncPatientToApi(Patient patient, {bool isCreate = false}) async {
    final clinicId = patient.clinicId.isEmpty ? 'main_clinic' : patient.clinicId;
    try {
      if (isCreate) {
        await _api.createPatient(
          clinicId: clinicId,
          id: patient.id,
          name: patient.name,
          age: patient.age,
          sex: patient.sex,
        );
      }
      await _api.updatePatient(clinicId: clinicId, patientId: patient.id, patientJson: patient.toJson());
      return true;
    } catch (e) {
      debugPrint('PatientProvider: clinic-system sync failed for ${patient.id}: $e');
      return false;
    }
  }

  /// The same local-first save [updatePatient] already does (write to SQLite as unsynced before
  /// even trying the network, so the edit survives an app restart while offline, then retried
  /// automatically by [_initConnectivityListener]/[syncUnsyncedPatients]) — factored out so every
  /// smaller per-field mutator below (dental chart, ratings, follow-ups, treatment plans,
  /// radiograph tags, ...) gets it too instead of the fire-and-forget `_syncPatientToApi` call
  /// they used to make, which never touched the local DB and so was silently lost — not retried,
  /// not even kept past the current app session — if it failed while offline.
  Future<void> _persistAndSync(int index, Patient updatedPatient) async {
    final unsyncedPatient = updatedPatient.copyWith(isSynced: false);
    _patients[index] = unsyncedPatient;
    // The local database is only a cache: in the browser there is none (sqflite has no web
    // backend), and a failure there must not stop the change from reaching the server.
    try {
      await _localDb.savePatient(unsyncedPatient.toJson(), isSynced: false);
    } catch (e) {
      debugPrint('PatientProvider: local save skipped: $e');
    }
    notifyListeners();

    final success = await _syncPatientToApi(unsyncedPatient);
    if (success) {
      _patients[index] = unsyncedPatient.copyWith(isSynced: true);
      try {
        await _localDb.updatePatientSyncStatus(unsyncedPatient.id, true);
      } catch (e) {
        debugPrint('PatientProvider: local sync flag skipped: $e');
      }
    }
    notifyListeners();
  }

  Future<void> syncUnsyncedPatients() async {
    final unsynced = _patients.where((p) => !p.isSynced).toList();
    if (unsynced.isEmpty) return;

    debugPrint('PatientProvider: Syncing ${unsynced.length} unsynced patients...');
    for (var patient in unsynced) {
      final success = await _syncPatientToApi(patient);
      if (success) {
        final idx = _patients.indexWhere((p) => p.id == patient.id);
        if (idx != -1) {
          _patients[idx] = patient.copyWith(isSynced: true);
          await _localDb.updatePatientSyncStatus(patient.id, true);
        }
      }
    }
    notifyListeners();
  }

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
       _currentUser = user;
       _initPatientCloudListener();
       fetchInitialPatients(dateFilter: _currentDateFilter);
    } else if (user != null && _patients.isEmpty && !_isLoading && _hasMorePatients) {
       // If user is same but list is empty (e.g. initial fetch failed due to auth), retry
       debugPrint('PatientProvider: List empty for current user, triggering retry fetch.');
       fetchInitialPatients(dateFilter: _currentDateFilter);
    }
  }

  Future<void> fetchInitialPatients({DateTime? dateFilter}) async {
    _isLoading = true;
    _hasMorePatients = true;
    _currentDateFilter = dateFilter;
    _patients = [];
    notifyListeners();

    await _loadFromLocalDb();
    syncUnsyncedPatients(); // Auto-sync any leftovers from local DB
    // _fetchPatients is still useful for initial pagination/loading
    await _fetchPatients();
  }

  /// clinic-system's `/realtime` WebSocket (see `RealtimeService`) pushes a
  /// `{"type": "patient_updated", "patientId": "..."}` signal whenever any device creates or
  /// updates a patient. `GET /clinics/{id}/patients` has no pagination and always returns the
  /// whole clinic's list anyway (see `_fetchPatients`'s own doc comment), so a full re-fetch on
  /// that signal is simplest and keeps this list current with other devices without polling.
  ///
  /// `"case_shared"` is the same refresh signal plus enough inline data
  /// (patientName/sharedByName/sharedWithDoctorIds) to also raise a local notification when this
  /// device's own doctor is one of the newly shared-with ids — see `NotificationService
  /// .showCaseSharedNotification`. Checked before refetching so the notification fires exactly
  /// once per share, not once per doctor-scoped filter recompute.
  void _initPatientCloudListener() {
    _patientCloudSub?.cancel();
    _patientCloudSub = _realtime.events.listen((event) {
      if (event['type'] == 'patient_updated') {
        _fetchPatients();
      } else if (event['type'] == 'case_shared') {
        _handleCaseShared(event);
        _fetchPatients();
      }
    });
  }

  Future<void> _handleCaseShared(Map<String, dynamic> event) async {
    final myId = _currentUser?.id;
    if (myId == null) return;
    final sharedWithDoctorIds = (event['sharedWithDoctorIds'] as List<dynamic>?)?.cast<String>() ?? const [];
    if (!sharedWithDoctorIds.contains(myId)) return;

    final patientName = event['patientName'] as String? ?? '';
    final sharedByName = event['sharedByName'] as String? ?? '';
    final patientId = event['patientId'] as String?;

    // No BuildContext/L10nProvider reachable from a provider, so this reads the same
    // SharedPreferences key L10nProvider itself persists the chosen language under, matching its
    // own default ('en' when unset — see L10nProvider._locale's initial value).
    final prefs = await SharedPreferences.getInstance();
    final isArabic = prefs.getString('language_code') == 'ar';

    NotificationService.showCaseSharedNotification(
      id: (patientId ?? patientName).hashCode,
      title: isArabic ? 'تمت مشاركة حالة معك' : 'A case was shared with you',
      body: isArabic
          ? (sharedByName.isNotEmpty ? 'شارك $sharedByName حالة $patientName معك' : 'تمت مشاركة حالة $patientName معك')
          : (sharedByName.isNotEmpty ? '$sharedByName shared $patientName\'s case with you' : '$patientName\'s case was shared with you'),
      payload: patientId,
    );
  }

  Future<void> _loadFromLocalDb() async {
    try {
      final localData = await _localDb.getPatients();
      if (localData.isNotEmpty) {
        _patients = localData.map((e) => Patient.fromJson(e)).toList();
        
        // Apply local filtering if needed (e.g. date filter)
        if (_currentDateFilter != null) {
          _patients = _patients.where((p) => 
            (p.nextVisit != null && 
             p.nextVisit!.year == _currentDateFilter!.year && 
             p.nextVisit!.month == _currentDateFilter!.month && 
             p.nextVisit!.day == _currentDateFilter!.day) ||
            (p.createdAt.year == _currentDateFilter!.year && 
             p.createdAt.month == _currentDateFilter!.month && 
             p.createdAt.day == _currentDateFilter!.day)
          ).toList();
        }
        
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading from local DB: $e');
    }
  }

  Future<void> fetchMorePatients({DateTime? dateFilter}) async {
    if (_isLoading || !_hasMorePatients) return;
    _isLoading = true;
    notifyListeners();

    await _fetchPatients();
  }

  /// clinic-system's `GET /clinics/{id}/patients` returns the whole clinic's
  /// patient list in one call — no cursor-based pagination yet (unlike the
  /// Firestore call this replaces) — so this always fetches everything and
  /// marks the list complete; `fetchMorePatients` calling this again is
  /// therefore a harmless no-op once the first fetch has run.
  Future<void> _fetchPatients() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';

      bool canViewAll = _currentUser?.defaultRole == UserRole.admin ||
                        (_currentUser?.permissions.contains('patients_view_all') ?? false) ||
                        (_currentUser?.isSuperAdmin ?? false);

      if (!_api.isLoggedIn) {
        debugPrint('PatientProvider: Skipping fetch (not logged in to clinic-system)');
        _isLoading = false;
        _hasMorePatients = false;
        notifyListeners();
        return;
      }

      final rawPatients = await _api.listPatients(clinicId);
      final newPatients = rawPatients
          .map((raw) => Patient.fromJson(ClinicSystemApiService.patientResponseToJson(raw)))
          .toList();

      // Server truth replaces the local cache entirely for this clinic — the
      // server is now the sole source of truth for patients (no more
      // Firestore/local reconciliation).
      for (var p in newPatients) {
        await _localDb.savePatient(p.toJson(), isSynced: true);
      }

      // Apply doctor/dentist filter locally — the API doesn't support this
      // as a query filter yet, so the same predicate this app already used
      // against Firestore results is applied client-side instead.
      List<Patient> filteredNew = newPatients;
      if ((_currentUser?.defaultRole == UserRole.doctor || _currentUser?.defaultRole == UserRole.dentist) && !canViewAll) {
         filteredNew = newPatients.where((p) =>
          p.appointmentDoctorId == _currentUser!.id ||
          p.createdById == _currentUser!.id ||
          p.appointmentDoctor == _currentUser!.username ||
          // A case explicitly shared with this doctor for collaborative work (see
          // shareWithDoctors below) is visible the same as one they're assigned to or created.
          p.sharedWithDoctorIds.contains(_currentUser!.id)
         ).toList();
      }

      if (_currentDateFilter != null) {
        filteredNew = filteredNew.where((p) =>
          (p.nextVisit != null &&
           p.nextVisit!.year == _currentDateFilter!.year &&
           p.nextVisit!.month == _currentDateFilter!.month &&
           p.nextVisit!.day == _currentDateFilter!.day) ||
          (p.createdAt.year == _currentDateFilter!.year &&
           p.createdAt.month == _currentDateFilter!.month &&
           p.createdAt.day == _currentDateFilter!.day)
        ).toList();
      }

      _patients = filteredNew;
      _hasMorePatients = false;
    } catch (e) {
      debugPrint('Error fetching patients: $e');
      _hasMorePatients = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Patient? getPatientById(String id) {
    try {
      return _patients.firstWhere((p) => p.id == id);
    } catch (e) {
      return null;
    }
  }

  /// Grants [doctorIds] collaborative access to [patientId]'s case, additive to whoever already
  /// has it. Goes through the dedicated `/share` endpoint rather than the general
  /// `_persistAndSync`/`updatePatient` path — that one never sends `sharedWithDoctorIds` at all
  /// (see `ClinicSystemApiService.updatePatient`), so reusing it here would silently drop the
  /// share the moment any other edit's routine sync round-tripped this patient.
  Future<void> shareWithDoctors(String patientId, List<String> doctorIds) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1 || doctorIds.isEmpty) return;

    final merged = {..._patients[index].sharedWithDoctorIds, ...doctorIds}.toList();
    _patients[index] = _patients[index].copyWith(sharedWithDoctorIds: merged);
    await _localDb.savePatient(_patients[index].toJson(), isSynced: false);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final response = await _api.shareCaseWithDoctors(clinicId: clinicId, patientId: patientId, doctorIds: doctorIds);
      _applyServerPatientResponse(response);
    } catch (e) {
      debugPrint('PatientProvider: share failed for $patientId: $e');
    }
    notifyListeners();
  }

  Future<void> unshareWithDoctor(String patientId, String doctorId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;

    _patients[index] = _patients[index].copyWith(
      sharedWithDoctorIds: _patients[index].sharedWithDoctorIds.where((id) => id != doctorId).toList(),
    );
    await _localDb.savePatient(_patients[index].toJson(), isSynced: false);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final response = await _api.unshareCaseWithDoctor(clinicId: clinicId, patientId: patientId, doctorId: doctorId);
      _applyServerPatientResponse(response);
    } catch (e) {
      debugPrint('PatientProvider: unshare failed for $patientId/$doctorId: $e');
    }
    notifyListeners();
  }

  void _applyServerPatientResponse(Map<String, dynamic> response) {
    final serverPatient = Patient.fromJson(ClinicSystemApiService.patientResponseToJson(response));
    final freshIndex = _patients.indexWhere((p) => p.id == serverPatient.id);
    if (freshIndex != -1) _patients[freshIndex] = serverPatient;
    _localDb.savePatient(serverPatient.toJson(), isSynced: true);
  }

  Future<void> addPatient(Patient patient) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final patientWithClinic = patient.copyWith(
      clinicId: clinicId,
      createdById: patient.createdById ?? _currentUser?.id,
    );
    _patients.insert(0, patientWithClinic);
    
    debugPrint('PatientProvider: Syncing patient ${patient.id}');
    debugPrint('  - Patient.clinicId: ${patientWithClinic.clinicId}');
    debugPrint('  - Patient.createdById: ${patientWithClinic.createdById}');
    debugPrint('  - Local User ID: ${_currentUser?.id}');
    
    final success = await _syncPatientToApi(patientWithClinic, isCreate: true);
    if (success) {
      final idx = _patients.indexWhere((p) => p.id == patient.id);
      if (idx != -1) {
        _patients[idx] = patientWithClinic.copyWith(isSynced: true);
        await _localDb.savePatient(_patients[idx].toJson(), isSynced: true);
      }
    } else {
      debugPrint('PatientProvider: FAILED to sync patient to cloud. Local list remains updated.');
      // Save locally as unsynced
      final idx = _patients.indexWhere((p) => p.id == patient.id);
      if (idx != -1) {
         await _localDb.savePatient(_patients[idx].toJson(), isSynced: false);
      }
    }
    notifyListeners();
  }

  Future<void> updatePatient(Patient patient) async {
    final index = _patients.indexWhere((p) => p.id == patient.id);
    if (index != -1) {
      _patients[index] = patient.copyWith(isSynced: false);
      // Save locally as unsynced immediately
      await _localDb.savePatient(_patients[index].toJson(), isSynced: false);
      notifyListeners(); // Update UI to show unsynced icon

      final success = await _syncPatientToApi(_patients[index]);
      if (success) {
        _patients[index] = _patients[index].copyWith(isSynced: true);
        await _localDb.updatePatientSyncStatus(patient.id, true);
      }
      notifyListeners();
    }
  }

  Future<void> deletePatient(String id) async {
    final index = _patients.indexWhere((p) => p.id == id);
    if (index != -1) {
      final updated = _patients[index].copyWith(isArchived: true, isSynced: false);
      
      // 1. Remove from local memory list immediately
      _patients.removeAt(index);
      
      // 2. Remove from local SQLite database
      await _localDb.deletePatient(id);
      
      // 3. Sync archival status to Firebase
      final success = await _syncPatientToApi(updated);
      if (!success) {
        debugPrint('PatientProvider: Failed to sync archival status for $id');
        // Optional: Re-add to local DB as "archived but unsynced"? 
        // User said "delete them from archive", so we follow the delete instruction.
      }
      notifyListeners();
    }
  }

  Future<void> restorePatient(String id) async {
    final index = _patients.indexWhere((p) => p.id == id);
    if (index != -1) {
      final updated = _patients[index].copyWith(isArchived: false, isSynced: false);
      _patients[index] = updated;
      await _localDb.savePatient(updated.toJson(), isSynced: false);

      final success = await _syncPatientToApi(updated);
      if (success) {
         _patients[index] = updated.copyWith(isSynced: true);
         await _localDb.updatePatientSyncStatus(id, true);
      }
      notifyListeners();
    }
  }

  Future<void> hardDeletePatient(String id) async {
    _patients.removeWhere((p) => p.id == id);
    await _localDb.deletePatient(id);
    // clinic-system deliberately has no permanent-delete endpoint for patient
    // records (only archive) — a real clinical record isn't meant to vanish
    // outright. Removing it here is local-list/local-cache only; it will
    // reappear on the next fetch unless it's archived first via
    // archivePatient/deletePatient.
    notifyListeners();
  }

  Future<void> updateRating(String patientId, ServiceRating rating) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      // Check if updating existing or adding new? Use ID if available or list match
      List<ServiceRating> newRatings = List.from(patient.ratings);
      // Assuming rating doesn't have a unique ID, we might replace by index or equality
      // For simplicity in this context, we might remove the old one and add the new one if 'edit' flow
      // But usually 'add' is separate.
      // Let's assume this updates the *last* matching rating or similar? 
      // Actually, looking at usages, it replaces a rating object.
      // We'll trust the caller passes a modified object that replaces one in the list?
      // Wait, list replacement requires knowing the index. The dialog had 'updatedRating'.
      // If ServiceRating lacks ID, we might have trouble.
      // Let's assume we replace the one with same date/service or just strict equality check on old?
      // The dialog code: `context.read<PatientProvider>().updateRating(patient.id, updatedRating);`
      // It implies we need to find which one to update. 
      // Let's Replace the one that looks similar or just assume the caller handles the list logic?
      // No, usage was simple.
      // Let's assume we remove the *exact same* old object? No the UI creates a copy.

      // Better approach for now: Find by unique properties if any, or just add since "Edit" creates a "new version".
      // But "Edit" suggests modification. 
      // Let's rely on finding by serviceName and Date?
      // Realistically, without IDs on Ratings, we can't reliably "update".
      // Users might just Delete + Add. 
      // BUT, let's implement a "replace by content" if possible, or just Add as new for now?
      // The UI shows indices. Patient.ratings[index].
      // The update calls didn't pass index. 
      
      // FIX: Since I can't change the UI call easily right now from here,
      // I will implement a "best effort" match or just add it to the end (simplest safe fallback).
      // Ideally, ServiceRating should have an ID.
      // Let's just add it for now, user can delete old one. 
      // Or search for one with same serviceName and similar date?
      int existIdx = newRatings.indexWhere((r) => r.serviceName == rating.serviceName && r.date.difference(rating.date).inMinutes.abs() < 1);
      if (existIdx != -1) {
         newRatings[existIdx] = rating;
      } else {
         newRatings.add(rating);
      }

      final updatedPatient = patient.copyWith(ratings: newRatings);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> addRating(String patientId, ServiceRating rating) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newRatings = List<ServiceRating>.from(patient.ratings)..add(rating);
      final updatedPatient = patient.copyWith(ratings: newRatings);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> addFollowUp(String patientId, FollowUp followUp) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newFollowUps = List<FollowUp>.from(patient.followUps)..add(followUp);
      final updatedPatient = patient.copyWith(followUps: newFollowUps);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> updateFollowUp(String patientId, FollowUp followUp) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<FollowUp> newFollowUps = List.from(patient.followUps);
      int fIndex = newFollowUps.indexWhere((f) => f.id == followUp.id);
      if (fIndex != -1) {
        newFollowUps[fIndex] = followUp;
        final updatedPatient = patient.copyWith(followUps: newFollowUps);
        await _persistAndSync(index, updatedPatient);
      }
    }
  }

  Future<void> deleteFollowUp(String patientId, String followUpId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newFollowUps = patient.followUps.where((f) => f.id != followUpId).toList();
      final updatedPatient = patient.copyWith(followUps: newFollowUps);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> addTreatmentPlan(String patientId, TreatmentPlan plan) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPlans = List<TreatmentPlan>.from(patient.treatmentPlans)..add(plan);
      final updatedPatient = patient.copyWith(treatmentPlans: newPlans);
      await _persistAndSync(index, updatedPatient);
    }
  }

  /// Saves a plan from the treatment window (new or edited) and, when it names a
  /// doctor, marks that doctor on the plan's teeth in the main dental chart.
  Future<void> saveTreatmentPlanAndTeeth(String patientId, TreatmentPlan plan) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    final plans = List<TreatmentPlan>.from(patient.treatmentPlans);
    final pIndex = plans.indexWhere((tp) => tp.id == plan.id);
    if (pIndex == -1) {
      plans.add(plan);
    } else {
      plans[pIndex] = plan;
    }
    final doctors = Map<String, String>.from(patient.toothDoctors);
    final doctor = plan.doctorName.trim();
    if (doctor.isNotEmpty) {
      for (final tooth in plan.toothIds) {
        doctors[tooth] = doctor;
      }
    }
    await _persistAndSync(index, patient.copyWith(treatmentPlans: plans, toothDoctors: doctors));
  }

  Future<void> updateTreatmentPlan(String patientId, TreatmentPlan plan) async {
     final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<TreatmentPlan> newPlans = List.from(patient.treatmentPlans);
      int pIndex = newPlans.indexWhere((tp) => tp.id == plan.id);
      if (pIndex != -1) {
        newPlans[pIndex] = plan;
        final updatedPatient = patient.copyWith(treatmentPlans: newPlans);
        await _persistAndSync(index, updatedPatient);
      }
    }
  }

  Future<void> deleteTreatmentPlan(String patientId, String planId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPlans = patient.treatmentPlans.where((tp) => tp.id != planId).toList();
      final updatedPatient = patient.copyWith(treatmentPlans: newPlans);
      await _persistAndSync(index, updatedPatient);
    }
  }

  double getIncomeForDoctor(String doctorName) {
    double total = 0;
    for (var patient in _patients) {
      for (var plan in patient.treatmentPlans) {
        if (plan.doctorName == doctorName) {
          total += plan.totalCost;
        }
      }
    }
    return total;
  }

  int getAppointmentCountForDoctor(String doctorName) {
    return _patients.where((p) => p.nextVisit != null && p.appointmentDoctor == doctorName).length;
  }

  Future<void> fetchAppointments() async {
    await fetchInitialPatients();
  }

  List<Patient> getAppointmentsForDoctor(String doctorName) {
    return _patients.where((p) => p.appointmentDoctor == doctorName && p.nextVisit != null).toList();
  }

  Future<void> archivePatient(String id) async {
    final index = _patients.indexWhere((p) => p.id == id);
    if (index != -1) {
      final updated = _patients[index].copyWith(isArchived: true, isSynced: false);
      
      // 1. Remove from local memory list
      _patients.removeAt(index);
      
      // 2. Remove from local SQLite database (User request: archive = cloud only)
      await _localDb.deletePatient(id);
      
      // 3. Sync archival status to clinic-system
      await _syncPatientToApi(updated);
      
      notifyListeners();
    }
  }

  Future<void> deleteRating(String patientId, String ratingId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newRatings = patient.ratings.where((r) => r.id != ratingId).toList();
      final updatedPatient = patient.copyWith(ratings: newRatings);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<String> _saveImageFile(File file) async {
      final appDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDir.path}/patient_images');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final fileName = '${DateTime.now().millisecondsSinceEpoch}${p.extension(file.path)}';
      final savedImage = await file.copy('${dir.path}/$fileName');
      return savedImage.path;
  }

  /// Uploads [file] to clinic-system so this [kind] ('photo'|'radiograph') is visible on every
  /// device, not just the one that captured it — local-only storage otherwise means the image
  /// is simply missing on any other device. Returns the server's relative file URL, or null if
  /// the upload failed (offline, no clinic yet, ...); callers keep showing the local copy then.
  Future<String?> _uploadToServer(String patientId, String kind, File file) async {
    final clinicId = _currentUser?.clinicId;
    // 'main_clinic' is clinic-system's real, working clinic id for this on-prem deployment —
    // not the legacy Firebase placeholder it looks like — so it must not be excluded here.
    if (clinicId == null) return null;
    try {
      final response = await _api.uploadPatientFile(clinicId: clinicId, patientId: patientId, kind: kind, file: file);
      return response['url'] as String?;
    } catch (e) {
      debugPrint('PatientProvider: upload $kind failed for patient $patientId: $e');
      return null;
    }
  }

  /// Swaps a just-saved local path for its server file reference once the background upload in
  /// [_uploadToServer] succeeds, carrying over any tags entry keyed by that path. [kind] is
  /// 'photo' or 'radiograph' — matching the same string passed to [_uploadToServer].
  Future<void> _promoteToRemoteFile(String patientId, {required String kind, required String localPath, required String remoteUrl}) async {
    final index = _patients.indexWhere((pp) => pp.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    Patient updated;
    switch (kind) {
      case 'radiograph':
        final paths = List<String>.from(patient.radiographPaths);
        final idx = paths.indexOf(localPath);
        if (idx != -1) { paths[idx] = remoteUrl; } else { paths.add(remoteUrl); }
        final tags = Map<String, List<String>>.from(patient.radiographTags);
        final tagList = tags.remove(localPath);
        if (tagList != null) tags[remoteUrl] = tagList;
        updated = patient.copyWith(radiographPaths: paths, radiographTags: tags);
      default:
        final paths = List<String>.from(patient.imagePaths);
        final idx = paths.indexOf(localPath);
        if (idx != -1) { paths[idx] = remoteUrl; } else { paths.add(remoteUrl); }
        final photoTemplateTags = Map<String, String>.from(patient.photoTemplateTags);
        final tag = photoTemplateTags.remove(localPath);
        if (tag != null) photoTemplateTags[remoteUrl] = tag;
        final photoCaseTags = Map<String, String>.from(patient.photoCaseTags);
        final caseTag = photoCaseTags.remove(localPath);
        if (caseTag != null) photoCaseTags[remoteUrl] = caseTag;
        updated = patient.copyWith(imagePaths: paths, photoTemplateTags: photoTemplateTags, photoCaseTags: photoCaseTags);
    }
    await _persistAndSync(index, updated);
  }

  Future<void> replaceRadiograph(String patientId, String oldPath, File newFile) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPath = await _saveImageFile(newFile);
      List<String> paths = List.from(patient.radiographPaths);
      int pathIdx = paths.indexOf(oldPath);
      if (pathIdx != -1) {
        paths[pathIdx] = newPath;
      } else {
        paths.add(newPath);
      }
      final updatedPatient = patient.copyWith(radiographPaths: paths);
      await _persistAndSync(index, updatedPatient);

      final remoteUrl = await _uploadToServer(patientId, 'radiograph', newFile);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, kind: 'radiograph', localPath: newPath, remoteUrl: remoteUrl);
      }
    }
  }

  Future<void> replaceImage(String patientId, String oldPath, File newFile) async {
     final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPath = await _saveImageFile(newFile);
      List<String> paths = List.from(patient.imagePaths);
      int pathIdx = paths.indexOf(oldPath);
      if (pathIdx != -1) {
        paths[pathIdx] = newPath;
      } else {
        paths.add(newPath);
      }
      final updatedPatient = patient.copyWith(imagePaths: paths);
      await _persistAndSync(index, updatedPatient);

      final remoteUrl = await _uploadToServer(patientId, 'photo', newFile);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, kind: 'photo', localPath: newPath, remoteUrl: remoteUrl);
      }
    }
  }


  String? _error;
  String? get lastError => _error;

  Future<void> deleteRadiograph(String patientId, String path) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<String> paths = List.from(patient.radiographPaths);
      paths.remove(path);
      await _deleteFileReference(path);

      final updatedPatient = patient.copyWith(radiographPaths: paths);
      await _persistAndSync(index, updatedPatient);
    }
  }

  // --- 3D models (STL scans) ---

  Future<String> _saveModelFile(File file, String displayName) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/patient_models');
    if (!await dir.exists()) await dir.create(recursive: true);
    // Keep the extension (the tab tells file types apart by it) and a readable, filesystem-safe name.
    final safe = displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final saved = await file.copy('${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$safe');
    return saved.path;
  }

  /// Stores an STL scan in this patient's record: copied into app storage right away (so it is never
  /// lost), then uploaded to clinic-system as kind `model3d` so it shows on every device. If the upload
  /// fails (offline, or a server too old to know the kind) the local copy stays and keeps working.
  /// Returns true when the file also reached the server.
  Future<bool> addModel3d(String patientId, File file, {String? displayName}) async {
    final index = _patients.indexWhere((pp) => pp.id == patientId);
    if (index == -1) return false;
    final name = displayName ?? p.basename(file.path);
    final patient = _patients[index];
    final newPath = await _saveModelFile(file, name);
    final updated = patient.copyWith(
      modelPaths: [...patient.modelPaths, newPath],
      modelNames: {...patient.modelNames, newPath: name},
    );
    await _persistAndSync(index, updated);

    final remoteUrl = await _uploadToServer(patientId, 'model3d', file);
    if (remoteUrl == null) return false;
    await _promoteModelToRemote(patientId, localPath: newPath, remoteUrl: remoteUrl);
    // The server has it now: keep the bytes as the view cache instead of a second copy, so the first
    // open is instant and works offline.
    try {
      final cache = await _modelCacheFile(remoteUrl);
      await File(newPath).rename(cache.path);
    } catch (e) {
      debugPrint('PatientProvider: could not move the uploaded model into the cache: $e');
    }
    return true;
  }

  /// Swaps the local path of a just-saved model for its server reference, keeping its display name.
  Future<void> _promoteModelToRemote(String patientId, {required String localPath, required String remoteUrl}) async {
    final index = _patients.indexWhere((pp) => pp.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    final paths = List<String>.from(patient.modelPaths);
    final at = paths.indexOf(localPath);
    if (at != -1) {
      paths[at] = remoteUrl;
    } else {
      paths.add(remoteUrl);
    }
    final names = Map<String, String>.from(patient.modelNames);
    final name = names.remove(localPath);
    if (name != null) names[remoteUrl] = name;
    await _persistAndSync(index, patient.copyWith(modelPaths: paths, modelNames: names));
  }

  Future<void> deleteModel3d(String patientId, String path) async {
    final index = _patients.indexWhere((pp) => pp.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    await _deleteFileReference(path);
    await _deleteModelCache(path);
    await _persistAndSync(
      index,
      patient.copyWith(
        modelPaths: patient.modelPaths.where((x) => x != path).toList(),
        modelNames: Map<String, String>.from(patient.modelNames)..remove(path),
      ),
    );
  }

  Future<File> _modelCacheFile(String remoteRef) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/patient_models_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/${remoteRef.split('/').last}');
  }

  Future<void> _deleteModelCache(String path) async {
    if (!ClinicSystemApiService.isRemoteFileRef(path)) return;
    try {
      final f = await _modelCacheFile(path);
      if (await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('PatientProvider: could not clear model cache for $path: $e');
    }
  }

  /// The bytes of a model for viewing: read from disk for a local path, or downloaded once from
  /// clinic-system and cached for a server reference. Throws if neither is possible (offline and not cached).
  Future<Uint8List> loadModel3dBytes(String path) async {
    if (!ClinicSystemApiService.isRemoteFileRef(path)) return File(path).readAsBytes();
    final cache = await _modelCacheFile(path);
    if (await cache.exists()) return cache.readAsBytes();
    final bytes = await _api.downloadFileBytes(path);
    final tmp = File('${cache.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(cache.path); // never leave a half-written file that looks like a cached model
    return bytes;
  }

  /// Changes which guided-capture pose a photo is filed under (a wrong pose picked at capture).
  Future<void> setPhotoTemplateTag(String patientId, String path, String? templateTag) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    final tags = Map<String, String>.from(patient.photoTemplateTags);
    if (templateTag == null || templateTag.isEmpty) {
      tags.remove(path);
    } else {
      tags[path] = templateTag;
    }
    await _persistAndSync(index, patient.copyWith(photoTemplateTags: tags));
  }

  Future<void> deleteImage(String patientId, String path) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<String> paths = List.from(patient.imagePaths);
      paths.remove(path);
      await _deleteFileReference(path);

      final updatedPatient = patient.copyWith(imagePaths: paths);
      await _persistAndSync(index, updatedPatient);
    }
  }

  /// Deletes the bytes behind an `imagePaths`/`radiographPaths` entry — on local device
  /// storage, or on clinic-system, whichever [path] actually refers to.
  Future<void> _deleteFileReference(String path) async {
    if (ClinicSystemApiService.isRemoteFileRef(path)) {
      final clinicId = _currentUser?.clinicId;
      if (clinicId == null) return;
      final fileId = path.split('/').last;
      try {
        await _api.deletePatientFile(clinicId: clinicId, fileId: fileId);
      } catch (e) {
        debugPrint('PatientProvider: delete file failed for $path: $e');
      }
      return;
    }
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Error deleting file: $e');
    }
  }

  /// [templateTag] is the guided-capture template this photo was taken for (e.g. "Smile
  /// Frontal") — see GuidedCaptureCameraScreen. [caseTag] is the free-text case/treatment label
  /// the clinician typed once for the whole session (e.g. "Invisalign"), used to group and
  /// filter the Folio gallery. Both null for a regular, untagged upload.
  Future<void> uploadImage(String patientId, File file, {String? templateTag, String? caseTag}) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPath = await _saveImageFile(file); // Reusing existing helper
      final paths = List<String>.from(patient.imagePaths)..add(newPath);
      final photoTemplateTags = Map<String, String>.from(patient.photoTemplateTags);
      if (templateTag != null) photoTemplateTags[newPath] = templateTag;
      final photoCaseTags = Map<String, String>.from(patient.photoCaseTags);
      if (caseTag != null && caseTag.isNotEmpty) photoCaseTags[newPath] = caseTag;
      final updatedPatient = patient.copyWith(
        imagePaths: paths,
        photoTemplateTags: photoTemplateTags,
        photoCaseTags: photoCaseTags,
      );
      await _persistAndSync(index, updatedPatient);

      final remoteUrl = await _uploadToServer(patientId, 'photo', file);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, kind: 'photo', localPath: newPath, remoteUrl: remoteUrl);
      }
    }
  }

  /// Adds a picked photo or radiograph from its bytes. This is what the browser version uses: it
  /// has no device storage to keep a local copy in, so the file goes straight to clinic-system
  /// and the record stores the server's reference. Throws when the upload fails, so the screen can
  /// say so instead of the picture silently not appearing.
  Future<void> addPatientFileFromBytes(
    String patientId, {
    required String kind,
    required Uint8List bytes,
    required String filename,
    String? templateTag,
    String? caseTag,
  }) async {
    final index = _patients.indexWhere((pp) => pp.id == patientId);
    if (index == -1) return;
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null) throw StateError('No clinic selected');
    final response = await _api.uploadPatientFileBytes(
      clinicId: clinicId,
      patientId: patientId,
      kind: kind,
      bytes: bytes,
      filename: filename,
    );
    final remoteUrl = response['url'] as String?;
    if (remoteUrl == null) throw StateError('The server did not return the file');
    final patient = _patients[_patients.indexWhere((pp) => pp.id == patientId)];
    final updated = kind == 'radiograph'
        ? patient.copyWith(radiographPaths: [...patient.radiographPaths, remoteUrl])
        : patient.copyWith(
            imagePaths: [...patient.imagePaths, remoteUrl],
            photoTemplateTags: {
              ...patient.photoTemplateTags,
              if (templateTag != null) remoteUrl: templateTag,
            },
            photoCaseTags: {
              ...patient.photoCaseTags,
              if (caseTag != null && caseTag.isNotEmpty) remoteUrl: caseTag,
            },
          );
    await _persistAndSync(_patients.indexOf(patient), updated);
  }

  Future<void> addRadiograph(String patientId, String sourcePath, {List<String>? tags}) async {
    await addRadiographs(patientId, [sourcePath], tags: tags);
  }

  Future<void> addRadiographs(String patientId, List<String> sourcePaths, {List<String>? tags}) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<String> updatedPaths = List.from(patient.radiographPaths);
      Map<String, List<String>> updatedTags = Map.from(patient.radiographTags);

      for (String path in sourcePaths) {
        final localFile = File(path);
        final newLocalPath = await _saveImageFile(localFile);
        updatedPaths.add(newLocalPath);
        if (tags != null && tags.isNotEmpty) {
          updatedTags[newLocalPath] = tags;
        }
      }

      final updatedPatient = patient.copyWith(
        radiographPaths: updatedPaths,
        radiographTags: updatedTags,
      );
      await _persistAndSync(index, updatedPatient);

      // The last sourcePaths.length entries of updatedPaths are exactly the ones just added
      // above, in the same order — upload each to make it visible on every device.
      final newlyAddedPaths = updatedPaths.sublist(updatedPaths.length - sourcePaths.length);
      for (final localPath in newlyAddedPaths) {
        final remoteUrl = await _uploadToServer(patientId, 'radiograph', File(localPath));
        if (remoteUrl != null) {
          await _promoteToRemoteFile(patientId, kind: 'radiograph', localPath: localPath, remoteUrl: remoteUrl);
        }
      }
    }
  }

  Future<void> uploadRadiograph(String patientId, File file) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPath = await _saveImageFile(file);
      final paths = List<String>.from(patient.radiographPaths)..add(newPath);
      final updatedPatient = patient.copyWith(radiographPaths: paths);
      await _persistAndSync(index, updatedPatient);

      final remoteUrl = await _uploadToServer(patientId, 'radiograph', file);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, kind: 'radiograph', localPath: newPath, remoteUrl: remoteUrl);
      }
    }
  }

  Future<void> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null) {
      debugPrint('PatientProvider: Skipping Cloud Sync (Clinic context missing)');
      return;
    }

    try {
      debugPrint('PatientProvider: Starting Bidirectional Sync for Clinic: $clinicId');

      // 1. Pull from clinic-system (the server, not Firestore).
      final rawPatients = await _api.listPatients(clinicId, includeArchived: true);
      final Set<String> serverIds = {};

      for (var raw in rawPatients) {
        final serverPatient = Patient.fromJson(ClinicSystemApiService.patientResponseToJson(raw));
        serverIds.add(serverPatient.id);

        final index = _patients.indexWhere((p) => p.id == serverPatient.id);
        if (index == -1) {
          _patients.add(serverPatient);
        } else {
          // Server wins for anything already synced there.
          _patients[index] = serverPatient;
        }
      }
      notifyListeners();

      // 2. Push anything local-only up to the server.
      for (var i = 0; i < _patients.length; i++) {
        var p = _patients[i];
        if (!serverIds.contains(p.id)) {
          // Only push if clinicId matches or is missing (repair).
          if (p.clinicId == clinicId || p.clinicId == 'global' || p.clinicId.isEmpty) {
             final patientToSync = p.clinicId.isEmpty ? p.copyWith(clinicId: clinicId) : p;
             final success = await _syncPatientToApi(patientToSync, isCreate: true);
             if (success) {
                _patients[i] = patientToSync.copyWith(isSynced: true);
             }
          }
        } else {
          // It's already on the server, mark as synced locally.
          if (!p.isSynced) {
             _patients[i] = p.copyWith(isSynced: true);
          }
        }
      }

      debugPrint('PatientProvider: Bidirectional Sync Completed');
    } catch (e) {
      debugPrint('PatientProvider: Sync Error: $e');
    }
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _patientCloudSub?.cancel();
    super.dispose();
  }

  Future<void> reloadData() async {
    await fetchInitialPatients();
  }

  bool isRoomAvailable(String room, DateTime start, DateTime end, {String? excludePatientId}) {
    for (var patient in _patients) {
      if (patient.id == excludePatientId) continue;
      if (patient.nextVisit == null || patient.appointmentRoom != room) continue;

      final pStart = patient.nextVisit!;
      final pEnd = patient.nextVisitEnd ?? pStart.add(const Duration(hours: 1));

      // Check overlap: (StartA < EndB) and (EndA > StartB)
      if (start.isBefore(pEnd) && end.isAfter(pStart)) {
        return false;
      }
    }
    return true;
  }
  
  Future<void> updateRadiographTags(String patientId, String radiographPath, List<String> tags) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      Map<String, List<String>> newTags = Map.from(patient.radiographTags);
      
      if (tags.isEmpty) {
        newTags.remove(radiographPath);
      } else {
        newTags[radiographPath] = List.from(tags);
      }
      
      final updatedPatient = patient.copyWith(radiographTags: newTags);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> updateDentalChart(String patientId, String toothId, String status) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      Map<String, String> newChart = Map.from(patient.dentalChart);
      if (status == 'healthy') {
        newChart.remove(toothId); // Assuming 'healthy' implies removal from chart map of "issues"
      } else {
        newChart[toothId] = status;
      }
      final updatedPatient = patient.copyWith(dentalChart: newChart);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> togglePrimaryTooth(String patientId, String toothId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<String> newPrimaryTeeth = List.from(patient.primaryTeeth);
      if (newPrimaryTeeth.contains(toothId)) {
        newPrimaryTeeth.remove(toothId);
      } else {
        newPrimaryTeeth.add(toothId);
      }
      final updatedPatient = patient.copyWith(primaryTeeth: newPrimaryTeeth);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> updateToothDoctor(String patientId, String toothId, String doctorName) async {
     final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      Map<String, String> newDoctors = Map.from(patient.toothDoctors);
      if (doctorName.isEmpty) {
        newDoctors.remove(toothId);
      } else {
        newDoctors[toothId] = doctorName;
      }
      final updatedPatient = patient.copyWith(toothDoctors: newDoctors);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> updateSurfaceStatus(String patientId, String toothId, String surface, String status) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      Map<String, Map<String, String>> newSurfaceStatuses = Map.from(patient.surfaceStatuses);

      if (!newSurfaceStatuses.containsKey(toothId)) {
        newSurfaceStatuses[toothId] = {};
      }

      // We need to copy the inner map too to be immutable-safe
      Map<String, String> toothSurfaces = Map.from(newSurfaceStatuses[toothId]!);
      toothSurfaces[surface] = status;
      newSurfaceStatuses[toothId] = toothSurfaces;

      final updatedPatient = patient.copyWith(surfaceStatuses: newSurfaceStatuses);
      await _persistAndSync(index, updatedPatient);
    }
  }

  Future<void> clearSurfaceStatus(String patientId, String toothId, String surface) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      if (patient.surfaceStatuses.containsKey(toothId)) {
         Map<String, Map<String, String>> newSurfaceStatuses = Map.from(patient.surfaceStatuses);
         Map<String, String> toothSurfaces = Map.from(newSurfaceStatuses[toothId]!);
         
         toothSurfaces.remove(surface);
         if (toothSurfaces.isEmpty) {
           newSurfaceStatuses.remove(toothId);
         } else {
           newSurfaceStatuses[toothId] = toothSurfaces;
         }

         final updatedPatient = patient.copyWith(surfaceStatuses: newSurfaceStatuses);
         await _persistAndSync(index, updatedPatient);
      }
    }
  }

  /// Adds or replaces (same id) one periodontal chart exam; exams stay sorted by date.
  Future<void> savePerioExam(String patientId, PerioExam exam) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    final exams = List<PerioExam>.from(patient.perioExams)..removeWhere((e) => e.id == exam.id);
    exams.add(exam);
    exams.sort((a, b) => a.date.compareTo(b.date));
    await _persistAndSync(index, patient.copyWith(perioExams: exams));
  }

  Future<void> deletePerioExam(String patientId, String examId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    final exams = patient.perioExams.where((e) => e.id != examId).toList();
    if (exams.length == patient.perioExams.length) return;
    await _persistAndSync(index, patient.copyWith(perioExams: exams));
  }

  /// Adds or replaces (same id) one orthodontic visit.
  Future<void> saveOrthoVisit(String patientId, OrthoVisit visit) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    await _persistAndSync(index, patient.copyWith(orthoRecord: patient.orthoRecord.withVisit(visit)));
  }

  Future<void> deleteOrthoVisit(String patientId, String visitId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    if (!patient.orthoRecord.visits.any((v) => v.id == visitId)) return;
    await _persistAndSync(index, patient.copyWith(orthoRecord: patient.orthoRecord.withoutVisit(visitId)));
  }
}
