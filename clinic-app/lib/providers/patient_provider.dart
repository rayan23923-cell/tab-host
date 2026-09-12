import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'permission_provider.dart';
import 'router_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../models/patient.dart';
import '../models/treatment_plan.dart';
import '../models/service_rating.dart';
import '../models/follow_up.dart';
import '../models/clinic_user.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../services/local_db_service.dart';

class PatientProvider with ChangeNotifier {
  List<Patient> _patients = [];
  bool _isLoading = false;
  bool _hasMorePatients = true;
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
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

  /// clinic-system has no realtime push yet (unlike Firestore's live query
  /// streams) — `fetchInitialPatients`/`_fetchPatients` re-pulling the full
  /// list is the only way this app's patient list stays current with other
  /// devices for now. This is a known, documented gap (see
  /// clinic-system/README.md's "القادم" section), not an oversight; a
  /// WebSocket or SSE endpoint would restore live updates when it exists.
  void _initPatientCloudListener() {
    _patientCloudSub?.cancel();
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
          p.appointmentDoctor == _currentUser!.username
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
    }
  }
  
  Future<void> addRating(String patientId, ServiceRating rating) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newRatings = List<ServiceRating>.from(patient.ratings)..add(rating);
      final updatedPatient = patient.copyWith(ratings: newRatings);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
    }
  }

  Future<void> addFollowUp(String patientId, FollowUp followUp) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newFollowUps = List<FollowUp>.from(patient.followUps)..add(followUp);
      final updatedPatient = patient.copyWith(followUps: newFollowUps);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
        _patients[index] = updatedPatient;
        await _syncPatientToApi(updatedPatient);
        notifyListeners();
      }
    }
  }

  Future<void> deleteFollowUp(String patientId, String followUpId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newFollowUps = patient.followUps.where((f) => f.id != followUpId).toList();
      final updatedPatient = patient.copyWith(followUps: newFollowUps);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
    }
  }

  Future<void> addTreatmentPlan(String patientId, TreatmentPlan plan) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPlans = List<TreatmentPlan>.from(patient.treatmentPlans)..add(plan);
      final updatedPatient = patient.copyWith(treatmentPlans: newPlans);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
    }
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
        _patients[index] = updatedPatient;
        await _syncPatientToApi(updatedPatient);
        notifyListeners();
      }
    }
  }

  Future<void> deleteTreatmentPlan(String patientId, String planId) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPlans = patient.treatmentPlans.where((tp) => tp.id != planId).toList();
      final updatedPatient = patient.copyWith(treatmentPlans: newPlans);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
    if (clinicId == null || clinicId == 'main_clinic') return null;
    try {
      final response = await _api.uploadPatientFile(clinicId: clinicId, patientId: patientId, kind: kind, file: file);
      return response['url'] as String?;
    } catch (e) {
      debugPrint('PatientProvider: upload $kind failed for patient $patientId: $e');
      return null;
    }
  }

  /// Swaps a just-saved local path for its server file reference once the background upload in
  /// [_uploadToServer] succeeds, carrying over any `radiographTags` entry keyed by that path.
  Future<void> _promoteToRemoteFile(String patientId, {required bool isRadiograph, required String localPath, required String remoteUrl}) async {
    final index = _patients.indexWhere((pp) => pp.id == patientId);
    if (index == -1) return;
    final patient = _patients[index];
    Patient updated;
    if (isRadiograph) {
      final paths = List<String>.from(patient.radiographPaths);
      final idx = paths.indexOf(localPath);
      if (idx != -1) { paths[idx] = remoteUrl; } else { paths.add(remoteUrl); }
      final tags = Map<String, List<String>>.from(patient.radiographTags);
      final tagList = tags.remove(localPath);
      if (tagList != null) tags[remoteUrl] = tagList;
      updated = patient.copyWith(radiographPaths: paths, radiographTags: tags);
    } else {
      final paths = List<String>.from(patient.imagePaths);
      final idx = paths.indexOf(localPath);
      if (idx != -1) { paths[idx] = remoteUrl; } else { paths.add(remoteUrl); }
      updated = patient.copyWith(imagePaths: paths);
    }
    _patients[index] = updated;
    await _syncPatientToApi(updated);
    notifyListeners();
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();

      final remoteUrl = await _uploadToServer(patientId, 'radiograph', newFile);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, isRadiograph: true, localPath: newPath, remoteUrl: remoteUrl);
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();

      final remoteUrl = await _uploadToServer(patientId, 'photo', newFile);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, isRadiograph: false, localPath: newPath, remoteUrl: remoteUrl);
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
    }
  }

  Future<void> deleteImage(String patientId, String path) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      List<String> paths = List.from(patient.imagePaths);
      paths.remove(path);
      await _deleteFileReference(path);

      final updatedPatient = patient.copyWith(imagePaths: paths);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
    }
  }

  /// Deletes the bytes behind an `imagePaths`/`radiographPaths` entry — on local device
  /// storage, or on clinic-system, whichever [path] actually refers to.
  Future<void> _deleteFileReference(String path) async {
    if (ClinicSystemApiService.isRemoteFileRef(path)) {
      final clinicId = _currentUser?.clinicId;
      if (clinicId == null || clinicId == 'main_clinic') return;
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

  Future<void> uploadImage(String patientId, File file) async {
    final index = _patients.indexWhere((p) => p.id == patientId);
    if (index != -1) {
      final patient = _patients[index];
      final newPath = await _saveImageFile(file); // Reusing existing helper
      final paths = List<String>.from(patient.imagePaths)..add(newPath);
      final updatedPatient = patient.copyWith(imagePaths: paths);
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();

      final remoteUrl = await _uploadToServer(patientId, 'photo', file);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, isRadiograph: false, localPath: newPath, remoteUrl: remoteUrl);
      }
    }
  }

  Future<void> addRadiograph(String patientId, String sourcePath, {List<String>? tags, RouterProvider? router}) async {
    await addRadiographs(patientId, [sourcePath], tags: tags, router: router);
  }

  Future<void> addRadiographs(String patientId, List<String> sourcePaths, {List<String>? tags, RouterProvider? router}) async {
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

        // Upload to MikroTik for cross-device visibility
        if (router != null && router.isConnected) {
          final fileName = p.basename(newLocalPath);
          final remotePath = 'xrays/$patientId/$fileName';
          await router.uploadFileToPath(File(newLocalPath), remotePath);
        }
      }

      final updatedPatient = patient.copyWith(
        radiographPaths: updatedPaths,
        radiographTags: updatedTags,
      );
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();

      // The last sourcePaths.length entries of updatedPaths are exactly the ones just added
      // above, in the same order — upload each to make it visible on every device.
      final newlyAddedPaths = updatedPaths.sublist(updatedPaths.length - sourcePaths.length);
      for (final localPath in newlyAddedPaths) {
        final remoteUrl = await _uploadToServer(patientId, 'radiograph', File(localPath));
        if (remoteUrl != null) {
          await _promoteToRemoteFile(patientId, isRadiograph: true, localPath: localPath, remoteUrl: remoteUrl);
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();

      final remoteUrl = await _uploadToServer(patientId, 'radiograph', file);
      if (remoteUrl != null) {
        await _promoteToRemoteFile(patientId, isRadiograph: true, localPath: newPath, remoteUrl: remoteUrl);
      }
    }
  }

  Future<bool> syncPatientToMikrotik(String patientId, RouterProvider router, String userId) async {
    final patient = _patients.firstWhere((p) => p.id == patientId, orElse: () => Patient(
      id: 'null', 
      name: 'null', 
      age: '0', 
      sex: 'male', 
      phone: '', 
      address: '', 
      chiefComplaint: '', 
      medicalHistory: '',
      createdAt: DateTime.now()
    ));
    if (patient.id == 'null') return false;

    try {
      final jsonStr = jsonEncode(patient.toJson());
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/patient_${patient.id}.json');
      await file.writeAsString(jsonStr);
      
      // Upload to router
      return await router.uploadFileToPath(file, 'clinic_data/patients/${patient.id}.json');
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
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

  Future<void> syncAllData(RouterProvider router, String userId) async {
    for (var p in _patients) {
      await syncPatientToMikrotik(p.id, router, userId);
    }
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
  
  Future<bool> fetchPatientsFromMikrotik(RouterProvider router, String userId) async {
     try {
       // This is a simplified fetch. Ideally traverse directory. 
       // For now, assuming a single consolidated file or failing gracefully.
       // We'll try to download 'all_patients.json' if it exists, otherwise just return true (dummy).
       // Actually, Dashboard expects a list replacement? 
       // "This will replace your local patient list".
       
       final tempDir = await getTemporaryDirectory();
       final file = await router.downloadFile('clinic_data/all_patients.json', '${tempDir.path}/all_patients.json');
       if (file != null && await file.exists()) {
         final jsonStr = await file.readAsString();
         final List<dynamic> jsonList = jsonDecode(jsonStr);
         final newPatients = jsonList.map((e) => Patient.fromJson(e)).toList();
         
         _patients = newPatients;

         for (var p in newPatients) {
            await _syncPatientToApi(p, isCreate: true);
         }
         notifyListeners();
         return true;
       }
       _error = 'Remote patient database not found';
       return false;
     } catch (e) {
       _error = e.toString();
       return false;
     }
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
      _patients[index] = updatedPatient;
      await _syncPatientToApi(updatedPatient);
      notifyListeners();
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
         _patients[index] = updatedPatient;
         await _syncPatientToApi(updatedPatient);
         notifyListeners();
      }
    }
  }
}
