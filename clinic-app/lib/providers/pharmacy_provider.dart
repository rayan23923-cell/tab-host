import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/pharmacy_drug.dart';
import '../models/pharmacy_supplier.dart';
import '../models/pharmacy_transaction.dart';
import '../models/pharmacy_cart_item.dart';
import '../models/prescription.dart';
import '../models/cart_session.dart';
import '../services/clinic_system_api_service.dart';
import '../data/pharmacy_data.dart';
import '../services/local_db_service.dart';
import '../models/clinic_user.dart';
import 'dart:io';

class PharmacyProvider with ChangeNotifier {
  List<PharmacyDrug> _drugs = [];
  List<PharmacyTransaction> _transactions = [];
  List<String> _formCategories = [];
  List<String> _drugCategories = [];
  List<String> _boxes = [];
  List<Prescription> _pendingPrescriptions = [];
  String _reportPaperType = 'Thermal'; // Default to Thermal
  List<CartSession> _activeSessions = [CartSession(id: 'default', cart: [])];
  int _currentSessionIndex = 0;
  bool _isLoading = false;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      // Clear data from previous clinic
      _drugs.clear();
      _transactions.clear();
      _pendingPrescriptions.clear();
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null) {
         _loadDrugs();
         if (clinicId != 'main_clinic') {
           _initCloudListeners();
           syncDrugsRemote();
         }
      } else {
         debugPrint('PharmacyProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  void updateSettingsFromClinic({required String reportPaperType}) {
    _reportPaperType = reportPaperType;
    notifyListeners();
  }
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  StreamSubscription? _cloudSub;
  StreamSubscription? _txSub;
  StreamSubscription? _prescriptionSub;
  StreamSubscription? _boxSub;
  StreamSubscription? _formCatSub;
  StreamSubscription? _drugCatSub;
  StreamSubscription? _supplierSub;

  List<PharmacyDrug> get drugs => _drugs;
  List<PharmacySupplier> _suppliers = [];
  List<PharmacySupplier> get suppliers => _suppliers;
  List<PharmacyTransaction> get transactions => _transactions;
  List<String> get formCategories => _formCategories;
  List<String> get drugCategories => _drugCategories;
  List<String> get boxes => _boxes;
  List<Prescription> get pendingPrescriptions => _pendingPrescriptions;
  String get reportPaperType => _reportPaperType;
  List<CartSession> get activeSessions => _activeSessions;
  int get currentSessionIndex => _currentSessionIndex;
  CartSession get currentSession => _activeSessions[_currentSessionIndex];
  bool get isLoading => _isLoading;

  PharmacyProvider() {
    _loadDrugs();
    _loadTransactions();
    _loadFormCategories();
    _loadDrugCategories();
    _loadBoxes();
    _loadSuppliers();
    _loadReportPreferences();
    // Cloud listeners init moved to updateCurrentUser to ensure filter is applied
  }

  void _initCloudListeners() {
    _cloudSub?.cancel();
    _txSub?.cancel();
    _formCatSub?.cancel();
    _drugCatSub?.cancel();
    _boxSub?.cancel();
    _supplierSub?.cancel();
    _prescriptionSub?.cancel();

    _initCloudListener();
    _initTransactionCloudListener();
    _initFormCategoryCloudListener();
    _initDrugCategoryCloudListener();
    _initBoxCloudListener();
    _initSupplierCloudListener();
    _initPrescriptionCloudListener();
  }

  Future<void> _loadReportPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    _reportPaperType = prefs.getString('pharmacy_report_paper_type') ?? 'Thermal';
    notifyListeners();
  }

  Future<void> setReportPaperType(String type) async {
    _reportPaperType = type;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pharmacy_report_paper_type', type);
    notifyListeners();
  }

  /// Prescriptions moved to clinic-system (see `PrescriptionHistoryProvider`) — this now
  /// one-shot fetches the pending queue from there instead of a Firestore stream, since a
  /// live Firestore listener on `prescription_history` would no longer see real writes.
  /// Same "no realtime push yet" gap as elsewhere; call `refreshPendingPrescriptions()`
  /// to pull again on demand (e.g. pull-to-refresh).
  void _initPrescriptionCloudListener() {
    _prescriptionSub?.cancel();
    refreshPendingPrescriptions();
  }

  Future<void> refreshPendingPrescriptions() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || !_api.isLoggedIn) return;
    try {
      final raw = await _api.listPrescriptions(clinicId);
      _pendingPrescriptions = raw
          .map((item) => Prescription.fromJson(ClinicSystemApiService.prescriptionResponseToJson(item)))
          .where((p) => p.status == 'pending')
          .toList();
      _pendingPrescriptions.sort((a, b) => b.date.compareTo(a.date));
      notifyListeners();
    } catch (e) {
      debugPrint('PharmacyProvider: Error refreshing pending prescriptions: $e');
    }
  }

  /// clinic-system has no realtime push yet — re-fetching via
  /// `syncDrugsRemote`/`syncWithCloudBidirectional` is how the drug catalog
  /// stays current with other devices for now, same documented gap as
  /// patients/prescriptions/queue/laboratory/x-ray.
  void _initCloudListener() {
    _cloudSub?.cancel();
  }

  void _initTransactionCloudListener() {
    _txSub?.cancel();
  }

  /// clinic-system has no realtime push yet — re-fetching via this one-shot call is how the
  /// list stays current with other devices for now, same documented gap as drugs/transactions.
  void _initFormCategoryCloudListener() {
    _formCatSub?.cancel();
    _fetchFormCategoriesFromApi();
  }

  Future<void> _fetchFormCategoriesFromApi() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) return;
    try {
      final raw = await _api.listPharmacyCategories(clinicId: clinicId, type: 'form');
      if (raw.isNotEmpty) {
        _formCategories = raw.map((item) => item['name'] as String).toList();
        for (var name in _formCategories) {
          await _localDb.saveMasterData('pharmacy_categories', {'id': 'form_$name', 'type': 'form', 'name': name}, isSynced: true);
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error fetching form categories: $e');
    }
  }

  void _initDrugCategoryCloudListener() {
    _drugCatSub?.cancel();
    _fetchDrugCategoriesFromApi();
  }

  Future<void> _fetchDrugCategoriesFromApi() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) return;
    try {
      final raw = await _api.listPharmacyCategories(clinicId: clinicId, type: 'drug');
      if (raw.isNotEmpty) {
        _drugCategories = raw.map((item) => item['name'] as String).toList();
        for (var name in _drugCategories) {
          await _localDb.saveMasterData('pharmacy_categories', {'id': 'drug_$name', 'type': 'drug', 'name': name}, isSynced: true);
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error fetching drug categories: $e');
    }
  }

  void _initBoxCloudListener() {
    _boxSub?.cancel();
    _fetchBoxesFromApi();
  }

  Future<void> _fetchBoxesFromApi() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) return;
    try {
      final raw = await _api.listPharmacyBoxes(clinicId);
      if (raw.isNotEmpty) {
        _boxes = raw.map((item) => item['name'] as String).toList();
        for (var name in _boxes) {
          await _localDb.saveMasterData('pharmacy_boxes', {'id': name, 'name': name}, isSynced: true);
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error fetching boxes: $e');
    }
  }

  Future<void> syncDrugsRemote() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) return;

    _isLoading = true;
    notifyListeners();
    try {
      final raw = await _api.listPharmacyDrugs(clinicId);
      if (raw.isNotEmpty) {
        _drugs = raw.map((item) => PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(item))).toList();
        await _saveDrugs();
      }
    } catch (e) {
      debugPrint('Error syncing pharmacy drugs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) {
      debugPrint('PharmacyProvider: Skipping Bidirectional Sync (Clinic not ready)');
      return;
    }

    _isLoading = true;
    notifyListeners();
    try {
      // 1. Pull
      final raw = await _api.listPharmacyDrugs(clinicId);
      final Set<String> serverIds = {};
      for (var item in raw) {
        final serverDrug = PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(item));
        serverIds.add(serverDrug.id);
        final index = _drugs.indexWhere((d) => d.id == serverDrug.id);
        if (index == -1) {
          _drugs.add(serverDrug);
        } else {
          _drugs[index] = serverDrug;
        }
      }
      await _saveDrugs();

      // 2. Push
      for (var d in _drugs) {
        if (!serverIds.contains(d.id)) {
          final drugToSync = d.clinicId.isEmpty ? d.copyWith(clinicId: clinicId) : d;
          try {
            await _api.createPharmacyDrug(clinicId: clinicId, drugJson: drugToSync.toMap());
          } catch (e) {
            debugPrint('PharmacyProvider: push failed for drug ${d.id}: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('PharmacyProvider Sync Error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadDrugs() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      bool tableEmpty = await _localDb.isTableEmpty('pharmacy_drugs', clinicId: clinicId);
      
      if (tableEmpty && clinicId != 'main_clinic') {
        debugPrint('PharmacyProvider: SQLite drugs empty, pre-populating national catalog...');
        final batches = [
          PharmacyData.iraqiNationalCatalogBatch1,
          PharmacyData.iraqiNationalCatalogBatch2,
          PharmacyData.iraqiNationalCatalogBatch3,
          PharmacyData.iraqiNationalCatalogBatch4,
          PharmacyData.iraqiNationalCatalogBatch5,
          PharmacyData.iraqiNationalCatalogBatch6,
        ];

        int count = 0;
        for (var batch in batches) {
          for (var item in batch) {
            final id = item['code'] ?? item['id'] ?? 'drug_gen_${count++}';
            final drug = PharmacyDrug.fromMap({
              ...item,
              'id': id,
              'clinicId': clinicId,
            });
            await _localDb.saveMasterData('pharmacy_drugs', drug.toMap(), isSynced: false);
          }
        }
        debugPrint('PharmacyProvider: Pre-populated $count drugs locally.');
      }

      final localData = await _localDb.getMasterData('pharmacy_drugs', clinicId);
      _drugs = localData.map((e) => PharmacyDrug.fromMap(e)).toList();

      // RESTORE / MERGE: Ensure all national drugs exist in local DB
      final batches = [
        PharmacyData.iraqiNationalCatalogBatch1,
        PharmacyData.iraqiNationalCatalogBatch2,
        PharmacyData.iraqiNationalCatalogBatch3,
        PharmacyData.iraqiNationalCatalogBatch4,
        PharmacyData.iraqiNationalCatalogBatch5,
        PharmacyData.iraqiNationalCatalogBatch6,
      ];

      int restoredCount = 0;
      for (var batch in batches) {
        for (var item in batch) {
          final id = item['code'] ?? item['id'] ?? 'drug_gen_${restoredCount}';
          final index = _drugs.indexWhere((d) => d.id == id);
          
          if (index == -1) {
            final newDrug = PharmacyDrug.fromMap({
              ...item,
              'id': id,
              'clinicId': clinicId,
            });
            _drugs.add(newDrug);
            await _localDb.saveMasterData('pharmacy_drugs', newDrug.toMap(), isSynced: false);
            restoredCount++;
          }
          // Optionally sync metadata for existing drugs if requested, 
          // but for now we prioritize not overwriting prices/stock.
        }
      }
      if (restoredCount > 0) {
        debugPrint('PharmacyProvider: Merged $restoredCount new drugs into catalog.');
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error in _loadDrugs merge: $e');
    }
    notifyListeners();
  }

  Future<void> _saveDrugs() async {
    // Handled by individual saveMasterData calls
  }

  Future<void> _loadTransactions() async {
    final prefs = await SharedPreferences.getInstance();
    final String? txData = prefs.getString('pharmacy_transactions');
    if (txData != null) {
      final List<dynamic> decoded = jsonDecode(txData);
      _transactions = decoded.map((item) => PharmacyTransaction.fromMap(item)).toList();
      _transactions.sort((a, b) => b.date.compareTo(a.date));
    }
    notifyListeners();
  }

  Future<void> _saveTransactions() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_transactions.map((t) => t.toMap()).toList());
    await prefs.setString('pharmacy_transactions', encoded);
  }

  Future<void> _loadFormCategories() async {
    try {
      final db = await _localDb.database;
      final localData = await db.query('pharmacy_categories', where: 'type = ?', whereArgs: ['form']);
      if (localData.isNotEmpty) {
        _formCategories = localData.map((e) => e['name'] as String).toList();
      } else {
        _formCategories = ['Tablet', 'Capsule', 'Syrup', 'Injection', 'Cream', 'Ointment', 'Drops', 'Suspension', 'Other'];
        for (var name in _formCategories) {
          await _localDb.saveMasterData('pharmacy_categories', {'id': 'form_$name', 'type': 'form', 'name': name}, isSynced: false);
        }
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error loading form categories: $e');
    }
    notifyListeners();
  }

  Future<void> _saveFormCategories() async {
    // Handled by individual saveMasterData calls
  }

  Future<void> _loadDrugCategories() async {
    try {
      final db = await _localDb.database;
      final localData = await db.query('pharmacy_categories', where: 'type = ?', whereArgs: ['drug']);
      if (localData.isNotEmpty) {
        _drugCategories = localData.map((e) => e['name'] as String).toList();
      } else {
        _drugCategories = ['Analgesic', 'Antibiotic', 'Antipyretic', 'Antihistamine', 'Other'];
        for (var name in _drugCategories) {
          await _localDb.saveMasterData('pharmacy_categories', {'id': 'drug_$name', 'type': 'drug', 'name': name}, isSynced: false);
        }
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error loading drug categories: $e');
    }
    notifyListeners();
  }

  Future<void> _saveDrugCategories() async {
    // Handled by individual saveMasterData calls
  }

  Future<void> _loadBoxes() async {
    try {
      final localData = await _localDb.getMasterData('pharmacy_boxes', ''); // Boxes don't have clinicId usually
      if (localData.isNotEmpty) {
        _boxes = localData.map((e) => e['name'] as String).toList();
      } else {
        _boxes = ['Box A', 'Box B', 'Shelf 1', 'Shelf 2'];
        for (var name in _boxes) {
          await _localDb.saveMasterData('pharmacy_boxes', {'id': name, 'name': name}, isSynced: false);
        }
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error loading boxes: $e');
    }
    notifyListeners();
  }

  Future<void> _saveBoxes() async {
    // Handled by individual saveMasterData calls
  }

  void _initSupplierCloudListener() {
    _supplierSub?.cancel();
    _fetchSuppliersFromApi();
  }

  Future<void> _fetchSuppliersFromApi() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) return;
    try {
      final raw = await _api.listPharmacySuppliers(clinicId);
      if (raw.isNotEmpty) {
        final cloudSuppliers = raw.map((item) => PharmacySupplier.fromMap(ClinicSystemApiService.pharmacySupplierResponseToJson(item))).toList();
        _suppliers = cloudSuppliers;

        // Save to SQLite
        for (var s in cloudSuppliers) {
          await _localDb.saveMasterData('pharmacy_suppliers', s.toMap(), isSynced: true);
        }

        // Reconciliation
        await _localDb.reconcileMasterData('pharmacy_suppliers', clinicId, cloudSuppliers.map((e) => e.id).toList());

        notifyListeners();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error fetching suppliers: $e');
    }
  }

  Future<void> _loadSuppliers() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final localData = await _localDb.getMasterData('pharmacy_suppliers', clinicId);
      if (localData.isNotEmpty) {
        _suppliers = localData.map((e) => PharmacySupplier.fromMap(e)).toList();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: Error loading suppliers: $e');
    }
    notifyListeners();
  }

  Future<void> _saveSuppliers() async {
    // Handled by individual saveMasterData calls
  }

  Future<void> addSupplier(PharmacySupplier supplier) async {
    _suppliers.add(supplier);
    _suppliers.sort((a, b) => a.name.compareTo(b.name));
    notifyListeners(); // Optimistic update

    await _saveSuppliers();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.createPharmacySupplier(clinicId: clinicId, supplierJson: supplier.toMap());
    } catch (e) {
      debugPrint('Error syncing supplier: $e');
    }
  }

  Future<void> updateSupplier(PharmacySupplier supplier) async {
    final index = _suppliers.indexWhere((s) => s.id == supplier.id);
    if (index != -1) {
      _suppliers[index] = supplier;
      _suppliers.sort((a, b) => a.name.compareTo(b.name));
      notifyListeners(); // Optimistic update

      await _saveSuppliers();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updatePharmacySupplier(clinicId: clinicId, supplierId: supplier.id, supplierJson: supplier.toMap());
      } catch (e) {
        debugPrint('Error syncing supplier update: $e');
      }
    }
  }

  Future<void> deleteSupplier(String id) async {
    _suppliers.removeWhere((s) => s.id == id);
    notifyListeners(); // Optimistic update

    await _saveSuppliers();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deletePharmacySupplier(clinicId: clinicId, supplierId: id);
    } catch (e) {
      debugPrint('Error syncing supplier deletion: $e');
    }
  }

  Future<void> addFormCategory(String name) async {
    if (!_formCategories.contains(name)) {
      _formCategories.add(name);
      await _saveFormCategories();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.createPharmacyCategory(clinicId: clinicId, type: 'form', name: name);
      } catch (e) {
        debugPrint('PharmacyProvider: create form category failed for $name: $e');
      }
      notifyListeners();
    }
  }

  Future<void> addDrugCategory(String name) async {
    if (!_drugCategories.contains(name)) {
      _drugCategories.add(name);
      await _saveDrugCategories();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.createPharmacyCategory(clinicId: clinicId, type: 'drug', name: name);
      } catch (e) {
        debugPrint('PharmacyProvider: create drug category failed for $name: $e');
      }
      notifyListeners();
    }
  }

  Future<void> addBox(String name) async {
    if (!_boxes.contains(name)) {
      _boxes.add(name);
      await _saveBoxes();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.createPharmacyBox(clinicId: clinicId, name: name);
      } catch (e) {
        debugPrint('PharmacyProvider: create box failed for $name: $e');
      }
      notifyListeners();
    }
  }

  Future<void> deleteFormCategory(String name) async {
    _formCategories.remove(name);
    await _saveFormCategories();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deletePharmacyCategory(clinicId: clinicId, type: 'form', name: name);
    } catch (e) {
      debugPrint('PharmacyProvider: delete form category failed for $name: $e');
    }
    notifyListeners();
  }

  Future<void> deleteDrugCategory(String name) async {
    _drugCategories.remove(name);
    await _saveDrugCategories();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deletePharmacyCategory(clinicId: clinicId, type: 'drug', name: name);
    } catch (e) {
      debugPrint('PharmacyProvider: delete drug category failed for $name: $e');
    }
    notifyListeners();
  }

  Future<void> deleteBox(String name) async {
    _boxes.remove(name);
    await _saveBoxes();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deletePharmacyBox(clinicId: clinicId, name: name);
    } catch (e) {
      debugPrint('PharmacyProvider: delete box failed for $name: $e');
    }
    notifyListeners();
  }

  Future<void> updateFormCategory(String oldName, String newName) async {
    final index = _formCategories.indexOf(oldName);
    if (index != -1) {
      _formCategories[index] = newName;
      await _saveFormCategories();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.renamePharmacyCategory(clinicId: clinicId, type: 'form', oldName: oldName, newName: newName);
      } catch (e) {
        debugPrint('PharmacyProvider: rename form category failed for $oldName: $e');
      }

      // Update drugs using this category
      for (int i = 0; i < _drugs.length; i++) {
        if (_drugs[i].formCategory == oldName) {
          _drugs[i] = _drugs[i].copyWith(formCategory: newName);
          try {
            await _api.updatePharmacyDrug(clinicId: clinicId, drugId: _drugs[i].id, drugJson: _drugs[i].toMap());
          } catch (e) {
            debugPrint('PharmacyProvider: form category cascade failed for ${_drugs[i].id}: $e');
          }
        }
      }
      await _saveDrugs();
      notifyListeners();
    }
  }

  Future<void> updateDrugCategory(String oldName, String newName) async {
    final index = _drugCategories.indexOf(oldName);
    if (index != -1) {
      _drugCategories[index] = newName;
      await _saveDrugCategories();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.renamePharmacyCategory(clinicId: clinicId, type: 'drug', oldName: oldName, newName: newName);
      } catch (e) {
        debugPrint('PharmacyProvider: rename drug category failed for $oldName: $e');
      }

      // Update drugs using this category
      for (int i = 0; i < _drugs.length; i++) {
        if (_drugs[i].category == oldName) {
          _drugs[i] = _drugs[i].copyWith(category: newName);
          try {
            await _api.updatePharmacyDrug(clinicId: clinicId, drugId: _drugs[i].id, drugJson: _drugs[i].toMap());
          } catch (e) {
            debugPrint('PharmacyProvider: drug category cascade failed for ${_drugs[i].id}: $e');
          }
        }
      }
      await _saveDrugs();
      notifyListeners();
    }
  }

  Future<void> updateBox(String oldName, String newName) async {
    final index = _boxes.indexOf(oldName);
    if (index != -1) {
      _boxes[index] = newName;
      await _saveBoxes();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.renamePharmacyBox(clinicId: clinicId, oldName: oldName, newName: newName);
      } catch (e) {
        debugPrint('PharmacyProvider: rename box failed for $oldName: $e');
      }

      // Update drugs using this box
      for (int i = 0; i < _drugs.length; i++) {
        if (_drugs[i].box == oldName) {
          _drugs[i] = _drugs[i].copyWith(box: newName);
          try {
            await _api.updatePharmacyDrug(clinicId: clinicId, drugId: _drugs[i].id, drugJson: _drugs[i].toMap());
          } catch (e) {
            debugPrint('PharmacyProvider: box cascade failed for ${_drugs[i].id}: $e');
          }
        }
      }
      await _saveDrugs();
      notifyListeners();
    }
  }

  Future<void> addDrug(PharmacyDrug drug) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final drugWithClinic = drug.copyWith(clinicId: clinicId);
    _drugs.add(drugWithClinic);
    await _saveDrugs();
    try {
      await _api.createPharmacyDrug(clinicId: clinicId, drugJson: drugWithClinic.toMap());
    } catch (e) {
      debugPrint('PharmacyProvider: create drug failed for ${drug.id}: $e');
    }
    notifyListeners();
  }

  Future<void> updateDrug(PharmacyDrug updatedDrug) async {
    final index = _drugs.indexWhere((d) => d.id == updatedDrug.id);
    if (index != -1) {
      _drugs[index] = updatedDrug;
      await _saveDrugs();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updatePharmacyDrug(clinicId: clinicId, drugId: updatedDrug.id, drugJson: updatedDrug.toMap());
      } catch (e) {
        debugPrint('PharmacyProvider: update drug failed for ${updatedDrug.id}: $e');
      }
      notifyListeners();
    }
  }

  /// Uploads [file] as [drugId]'s photo and stores the server's returned URL on the local
  /// drug — mirrors `PatientProvider._uploadToServer`. Silently no-ops (keeping whatever
  /// `imagePath` the drug already had) on failure — offline, no clinic yet, etc.
  Future<void> uploadDrugImage(String drugId, File file) async {
    final clinicId = _currentUser?.clinicId;
    // 'main_clinic' is clinic-system's real, working clinic id for this on-prem deployment —
    // not the legacy Firebase placeholder it looks like — so it must not be excluded here.
    if (clinicId == null) return;
    try {
      final response = await _api.uploadPharmacyDrugImage(clinicId: clinicId, drugId: drugId, file: file);
      final updated = PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(response));
      final index = _drugs.indexWhere((d) => d.id == drugId);
      if (index != -1) {
        _drugs[index] = updated;
        await _saveDrugs();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: image upload failed for drug $drugId: $e');
    }
  }

  Future<void> deleteDrugImage(String drugId) async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null) return;
    try {
      await _api.deletePharmacyDrugImage(clinicId: clinicId, drugId: drugId);
      final index = _drugs.indexWhere((d) => d.id == drugId);
      if (index != -1) {
        _drugs[index] = _drugs[index].copyWith(imagePath: null);
        await _saveDrugs();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('PharmacyProvider: image delete failed for drug $drugId: $e');
    }
  }

  Future<void> deleteDrug(String id) async {
    _drugs.removeWhere((d) => d.id == id);
    await _saveDrugs();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deletePharmacyDrug(clinicId: clinicId, drugId: id);
    } catch (e) {
      debugPrint('PharmacyProvider: delete drug failed for $id: $e');
    }
    notifyListeners();
  }

  Future<void> importNationalDrugs(List<Map<String, dynamic>> drugJson) async {
    _isLoading = true;
    notifyListeners();
    
    try {
      for (var data in drugJson) {
        final String code = data['code'] ?? '';
        final String name = data['name'] ?? '';
        final String type = data['type'] ?? 'Other';
        final String form = data['form'] ?? 'Other';
        final String strength = data['strength'] ?? '';
        final String usageAr = data['usage_ar'] ?? '';
        
        // Check if drug with this code already exists
        final existingIndex = _drugs.indexWhere((d) => d.code == code && code.isNotEmpty);
        
        PharmacyDrug drug;
        if (existingIndex != -1) {
          // Update existing
          drug = _drugs[existingIndex].copyWith(
            name: name,
            category: type,
            formCategory: form,
            strength: strength,
            usageAr: usageAr,
          );
          _drugs[existingIndex] = drug;
        } else {
          // Add new
          drug = PharmacyDrug(
            id: DateTime.now().millisecondsSinceEpoch.toString() + code,
            name: name,
            category: type,
            formCategory: form,
            quantity: 0,
            code: code,
            strength: strength,
            usageAr: usageAr,
          );
          _drugs.add(drug);
        }

        // Auto-add categories if they don't exist
        if (!_drugCategories.contains(type)) {
          _drugCategories.add(type);
          await addDrugCategory(type);
        }
        if (!_formCategories.contains(form)) {
          _formCategories.add(form);
          await addFormCategory(form);
        }

        // Sync to clinic-system
        final clinicId = _currentUser?.clinicId ?? 'main_clinic';
        final drugWithClinic = drug.copyWith(clinicId: clinicId);
        try {
          if (existingIndex != -1) {
            await _api.updatePharmacyDrug(clinicId: clinicId, drugId: drug.id, drugJson: drugWithClinic.toMap());
          } else {
            await _api.createPharmacyDrug(clinicId: clinicId, drugJson: drugWithClinic.toMap());
          }
        } catch (e) {
          debugPrint('PharmacyProvider: import sync failed for ${drug.id}: $e');
        }
      }
      
      await _saveDrugs();
    } catch (e) {
      debugPrint('Error importing national drugs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> processSale(PharmacyTransaction tx) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final txWithClinic = tx.copyWith(clinicId: clinicId);
    _transactions.insert(0, txWithClinic);
    await _saveTransactions();
    try {
      await _api.createPharmacyTransaction(clinicId: clinicId, transactionJson: txWithClinic.toMap());
    } catch (e) {
      debugPrint('PharmacyProvider: create transaction failed for ${tx.id}: $e');
    }

    // Update stock levels
    for (var item in tx.items) {
      final index = _drugs.indexWhere((d) => d.id == item.drugId);
      if (index != -1) {
        final drug = _drugs[index];
        final newQuantity = drug.quantity - item.quantity;
        final updatedDrug = drug.copyWith(quantity: newQuantity > 0 ? newQuantity : 0);
        _drugs[index] = updatedDrug;
        try {
          await _api.updatePharmacyDrug(clinicId: clinicId, drugId: updatedDrug.id, drugJson: updatedDrug.toMap());
        } catch (e) {
          debugPrint('PharmacyProvider: stock update failed for ${updatedDrug.id}: $e');
        }
      }
    }
    await _saveDrugs();
    notifyListeners();
  }

  Future<void> recordSale(List<dynamic> cartItems, {String? customerName}) async {
    final transactionItems = cartItems.map((item) {
      if (item is TransactionItem) return item;
      final cartItem = item as PharmacyCartItem;
      return TransactionItem(
        drugId: cartItem.drugId,
        drugName: cartItem.drugName,
        quantity: cartItem.quantity,
        pricePerUnit: cartItem.pricePerUnit,
        subtotal: cartItem.subtotal,
      );
    }).toList();

    await processSale(PharmacyTransaction(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      date: DateTime.now(),
      type: TransactionType.sale,
      items: transactionItems,
      totalAmount: transactionItems.fold(0.0, (sum, item) => sum + item.subtotal),
      customerName: customerName ?? currentSession.patientName,
    ));
    
    // We don't have access to CostProvider here directly without passing it.
    // It's better to handle this in the UI (PharmacyScreen) where both are available.
    
    // Update stock is already handled by processSale
  }

  double get totalIncome => _transactions
      .where((t) => t.type == TransactionType.sale)
      .fold(0, (sum, t) => sum + t.totalAmount);

  double get totalExpenses => _transactions
      .where((t) => t.type == TransactionType.purchase)
      .fold(0, (sum, t) => sum + t.totalAmount);

  void createSession({String? patientName, Prescription? prescription}) {
    final newSession = CartSession(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientName: patientName ?? 'Walk-in Patient',
      cart: [],
      originalPrescription: prescription,
    );
    _activeSessions.add(newSession);
    _currentSessionIndex = _activeSessions.length - 1;
    notifyListeners();
  }

  void switchSession(int index) {
    if (index >= 0 && index < _activeSessions.length) {
      _currentSessionIndex = index;
      notifyListeners();
    }
  }

  void removeSession(int index) {
    if (_activeSessions.length > 1) {
      _activeSessions.removeAt(index);
      if (_currentSessionIndex >= _activeSessions.length) {
        _currentSessionIndex = _activeSessions.length - 1;
      }
      notifyListeners();
    } else {
      _activeSessions[0] = CartSession(id: 'default', cart: []);
      _currentSessionIndex = 0;
      notifyListeners();
    }
  }

  void updateCurrentSessionCart(List<TransactionItem> cart) {
    _activeSessions[_currentSessionIndex] = currentSession.copyWith(cart: cart);
    notifyListeners();
  }

  // Deprecated - using sessions now
  Prescription? get currentProcessingPrescription => currentSession.originalPrescription;
  
  void startProcessingPrescription(Prescription p) {
    createSession(patientName: p.patientName, prescription: p);
  }

  void clearProcessingPrescription() {
    removeSession(_currentSessionIndex);
  }

  Future<void> restoreDefaults() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('PharmacyProvider: Restoring default Drug Catalog (6 Batches)...');
      final batches = [
        PharmacyData.iraqiNationalCatalogBatch1,
        PharmacyData.iraqiNationalCatalogBatch2,
        PharmacyData.iraqiNationalCatalogBatch3,
        PharmacyData.iraqiNationalCatalogBatch4,
        PharmacyData.iraqiNationalCatalogBatch5,
        PharmacyData.iraqiNationalCatalogBatch6,
      ];

      int count = 0;
      for (var batch in batches) {
        for (var item in batch) {
          final id = item['code'] ?? item['id'] ?? 'drug_${count++}';
          final drug = PharmacyDrug.fromMap({
            ...item,
            'id': id,
            'clinicId': clinicId,
          });
          try {
            await _api.createPharmacyDrug(clinicId: clinicId, drugJson: drug.toMap());
          } catch (e) {
            debugPrint('PharmacyProvider: restore drug failed for ${drug.id}: $e');
          }
          count++;
        }
      }
      debugPrint('PharmacyProvider: Restored $count drugs to cloud.');
    } catch (e) {
      debugPrint('PharmacyProvider: Error restoring drugs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _cloudSub?.cancel();
    _txSub?.cancel();
    _prescriptionSub?.cancel();
    _boxSub?.cancel();
    _supplierSub?.cancel();
    super.dispose();
  }
}
