import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/pharmacy_drug.dart';
import '../models/pharmacy_supplier.dart';
import '../models/pharmacy_transaction.dart';
import '../models/pharmacy_cart_item.dart';
import '../models/prescription.dart';
import '../models/cart_session.dart';
import '../services/firebase_sync_service.dart';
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
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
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

  void _initPrescriptionCloudListener() {
    _prescriptionSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('PharmacyProvider: Skipping prescription listener (No Auth/Clinic)');
      return;
    }
    _prescriptionSub = _firebaseSync.getCollectionStream(
      'prescription_history',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        _pendingPrescriptions = data
            .map((item) => Prescription.fromJson(item))
            .where((p) => p.status == 'pending')
            .toList();
        _pendingPrescriptions.sort((a, b) => b.date.compareTo(a.date));
        notifyListeners();
      } else {
        _pendingPrescriptions = [];
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Prescription stream error: $e'));
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) return;
    _cloudSub = _firebaseSync.getCollectionStream(
      'pharmacy',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<PharmacyDrug> cloudDrugs = data.map((item) => PharmacyDrug.fromMap(item)).toList();
        _drugs = cloudDrugs;
        
        // Save to SQLite
        for (var d in cloudDrugs) {
          _localDb.saveMasterData('pharmacy_drugs', d.toMap(), isSynced: true);
        }
        
        // Reconciliation
        _localDb.reconcileMasterData('pharmacy_drugs', clinicId, cloudDrugs.map((e) => e.id).toList());
        
        notifyListeners();
      } else {
        if (_drugs.isEmpty) {
          restoreDefaults();
        }
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Drugs stream error: $e'));
  }

  void _initTransactionCloudListener() {
    _txSub?.cancel();
    if (FirebaseAuth.instance.currentUser == null) return;
    _txSub = _firebaseSync.getCollectionStream(
      'pharmacy_transactions',
      clinicId: _currentUser?.clinicId ?? 'main_clinic'
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<PharmacyTransaction> cloudTxs = data.map((item) => PharmacyTransaction.fromMap(item)).toList();
        for (var tx in cloudTxs) {
          final index = _transactions.indexWhere((t) => t.id == tx.id);
          if (index == -1) {
            _transactions.insert(0, tx);
          } else {
            _transactions[index] = tx;
          }
        }
        _transactions.sort((a, b) => b.date.compareTo(a.date));
        _saveTransactions();
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Transaction stream error: $e'));
  }

  void _initFormCategoryCloudListener() {
    _formCatSub?.cancel();
    if (FirebaseAuth.instance.currentUser == null) return;
    _formCatSub = _firebaseSync.getCollectionStream('pharmacy_categories').listen((data) {
      if (data.isNotEmpty) {
        final List<String> cloudCats = data.map((item) => item['name'] as String).toList();
        _formCategories = cloudCats;
        
        // Save to SQLite
        for (var name in cloudCats) {
          _localDb.saveMasterData('pharmacy_categories', {'id': 'form_$name', 'type': 'form', 'name': name}, isSynced: true);
        }
        
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Form Category stream error: $e'));
  }

  void _initDrugCategoryCloudListener() {
    _drugCatSub?.cancel();
    if (FirebaseAuth.instance.currentUser == null) return;
    _drugCatSub = _firebaseSync.getCollectionStream('pharmacy_drug_categories').listen((data) {
      if (data.isNotEmpty) {
        final List<String> cloudCats = data.map((item) => item['name'] as String).toList();
        _drugCategories = cloudCats;
        
        // Save to SQLite
        for (var name in cloudCats) {
          _localDb.saveMasterData('pharmacy_categories', {'id': 'drug_$name', 'type': 'drug', 'name': name}, isSynced: true);
        }
        
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Drug Category stream error: $e'));
  }

  void _initBoxCloudListener() {
    _boxSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) return;
    _boxSub = _firebaseSync.getCollectionStream('pharmacy_boxes', clinicId: clinicId).listen((data) {
      if (data.isNotEmpty) {
        final List<String> cloudBoxes = data.map((item) => item['name'] as String).toList();
        _boxes = cloudBoxes;
        
        // Save to SQLite
        for (var name in cloudBoxes) {
          _localDb.saveMasterData('pharmacy_boxes', {'id': name, 'name': name}, isSynced: true);
        }
        
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Box stream error: $e'));
  }

  Future<void> syncDrugsRemote() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;
    
    _isLoading = true;
    notifyListeners();
    try {
      final data = await _firebaseSync.fetchCollection(
        'pharmacy',
        clinicId: clinicId
      );
      if (data != null && data.isNotEmpty) {
        _drugs = data.map((item) => PharmacyDrug.fromMap(item)).toList();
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
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('PharmacyProvider: Skipping Bidirectional Sync (Clinic not ready)');
      return;
    }

    _isLoading = true;
    notifyListeners();
    try {
      // 1. Pull
      final cloudData = await _firebaseSync.fetchCollection('pharmacy', clinicId: clinicId);
      final Set<String> cloudIds = {};
      if (cloudData != null) {
        for (var item in cloudData) {
          final cloudDrug = PharmacyDrug.fromMap(item);
          cloudIds.add(cloudDrug.id);
          final index = _drugs.indexWhere((d) => d.id == cloudDrug.id);
          if (index == -1) {
            _drugs.add(cloudDrug);
          } else {
            _drugs[index] = cloudDrug;
          }
        }
        await _saveDrugs();
      }

      // 2. Push
      for (var d in _drugs) {
        if (!cloudIds.contains(d.id)) {
          final drugToSync = d.clinicId.isEmpty ? d.copyWith(clinicId: clinicId) : d;
          await _firebaseSync.syncData('pharmacy', d.id, drugToSync.toMap());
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
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) return;
    _supplierSub = _firebaseSync.getCollectionStream(
      'pharmacy_suppliers',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        final List<PharmacySupplier> cloudSuppliers = data.map((item) => PharmacySupplier.fromMap(item)).toList();
        _suppliers = cloudSuppliers;
        
        // Save to SQLite
        for (var s in cloudSuppliers) {
          _localDb.saveMasterData('pharmacy_suppliers', s.toMap(), isSynced: true);
        }
        
        // Reconciliation
        _localDb.reconcileMasterData('pharmacy_suppliers', clinicId, cloudSuppliers.map((e) => e.id).toList());
        
        notifyListeners();
      }
    }, onError: (e) => debugPrint('PharmacyProvider: Supplier stream error: $e'));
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
    // Suppliers are shared/global for now, but we can isolate them by adding clinicId to model if needed.
    _suppliers.add(supplier);
    _suppliers.sort((a, b) => a.name.compareTo(b.name));
    notifyListeners(); // Optimistic update
    
    await _saveSuppliers();
    try {
      await _firebaseSync.syncData('pharmacy_suppliers', supplier.id, supplier.toMap());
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
      try {
        await _firebaseSync.syncData('pharmacy_suppliers', supplier.id, supplier.toMap());
      } catch (e) {
        debugPrint('Error syncing supplier update: $e');
      }
    }
  }

  Future<void> deleteSupplier(String id) async {
    _suppliers.removeWhere((s) => s.id == id);
    notifyListeners(); // Optimistic update
    
    await _saveSuppliers();
    try {
      await _firebaseSync.deleteData('pharmacy_suppliers', id);
    } catch (e) {
      debugPrint('Error syncing supplier deletion: $e');
    }
  }

  Future<void> addFormCategory(String name) async {
    if (!_formCategories.contains(name)) {
      _formCategories.add(name);
      await _saveFormCategories();
      await _firebaseSync.syncData('pharmacy_categories', name, {'name': name});
      notifyListeners();
    }
  }

  Future<void> addDrugCategory(String name) async {
    if (!_drugCategories.contains(name)) {
      _drugCategories.add(name);
      await _saveDrugCategories();
      await _firebaseSync.syncData('pharmacy_drug_categories', name, {'name': name});
      notifyListeners();
    }
  }

  Future<void> addBox(String name) async {
    if (!_boxes.contains(name)) {
      _boxes.add(name);
      await _saveBoxes();
      await _firebaseSync.syncData('pharmacy_boxes', name, {'name': name});
      notifyListeners();
    }
  }

  Future<void> deleteFormCategory(String name) async {
    _formCategories.remove(name);
    await _saveFormCategories();
    await _firebaseSync.deleteData('pharmacy_categories', name);
    notifyListeners();
  }

  Future<void> deleteDrugCategory(String name) async {
    _drugCategories.remove(name);
    await _saveDrugCategories();
    await _firebaseSync.deleteData('pharmacy_drug_categories', name);
    notifyListeners();
  }

  Future<void> deleteBox(String name) async {
    _boxes.remove(name);
    await _saveBoxes();
    await _firebaseSync.deleteData('pharmacy_boxes', name);
    notifyListeners();
  }

  Future<void> updateFormCategory(String oldName, String newName) async {
    final index = _formCategories.indexOf(oldName);
    if (index != -1) {
      _formCategories[index] = newName;
      await _saveFormCategories();
      await _firebaseSync.deleteData('pharmacy_categories', oldName);
      await _firebaseSync.syncData('pharmacy_categories', newName, {'name': newName});
      
      // Update drugs using this category
      for (int i = 0; i < _drugs.length; i++) {
        if (_drugs[i].formCategory == oldName) {
          _drugs[i] = _drugs[i].copyWith(formCategory: newName);
          await _firebaseSync.syncData('pharmacy', _drugs[i].id, _drugs[i].toMap());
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
      await _firebaseSync.deleteData('pharmacy_drug_categories', oldName);
      await _firebaseSync.syncData('pharmacy_drug_categories', newName, {'name': newName});
      
      // Update drugs using this category
      for (int i = 0; i < _drugs.length; i++) {
        if (_drugs[i].category == oldName) {
          _drugs[i] = _drugs[i].copyWith(category: newName);
          await _firebaseSync.syncData('pharmacy', _drugs[i].id, _drugs[i].toMap());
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
      await _firebaseSync.deleteData('pharmacy_boxes', oldName);
      await _firebaseSync.syncData('pharmacy_boxes', newName, {'name': newName});
      
      // Update drugs using this box
      for (int i = 0; i < _drugs.length; i++) {
        if (_drugs[i].box == oldName) {
          _drugs[i] = _drugs[i].copyWith(box: newName);
          await _firebaseSync.syncData('pharmacy', _drugs[i].id, _drugs[i].toMap());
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
    await _firebaseSync.syncData('pharmacy', drug.id, drugWithClinic.toMap());
    notifyListeners();
  }

  Future<void> updateDrug(PharmacyDrug updatedDrug) async {
    final index = _drugs.indexWhere((d) => d.id == updatedDrug.id);
    if (index != -1) {
      _drugs[index] = updatedDrug;
      await _saveDrugs();
      await _firebaseSync.syncData('pharmacy', updatedDrug.id, updatedDrug.toMap());
      notifyListeners();
    }
  }

  Future<void> deleteDrug(String id) async {
    _drugs.removeWhere((d) => d.id == id);
    await _saveDrugs();
    await _firebaseSync.deleteData('pharmacy', id);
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

        // Sync to Firebase
        final clinicId = _currentUser?.clinicId ?? 'main_clinic';
        final drugWithClinic = drug.copyWith(clinicId: clinicId);
        await _firebaseSync.syncData('pharmacy', drug.id, drugWithClinic.toMap());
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
    await _firebaseSync.syncData('pharmacy_transactions', tx.id, txWithClinic.toMap());

    // Update stock levels
    for (var item in tx.items) {
      final index = _drugs.indexWhere((d) => d.id == item.drugId);
      if (index != -1) {
        final drug = _drugs[index];
        final newQuantity = drug.quantity - item.quantity;
        final updatedDrug = drug.copyWith(quantity: newQuantity > 0 ? newQuantity : 0);
        _drugs[index] = updatedDrug;
        await _firebaseSync.syncData('pharmacy', updatedDrug.id, updatedDrug.toMap());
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
          await _firebaseSync.syncData('pharmacy', drug.id, drug.toMap());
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
