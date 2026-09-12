import 'package:flutter/material.dart';
import '../models/clinic_user.dart';
import '../models/cosmetic_service.dart';
import '../services/firebase_sync_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/cosmetic_catalog_service.dart';

class CosmeticProvider with ChangeNotifier {
  final List<CosmeticSession> _sessions = [];
  final List<CosmeticPackage> _packages = [];
  final List<CosmeticCatalogService> _catalogServices = [];
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _sessions.clear();
      _packages.clear();
      _catalogServices.clear();
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         loadData();
      } else {
         debugPrint('CosmeticProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  CosmeticProvider() {
    // loadData init moved to updateCurrentUser to ensure filter is applied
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
    _firebaseSync.syncData('patient_laser_settings', patientId, {
      'settings': _patientLaserDefaults[patientId]
    });
    notifyListeners();
  }

  // --- Session Management ---

  void addSession(CosmeticSession session) {
    _sessions.add(session);
    
    // Auto-deduct from package if applicable
    if (session is LaserSession && session.isPackageSession) {
      _deductFromPackage(session.patientId, CosmeticServiceType.laser);
    } else if (session is SkinCareSession && session.isPackageSession) {
      _deductFromPackage(session.patientId, CosmeticServiceType.skinCare);
    }
    
    _firebaseSync.syncData('cosmetic_sessions', session.id, session.toJson());
    _saveToLocalFile(); // Redundancy
    notifyListeners();
  }

  void updateSession(CosmeticSession session) {
    final index = _sessions.indexWhere((s) => s.id == session.id);
    if (index != -1) {
      _sessions[index] = session;
      _firebaseSync.syncData('cosmetic_sessions', session.id, session.toJson());
      _saveToLocalFile();
      notifyListeners();
    }
  }

  void addVisitToSession(String sessionId, CosmeticVisit visit) {
    final session = _sessions.firstWhere((s) => s.id == sessionId);
    session.visits.add(visit);
    _firebaseSync.syncData('cosmetic_sessions', session.id, session.toJson());
    _saveToLocalFile();
    notifyListeners();
  }

  void removeVisitFromSession(String sessionId, String visitId) {
    final session = _sessions.firstWhere((s) => s.id == sessionId);
    session.visits.removeWhere((v) => v.id == visitId);
    _firebaseSync.syncData('cosmetic_sessions', session.id, session.toJson());
    _saveToLocalFile();
    notifyListeners();
  }

  void _deductFromPackage(String patientId, CosmeticServiceType type) {
    final package = _packages.firstWhere(
      (p) => p.patientId == patientId && p.type == type && !p.isCompleted,
      orElse: () => throw Exception('No active package found for this service'),
    );
    package.usedSessions++;
    _firebaseSync.syncData('cosmetic_packages', package.id, package.toJson());
    _saveToLocalFile(); // Keep local sync updated
  }

  // --- Package Management ---

  void addPackage(CosmeticPackage package) {
    _packages.add(package);
    _firebaseSync.syncData('cosmetic_packages', package.id, package.toJson());
    _saveToLocalFile();
    notifyListeners();
  }

  List<CosmeticPackage> getPatientPackages(String patientId) {
    return _packages.where((p) => p.patientId == patientId).toList();
  }

  // --- Catalog Management ---

  void addCatalogService(CosmeticCatalogService service) {
    _catalogServices.add(service);
    _firebaseSync.syncData('cosmetic_catalog', service.id, service.toJson());
    _saveToLocalFile();
    notifyListeners();
  }

  void updateCatalogService(CosmeticCatalogService service) {
    final index = _catalogServices.indexWhere((s) => s.id == service.id);
    if (index != -1) {
      _catalogServices[index] = service;
      _firebaseSync.syncData('cosmetic_catalog', service.id, service.toJson());
      _saveToLocalFile();
      notifyListeners();
    }
  }

  void deleteCatalogService(String id) {
    _catalogServices.removeWhere((s) => s.id == id);
    _firebaseSync.deleteData('cosmetic_catalog', id);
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
      // Load Settings
      final settingsDoc = await FirebaseFirestore.instance.collection('settings').doc('cosmetic_settings_$clinicId').get();
      if (settingsDoc.exists) {
        final data = settingsDoc.data()!;
        if (data.containsKey('exchangeRate')) _exchangeRate = (data['exchangeRate'] as num).toDouble();
        if (data.containsKey('laserMachineSettings')) {
          final loadedSettings = Map<String, dynamic>.from(data['laserMachineSettings']);
          loadedSettings.forEach((key, value) {
            _laserMachineSettings[key] = LaserMachine.fromJson(Map<String, dynamic>.from(value));
          });
        }
      }

      // Load Sessions
      final sessionsData = await _firebaseSync.fetchCollection('cosmetic_sessions', clinicId: clinicId);
      if (sessionsData != null) {
        _sessions.clear();
        _sessions.addAll(sessionsData.map((data) => CosmeticSession.fromJson(data)));
      }

      // Load Packages
      final packagesData = await _firebaseSync.fetchCollection('cosmetic_packages', clinicId: clinicId);
      if (packagesData != null) {
        _packages.clear();
        _packages.addAll(packagesData.map((data) => CosmeticPackage.fromJson(data)));
      }

      // Load Catalog Services
      final catalogData = await _firebaseSync.fetchCollection('cosmetic_catalog', clinicId: clinicId);
      if (catalogData != null) {
        _catalogServices.clear();
        _catalogServices.addAll(catalogData.map((data) => CosmeticCatalogService.fromJson(data)));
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

  Future<void> _syncSettings() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    _isSyncing = true;
    notifyListeners();
    try {
      await _firebaseSync.syncData('settings', 'cosmetic_settings_$clinicId', {
        'exchangeRate': _exchangeRate,
        'laserMachineSettings': _laserMachineSettings.map((k, v) => MapEntry(k, v.toJson())),
        'botoxBrands': _botoxBrands,
        'fillerBrands': _fillerBrands,
        'skinCareTreatments': _skinCareTreatments,
        'skinCareSerums': _skinCareSerums,
      });
      _lastSyncTime = DateTime.now();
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
}
