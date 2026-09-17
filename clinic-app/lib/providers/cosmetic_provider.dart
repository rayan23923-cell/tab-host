import 'dart:async';
import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/clinic_user.dart';
import '../models/cosmetic_service.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/cosmetic_catalog_service.dart';

class CosmeticProvider with ChangeNotifier {
  static const String _sessionsType = 'cosmetic_sessions';
  static const String _packagesType = 'cosmetic_packages';
  static const String _catalogType = 'cosmetic_catalog_services';
  static const String _settingsType = 'cosmetic_settings';

  final List<CosmeticSession> _sessions = [];
  final List<CosmeticPackage> _packages = [];
  final List<CosmeticCatalogService> _catalogServices = [];
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  ClinicUser? _currentUser;
  StreamSubscription? _connectivitySub;

  /// Ids of sessions/packages/catalog services saved locally that haven't reached clinic-system
  /// yet — see the same field on `NoteProvider` for the full rationale. Previously every mutation
  /// here was a fire-and-forget `.catchError` with no record of what failed, so a create/update
  /// made while offline was gone for good unless the next `loadData()` happened to refetch it.
  final Set<String> _pendingSessionIds = {};
  final Set<String> _pendingPackageIds = {};
  final Set<String> _pendingCatalogIds = {};

  /// Settings (exchange rate, laser machines, brand lists, per-patient laser defaults) are one
  /// blob per clinic rather than a list of records, so they get a single dirty flag instead of a
  /// pending-id set.
  bool _settingsDirty = false;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _sessions.clear();
      _packages.clear();
      _catalogServices.clear();

      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadLocalCosmeticData(clinicId);
         loadData();
      } else {
         debugPrint('CosmeticProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  CosmeticProvider() {
    // loadData init moved to updateCurrentUser to ensure filter is applied
    _initConnectivityListener();
  }

  /// Same pattern as `PatientProvider._initConnectivityListener` — flush anything that couldn't
  /// reach clinic-system the moment the network comes back.
  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        syncPendingCosmeticData();
      }
    });
  }

  /// Populates the in-memory lists from the local cache immediately (before/without the network
  /// calls in [loadData]) so the Cosmetic tab isn't empty while offline or before the first
  /// server round-trip completes.
  Future<void> _loadLocalCosmeticData(String clinicId) async {
    try {
      final settingsRows = await _localDb.getEntities(_settingsType, clinicId);
      if (settingsRows.isNotEmpty) _applySettingsJson(settingsRows.first);
      // Restores whether an offline settings edit is still waiting to reach the server — without
      // this, an app restart while offline would silently drop it the moment loadData() next
      // succeeds and overwrites these fields with the (stale) server copy.
      _settingsDirty = (await _localDb.getUnsyncedEntityIds(_settingsType, clinicId)).isNotEmpty;

      final sessions = await _localDb.getEntities(_sessionsType, clinicId);
      _sessions
        ..clear()
        ..addAll(sessions.map(CosmeticSession.fromJson));
      final packages = await _localDb.getEntities(_packagesType, clinicId);
      _packages
        ..clear()
        ..addAll(packages.map(CosmeticPackage.fromJson));
      final catalog = await _localDb.getEntities(_catalogType, clinicId);
      _catalogServices
        ..clear()
        ..addAll(catalog.map(CosmeticCatalogService.fromJson));

      _pendingSessionIds
        ..clear()
        ..addAll(await _localDb.getUnsyncedEntityIds(_sessionsType, clinicId));
      _pendingPackageIds
        ..clear()
        ..addAll(await _localDb.getUnsyncedEntityIds(_packagesType, clinicId));
      _pendingCatalogIds
        ..clear()
        ..addAll(await _localDb.getUnsyncedEntityIds(_catalogType, clinicId));

      notifyListeners();
    } catch (e) {
      debugPrint('CosmeticProvider: error loading local cache: $e');
    }
  }

  /// Retries every session/package/catalog-service create or update that failed earlier, plus a
  /// dirty settings blob, once connectivity (or the Cosmetic tab) comes back. A no-op unless
  /// there's actually something pending.
  Future<void> syncPendingCosmeticData() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) return;
    if (_pendingSessionIds.isEmpty && _pendingPackageIds.isEmpty && _pendingCatalogIds.isEmpty && !_settingsDirty) {
      return;
    }

    debugPrint('CosmeticProvider: connectivity restored, retrying pending cosmetic data...');
    await _retryPendingSessions(clinicId);
    await _retryPendingPackages(clinicId);
    await _retryPendingCatalogServices(clinicId);
    if (_settingsDirty) await _syncSettings();
    notifyListeners();
  }

  Future<void> _retryPendingSessions(String clinicId) async {
    if (_pendingSessionIds.isEmpty) return;
    Set<String> serverIds;
    try {
      final raw = await _api.listCosmeticSessions(clinicId);
      serverIds = raw.map((d) => ClinicSystemApiService.cosmeticSessionResponseToJson(d)['id'] as String).toSet();
    } catch (e) {
      debugPrint('CosmeticProvider: could not check server sessions for retry: $e');
      return;
    }
    for (final id in _pendingSessionIds.toList()) {
      final session = _sessions.cast<CosmeticSession?>().firstWhere((s) => s?.id == id, orElse: () => null);
      if (session == null) {
        _pendingSessionIds.remove(id);
        continue;
      }
      await _pushSession(session, isCreate: !serverIds.contains(id));
    }
  }

  Future<void> _retryPendingPackages(String clinicId) async {
    if (_pendingPackageIds.isEmpty) return;
    Set<String> serverIds;
    try {
      final raw = await _api.listCosmeticPackages(clinicId);
      serverIds = raw.map((d) => ClinicSystemApiService.cosmeticPackageResponseToJson(d)['id'] as String).toSet();
    } catch (e) {
      debugPrint('CosmeticProvider: could not check server packages for retry: $e');
      return;
    }
    for (final id in _pendingPackageIds.toList()) {
      final package = _packages.cast<CosmeticPackage?>().firstWhere((p) => p?.id == id, orElse: () => null);
      if (package == null) {
        _pendingPackageIds.remove(id);
        continue;
      }
      await _pushPackage(package, isCreate: !serverIds.contains(id));
    }
  }

  Future<void> _retryPendingCatalogServices(String clinicId) async {
    if (_pendingCatalogIds.isEmpty) return;
    Set<String> serverIds;
    try {
      final raw = await _api.listCosmeticCatalogServices(clinicId);
      serverIds = raw.map((d) => ClinicSystemApiService.cosmeticCatalogServiceResponseToJson(d)['id'] as String).toSet();
    } catch (e) {
      debugPrint('CosmeticProvider: could not check server catalog services for retry: $e');
      return;
    }
    for (final id in _pendingCatalogIds.toList()) {
      final service = _catalogServices.cast<CosmeticCatalogService?>().firstWhere((s) => s?.id == id, orElse: () => null);
      if (service == null) {
        _pendingCatalogIds.remove(id);
        continue;
      }
      await _pushCatalogService(service, isCreate: !serverIds.contains(id));
    }
  }

  Future<void> _pushSession(CosmeticSession session, {required bool isCreate}) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    await _localDb.saveEntity(_sessionsType, session.toJson(), isSynced: false);
    try {
      if (isCreate) {
        await _api.createCosmeticSession(clinicId: clinicId, sessionJson: session.toJson());
      } else {
        await _api.updateCosmeticSession(clinicId: clinicId, sessionId: session.id, sessionJson: session.toJson());
      }
      _pendingSessionIds.remove(session.id);
      await _localDb.updateEntitySyncStatus(_sessionsType, session.id, true);
    } catch (e) {
      debugPrint('CosmeticProvider: session push failed for ${session.id}: $e');
      _pendingSessionIds.add(session.id);
    }
  }

  Future<void> _pushPackage(CosmeticPackage package, {required bool isCreate}) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    await _localDb.saveEntity(_packagesType, package.toJson(), isSynced: false);
    try {
      if (isCreate) {
        await _api.createCosmeticPackage(clinicId: clinicId, packageJson: package.toJson());
      } else {
        await _api.updateCosmeticPackage(clinicId: clinicId, packageId: package.id, packageJson: package.toJson());
      }
      _pendingPackageIds.remove(package.id);
      await _localDb.updateEntitySyncStatus(_packagesType, package.id, true);
    } catch (e) {
      debugPrint('CosmeticProvider: package push failed for ${package.id}: $e');
      _pendingPackageIds.add(package.id);
    }
  }

  Future<void> _pushCatalogService(CosmeticCatalogService service, {required bool isCreate}) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    await _localDb.saveEntity(_catalogType, service.toJson(), isSynced: false);
    try {
      if (isCreate) {
        await _api.createCosmeticCatalogService(clinicId: clinicId, serviceJson: service.toJson());
      } else {
        await _api.updateCosmeticCatalogService(clinicId: clinicId, serviceId: service.id, serviceJson: service.toJson());
      }
      _pendingCatalogIds.remove(service.id);
      await _localDb.updateEntitySyncStatus(_catalogType, service.id, true);
    } catch (e) {
      debugPrint('CosmeticProvider: catalog service push failed for ${service.id}: $e');
      _pendingCatalogIds.add(service.id);
    }
  }

  // Exchange rate: 1 USD = X IQD
  double _exchangeRate = 1500.0;

  // Machine Settings: Machine Name -> LaserMachine
  final Map<String, LaserMachine> _laserMachineSettings = {
    'Candela': LaserMachine(
      name: 'Candela',
      defaultRoom: 'Room 1',
      wavelengths: ['755nm', '1064nm'],
      supportedSpotSizes: [12.0, 15.0, 18.0, 20.0, 22.0, 24.0],
      maxStrokes: 5000,
    ),
    'Duetto': LaserMachine(
      name: 'Duetto',
      defaultRoom: 'Room 2',
      wavelengths: ['755nm', '1064nm', 'Simultaneous'],
      supportedSpotSizes: [10.0, 12.0, 14.0, 16.0],
      maxStrokes: 3000,
    ),
    'Soprano': LaserMachine(
      name: 'Soprano',
      defaultRoom: 'Room 3',
      wavelengths: ['810nm'],
      supportedSpotSizes: [10.0, 15.0, 20.0],
      maxStrokes: 8000,
    ),
  };

  // Other Service Settings
  List<String> _botoxBrands = ['Allergan', 'Dysport', 'Masport'];
  List<String> _fillerBrands = ['Juvederm', 'Restylane', 'Belotero'];
  List<String> _skinCareTreatments = ['Hydrafacial', 'Carbon Peel', 'Dermapen', 'PRP'];
  List<String> _skinCareSerums = ['Vitamin C', 'Hyaluronic Acid', 'Retinol', 'Glutathione'];

  // Sync status
  DateTime? _lastSyncTime;
  bool _isSyncing = false;

  // Patient Laser Settings: PatientID -> Machine Name -> Settings
  final Map<String, Map<String, Map<String, dynamic>>> _patientLaserDefaults = {};

  List<CosmeticSession> get sessions => List.unmodifiable(_sessions);
  List<CosmeticPackage> get collections => List.unmodifiable(_packages);
  List<CosmeticCatalogService> get catalogServices => List.unmodifiable(_catalogServices);
  double get exchangeRate => _exchangeRate;

  void setExchangeRate(double rate) {
    _exchangeRate = rate;
    _syncSettings();
    notifyListeners();
  }

  int getMaxStrokes(String machine) => _laserMachineSettings[machine]?.maxStrokes ?? 0;

  void setMachineSettings(LaserMachine machine) {
    _laserMachineSettings[machine.name] = machine;
    _syncSettings();
    notifyListeners();
  }

  // Laser machine CRUD operations
  void addLaserMachine(LaserMachine machine) {
    if (_laserMachineSettings.containsKey(machine.name)) {
      throw Exception('Machine with name "${machine.name}" already exists');
    }
    _laserMachineSettings[machine.name] = machine;
    _syncSettings();
    notifyListeners();
  }

  void removeLaserMachine(String machineName) {
    _laserMachineSettings.remove(machineName);
    _syncSettings();
    notifyListeners();
  }

  void updateLaserMachine(String oldName, LaserMachine newMachine) {
    if (oldName != newMachine.name && _laserMachineSettings.containsKey(newMachine.name)) {
      throw Exception('Machine with name "${newMachine.name}" already exists');
    }
    _laserMachineSettings.remove(oldName);
    _laserMachineSettings[newMachine.name] = newMachine;
    _syncSettings();
    notifyListeners();
  }

  Map<String, LaserMachine> get allMachineSettings => Map.unmodifiable(_laserMachineSettings);
  List<String> get botoxBrands => List.unmodifiable(_botoxBrands);
  List<String> get fillerBrands => List.unmodifiable(_fillerBrands);
  List<String> get skinCareTreatments => List.unmodifiable(_skinCareTreatments);
  List<String> get skinCareSerums => List.unmodifiable(_skinCareSerums);

  DateTime? get lastSyncTime => _lastSyncTime;
  bool get isSyncing => _isSyncing;

  void setBotoxBrands(List<String> brands) { _botoxBrands = brands; _syncSettings(); notifyListeners(); }
  void setFillerBrands(List<String> brands) { _fillerBrands = brands; _syncSettings(); notifyListeners(); }
  void setSkinCareTreatments(List<String> treatments) { _skinCareTreatments = treatments; _syncSettings(); notifyListeners(); }
  void setSkinCareSerums(List<String> serums) { _skinCareSerums = serums; _syncSettings(); notifyListeners(); }

  Map<String, dynamic>? getPatientLaserSettings(String patientId, String machine) {
    return _patientLaserDefaults[patientId]?[machine];
  }

  void updatePatientLaserSettings(String patientId, String machine, Map<String, dynamic> settings) {
    _patientLaserDefaults.putIfAbsent(patientId, () => {});
    _patientLaserDefaults[patientId]![machine] = settings;
    // Folded into the same one-row-per-clinic cosmetic settings blob as the
    // machine/brand lists below — it's clinic-scoped convenience data too,
    // just keyed by patient, and doesn't warrant its own server table.
    _syncSettings();
    notifyListeners();
  }

  // --- Session Management ---

  /// Uploads [file] as one before/after photo of session [sessionId] and returns the server's
  /// relative file URL, or null on failure (offline, no clinic yet, ...) — callers keep the
  /// local path in that case. [kind] is `"before"` or `"after"`, matching the server's own
  /// `CosmeticSessionFile.kind`. Mirrors `PatientProvider._uploadToServer`.
  Future<String?> uploadSessionImage(String sessionId, String kind, File file) async {
    final clinicId = _currentUser?.clinicId;
    // 'main_clinic' is clinic-system's real, working clinic id for this on-prem deployment —
    // not the legacy Firebase placeholder it looks like — so it must not be excluded here.
    if (clinicId == null) return null;
    try {
      final response = await _api.uploadCosmeticSessionFile(clinicId: clinicId, sessionId: sessionId, kind: kind, file: file);
      return response['url'] as String?;
    } catch (e) {
      debugPrint('CosmeticProvider: image upload failed for session $sessionId: $e');
      return null;
    }
  }

  Future<void> addSession(CosmeticSession session) async {
    _sessions.add(session);

    // Auto-deduct from package if applicable
    if (session is LaserSession && session.isPackageSession) {
      await _deductFromPackage(session.patientId, CosmeticServiceType.laser);
    } else if (session is SkinCareSession && session.isPackageSession) {
      await _deductFromPackage(session.patientId, CosmeticServiceType.skinCare);
    }

    notifyListeners();
    await _pushSession(session, isCreate: true);
    _saveToLocalFile(); // Redundancy
    notifyListeners();
  }

  Future<void> updateSession(CosmeticSession session) async {
    final index = _sessions.indexWhere((s) => s.id == session.id);
    if (index == -1) return;

    _sessions[index] = session;
    notifyListeners();
    await _pushSession(session, isCreate: false);
    _saveToLocalFile();
    notifyListeners();
  }

  Future<void> addVisitToSession(String sessionId, CosmeticVisit visit) async {
    final session = _sessions.firstWhere((s) => s.id == sessionId);
    session.visits.add(visit);
    notifyListeners();
    await _pushSession(session, isCreate: false);
    _saveToLocalFile();
    notifyListeners();
  }

  Future<void> removeVisitFromSession(String sessionId, String visitId) async {
    final session = _sessions.firstWhere((s) => s.id == sessionId);
    session.visits.removeWhere((v) => v.id == visitId);
    notifyListeners();
    await _pushSession(session, isCreate: false);
    _saveToLocalFile();
    notifyListeners();
  }

  Future<void> _deductFromPackage(String patientId, CosmeticServiceType type) async {
    final package = _packages.firstWhere(
      (p) => p.patientId == patientId && p.type == type && !p.isCompleted,
      orElse: () => throw Exception('No active package found for this service'),
    );
    package.usedSessions++;
    await _pushPackage(package, isCreate: false);
    _saveToLocalFile(); // Keep local sync updated
  }

  // --- Package Management ---

  Future<void> addPackage(CosmeticPackage package) async {
    _packages.add(package);
    notifyListeners();
    await _pushPackage(package, isCreate: true);
    _saveToLocalFile();
    notifyListeners();
  }

  List<CosmeticPackage> getPatientPackages(String patientId) {
    return _packages.where((p) => p.patientId == patientId).toList();
  }

  // --- Catalog Management ---

  Future<void> addCatalogService(CosmeticCatalogService service) async {
    _catalogServices.add(service);
    notifyListeners();
    await _pushCatalogService(service, isCreate: true);
    _saveToLocalFile();
    notifyListeners();
  }

  Future<void> updateCatalogService(CosmeticCatalogService service) async {
    final index = _catalogServices.indexWhere((s) => s.id == service.id);
    if (index == -1) return;

    _catalogServices[index] = service;
    notifyListeners();
    await _pushCatalogService(service, isCreate: false);
    _saveToLocalFile();
    notifyListeners();
  }

  Future<void> deleteCatalogService(String id) async {
    _catalogServices.removeWhere((s) => s.id == id);
    _pendingCatalogIds.remove(id);
    await _localDb.deleteEntity(_catalogType, id);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteCosmeticCatalogService(clinicId: clinicId, serviceId: id);
    } catch (e) {
      debugPrint('CosmeticProvider: delete catalog service failed for $id: $e');
    }
    _saveToLocalFile();
    notifyListeners();
  }

  List<CosmeticCatalogService> getServicesByType(CosmeticServiceType type) {
    return _catalogServices.where((s) => s.type == type).toList();
  }

  // --- Botox Retouch Logic ---

  bool canRequestFreeRetouch(String patientId, String originalSessionId) {
    final originalSession = _sessions.firstWhere(
      (s) => s.id == originalSessionId && s is BotoxSession,
      orElse: () => throw Exception('Session not found'),
    ) as BotoxSession;

    final now = DateTime.now();
    final difference = now.difference(originalSession.date).inDays;

    return difference >= 14 && difference <= 21;
  }

  // --- Financial Reports ---

  Map<String, double> getDoctorCommissions(String doctorId, DateTime start, DateTime end) {
    double totalIncomeIQD = 0;
    double totalIncomeUSD = 0;

    final periodSessions = _sessions.where((s) =>
      s.doctorId == doctorId &&
      s.date.isAfter(start) &&
      s.date.isBefore(end)
    );

    for (var session in periodSessions) {
      totalIncomeIQD += session.priceIQD;
      totalIncomeUSD += session.priceUSD;
    }

    // Example 40% commission
    return {
      'commissionIQD': totalIncomeIQD * 0.4,
      'commissionUSD': totalIncomeUSD * 0.4,
      'totalIQD': totalIncomeIQD,
      'totalUSD': totalIncomeUSD,
    };
  }

  // --- Material Consumption ---

  double getFillerConsumption(DateTime date) {
    return _sessions
        .where((s) => s.type == CosmeticServiceType.filler &&
                s.date.year == date.year &&
                s.date.month == date.month &&
                s.date.day == date.day)
        .cast<FillerSession>()
        .fold(0.0, (sum, s) => sum + s.volume);
  }

  // --- Initialization / Persistence ---

  Future<void> loadData() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    try {
      // Load Settings — skipped when _settingsDirty, same reasoning as skipping pending
      // sessions/packages/catalog items below: a routine refresh must not clobber an offline
      // settings edit that hasn't reached the server yet.
      final settings = await _api.getCosmeticSettings(clinicId);
      if (settings != null && !_settingsDirty) {
        final data = ClinicSystemApiService.cosmeticSettingsResponseToJson(settings);
        _applySettingsJson(data);
        await _localDb.saveEntity(_settingsType, _settingsToJson(clinicId), isSynced: true);
      }

      // Load Sessions — merge rather than replace so a pending local session (in
      // _pendingSessionIds) doesn't get clobbered by a routine refresh before it's pushed.
      final sessionsData = await _api.listCosmeticSessions(clinicId);
      for (final data in sessionsData) {
        final session = CosmeticSession.fromJson(ClinicSystemApiService.cosmeticSessionResponseToJson(data));
        if (_pendingSessionIds.contains(session.id)) continue;
        final index = _sessions.indexWhere((s) => s.id == session.id);
        if (index == -1) {
          _sessions.add(session);
        } else {
          _sessions[index] = session;
        }
        await _localDb.saveEntity(_sessionsType, session.toJson(), isSynced: true);
      }

      // Load Packages
      final packagesData = await _api.listCosmeticPackages(clinicId);
      for (final data in packagesData) {
        final package = CosmeticPackage.fromJson(ClinicSystemApiService.cosmeticPackageResponseToJson(data));
        if (_pendingPackageIds.contains(package.id)) continue;
        final index = _packages.indexWhere((p) => p.id == package.id);
        if (index == -1) {
          _packages.add(package);
        } else {
          _packages[index] = package;
        }
        await _localDb.saveEntity(_packagesType, package.toJson(), isSynced: true);
      }

      // Load Catalog Services
      final catalogData = await _api.listCosmeticCatalogServices(clinicId);
      for (final data in catalogData) {
        final service = CosmeticCatalogService.fromJson(ClinicSystemApiService.cosmeticCatalogServiceResponseToJson(data));
        if (_pendingCatalogIds.contains(service.id)) continue;
        final index = _catalogServices.indexWhere((s) => s.id == service.id);
        if (index == -1) {
          _catalogServices.add(service);
        } else {
          _catalogServices[index] = service;
        }
        await _localDb.saveEntity(_catalogType, service.toJson(), isSynced: true);
      }

      notifyListeners();
      _saveToLocalFile(); // Sync cloud -> local
    } catch (e) {
      debugPrint('Error loading cosmetic data: $e');
      await _loadFromLocalFile(); // Fallback to local
    }
  }

  bool isRoomFunctional(String? roomName) {
    if (roomName == null) return true;
    final machinesInRoom = _laserMachineSettings.values.where((m) => m.defaultRoom == roomName);
    if (machinesInRoom.isEmpty) return true; // No machine assigned to this room, so it's functional
    return machinesInRoom.every((m) => m.status == MachineStatus.active);
  }

  Future<void> setMachineStatus(String machineName, MachineStatus status) async {
    if (_laserMachineSettings.containsKey(machineName)) {
      final m = _laserMachineSettings[machineName]!;
      _laserMachineSettings[machineName] = LaserMachine(
        name: m.name,
        defaultRoom: m.defaultRoom,
        wavelengths: m.wavelengths,
        supportedSpotSizes: m.supportedSpotSizes,
        maxStrokes: m.maxStrokes,
        status: status,
      );
      await _syncSettings();
      notifyListeners();
    }
  }

  /// The full settings blob as stored both locally (via `saveEntity`) and on the server (via
  /// `upsertCosmeticSettings`) — one row per clinic, keyed by [clinicId] as its "id" since there's
  /// no separate settings id.
  Map<String, dynamic> _settingsToJson(String clinicId) => {
    'id': clinicId,
    'clinicId': clinicId,
    'exchangeRate': _exchangeRate,
    'laserMachineSettings': _laserMachineSettings.map((k, v) => MapEntry(k, v.toJson())),
    'botoxBrands': _botoxBrands,
    'fillerBrands': _fillerBrands,
    'skinCareTreatments': _skinCareTreatments,
    'skinCareSerums': _skinCareSerums,
    'patientLaserDefaults': _patientLaserDefaults,
  };

  /// Shared by [loadData] (applying the server's copy) and [_loadLocalCosmeticData] (applying the
  /// local cache) so the two can't drift into parsing the same JSON shape differently.
  void _applySettingsJson(Map<String, dynamic> data) {
    if (data.containsKey('exchangeRate')) _exchangeRate = (data['exchangeRate'] as num).toDouble();
    if (data['laserMachineSettings'] != null) {
      final loadedSettings = Map<String, dynamic>.from(data['laserMachineSettings']);
      loadedSettings.forEach((key, value) {
        _laserMachineSettings[key] = LaserMachine.fromJson(Map<String, dynamic>.from(value));
      });
    }
    if (data['botoxBrands'] != null) _botoxBrands = List<String>.from(data['botoxBrands']);
    if (data['fillerBrands'] != null) _fillerBrands = List<String>.from(data['fillerBrands']);
    if (data['skinCareTreatments'] != null) _skinCareTreatments = List<String>.from(data['skinCareTreatments']);
    if (data['skinCareSerums'] != null) _skinCareSerums = List<String>.from(data['skinCareSerums']);
    if (data['patientLaserDefaults'] != null) {
      _patientLaserDefaults.clear();
      (data['patientLaserDefaults'] as Map).forEach((patientId, machines) {
        _patientLaserDefaults[patientId as String] = (machines as Map).map(
          (machine, value) => MapEntry(machine as String, Map<String, dynamic>.from(value)),
        );
      });
    }
  }

  Future<void> _syncSettings() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    // Local-first, same as sessions/packages/catalog: this survives an app restart while offline,
    // where an in-memory-only _settingsDirty flag would otherwise be silently lost and the next
    // successful loadData() would overwrite this edit with the server's stale copy.
    await _localDb.saveEntity(_settingsType, _settingsToJson(clinicId), isSynced: false);

    _isSyncing = true;
    notifyListeners();
    try {
      await _api.upsertCosmeticSettings(
        clinicId: clinicId,
        exchangeRate: _exchangeRate,
        details: {
          'laserMachineSettings': _laserMachineSettings.map((k, v) => MapEntry(k, v.toJson())),
          'botoxBrands': _botoxBrands,
          'fillerBrands': _fillerBrands,
          'skinCareTreatments': _skinCareTreatments,
          'skinCareSerums': _skinCareSerums,
          'patientLaserDefaults': _patientLaserDefaults,
        },
      );
      _lastSyncTime = DateTime.now();
      _settingsDirty = false;
      await _localDb.updateEntitySyncStatus(_settingsType, clinicId, true);
    } catch (e) {
      debugPrint('CosmeticProvider: settings sync failed: $e');
      _settingsDirty = true;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  void saveData() {
    // Deprecated: Data is now synced incrementally.
  }

  // --- Local Backup ---

  Future<void> _saveToLocalFile() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/cosmetic_backup.json');

      final data = {
        'sessions': _sessions.map((s) => s.toJson()).toList(),
        'packages': _packages.map((p) => p.toJson()).toList(),
        'catalogServices': _catalogServices.map((s) => s.toJson()).toList(),
        'settings': {
          'exchangeRate': _exchangeRate,
          'laserMachineSettings': _laserMachineSettings,
          'botoxBrands': _botoxBrands,
          'fillerBrands': _fillerBrands,
          'skinCareTreatments': _skinCareTreatments,
          'skinCareSerums': _skinCareSerums,
        },
        'patientLaserDefaults': _patientLaserDefaults, // Ensure this map is encodable
      };

      await file.writeAsString(jsonEncode(data));
      debugPrint('CosmeticProvider: Saved local backup.');
    } catch (e) {
      debugPrint('CosmeticProviderError saving local backup: $e');
    }
  }

  Future<void> _loadFromLocalFile() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/cosmetic_backup.json');
      if (!await file.exists()) return;

      final jsonString = await file.readAsString();
      final data = jsonDecode(jsonString) as Map<String, dynamic>;

      if (data.containsKey('settings')) {
        final settings = data['settings'];
        if (settings['exchangeRate'] != null) _exchangeRate = settings['exchangeRate'];
        if (settings['laserMachineSettings'] != null) {
          _laserMachineSettings.clear();
          (settings['laserMachineSettings'] as Map).forEach((k, v) => _laserMachineSettings[k] = LaserMachine.fromJson(Map<String, dynamic>.from(v)));
        }
        if (settings['botoxBrands'] != null) _botoxBrands = List<String>.from(settings['botoxBrands']);
        if (settings['fillerBrands'] != null) _fillerBrands = List<String>.from(settings['fillerBrands']);
        if (settings['skinCareTreatments'] != null) _skinCareTreatments = List<String>.from(settings['skinCareTreatments']);
        if (settings['skinCareSerums'] != null) _skinCareSerums = List<String>.from(settings['skinCareSerums']);
      }

      if (data.containsKey('sessions')) {
        _sessions.clear();
        _sessions.addAll((data['sessions'] as List).map((e) => CosmeticSession.fromJson(e)));
      }

      if (data.containsKey('packages')) {
        _packages.clear();
        _packages.addAll((data['packages'] as List).map((e) => CosmeticPackage.fromJson(e)));
      }

      if (data.containsKey('catalogServices')) {
        _catalogServices.clear();
        _catalogServices.addAll((data['catalogServices'] as List).map((e) => CosmeticCatalogService.fromJson(e)));
      }

      notifyListeners();
      debugPrint('CosmeticProvider: Loaded from local backup.');
    } catch (e) {
      debugPrint('CosmeticProviderError loading local backup: $e');
    }
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }
}
