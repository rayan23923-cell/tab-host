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
import '../services/connection_monitor.dart';
import '../data/pharmacy_data.dart';
import '../services/local_db_service.dart';
import '../models/clinic_user.dart';
import '../models/pharmacy_batch.dart';
import '../models/pharmacy_customer.dart';
import '../models/pharmacy_accounts.dart';
import 'package:uuid/uuid.dart';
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
         // 'main_clinic' is the on-prem server's real clinic id, so it syncs like any other.
         _initCloudListeners();
         syncDrugsRemote();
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

  /// Items sold that are not in the catalog, grouped by name, most sold first. Names that have
  /// since been added to the catalog are left out.
  List<AdHocSoldItem> get adHocSoldItems {
    String norm(String s) => s.trim().toLowerCase();
    final inCatalog = _drugs.map((d) => norm(d.name)).toSet();
    final byName = <String, AdHocSoldItem>{};
    final sales = _transactions.where((t) => t.type == TransactionType.sale).toList()..sort((a, b) => a.date.compareTo(b.date));
    for (final t in sales) {
      for (final i in t.items.where((i) => i.isAdHoc)) {
        final k = norm(i.drugName);
        if (k.isEmpty || inCatalog.contains(k)) continue;
        final prev = byName[k];
        byName[k] = AdHocSoldItem(
          name: i.drugName.trim(),
          itemType: i.itemType ?? prev?.itemType ?? 'other',
          timesSold: (prev?.timesSold ?? 0) + 1,
          quantity: (prev?.quantity ?? 0) + i.quantity,
          total: (prev?.total ?? 0) + i.subtotal,
          lastPrice: i.pricePerUnit,
          lastCost: i.unitCost ?? prev?.lastCost,
          barcode: i.barcode ?? prev?.barcode,
          lastSold: t.date,
        );
      }
    }
    return byName.values.toList()..sort((a, b) => b.timesSold != a.timesSold ? b.timesSold - a.timesSold : b.lastSold.compareTo(a.lastSold));
  }

  /// The last sale of a not-in-catalog item with this name (or barcode), to suggest its price.
  AdHocSoldItem? findAdHocSold({String? name, String? barcode}) {
    final n = name?.trim().toLowerCase();
    final b = barcode?.trim();
    for (final item in adHocSoldItems) {
      if (b != null && b.isNotEmpty && item.barcode == b) return item;
      if (n != null && n.isNotEmpty && item.name.toLowerCase() == n) return item;
    }
    return null;
  }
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
    _loadPosSettings();
    _ensureOutboxLoaded().then((_) => notifyListeners());
    // Retry anything sold or received while offline once a minute.
    _outboxTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_outbox.isNotEmpty) flushOutbox();
    });
    // The moment the server is reachable again: send what was queued, then refresh.
    _reconnectSub = ConnectionMonitor.instance.onReconnected.listen((_) async {
      await flushOutbox();
      if (_currentUser != null) {
        unawaited(syncDrugsRemote().catchError((_) {}));
        unawaited(fetchCustomers().then((_) {}, onError: (_) {}));
        unawaited(refreshLists().catchError((_) => <void>[]));
      }
    });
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
    if (clinicId == null || !await _api.ensureSession()) return;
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
    if (clinicId == null || !await _api.ensureSession()) return;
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
    if (clinicId == null || !await _api.ensureSession()) return;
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
    if (clinicId == null || !await _api.ensureSession()) return;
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
    if (clinicId == null || !await _api.ensureSession()) return;

    _isLoading = true;
    notifyListeners();
    try {
      // Send anything sold or received offline first, so the totals pulled next include it.
      await flushOutbox();
      final raw = await _api.listPharmacyDrugs(clinicId);
      final server = raw.map((item) => PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(item))).toList();
      final serverIds = server.map((d) => d.id).toSet();
      // Keep catalog entries that only exist on this device; the server's copy wins otherwise.
      _drugs = [...server, ..._drugs.where((d) => !serverIds.contains(d.id))];
      for (final d in server) {
        await _localDb.saveMasterData('pharmacy_drugs', d.toMap(), isSynced: true);
      }
      await refreshTransactions();
    } catch (e) {
      debugPrint('Error syncing pharmacy drugs: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || !await _api.ensureSession()) {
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
      final localData = await _localDb.getPharmacyCategoryNames('form');
      if (localData.isNotEmpty) {
        _formCategories = localData;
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
      final localData = await _localDb.getPharmacyCategoryNames('drug');
      if (localData.isNotEmpty) {
        _drugCategories = localData;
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

  /// Re-reads suppliers, categories, forms and boxes from the server. The web version keeps
  /// no local copy between visits, so its list screens call this when they open.
  Future<void> refreshLists() => Future.wait([
        _fetchSuppliersFromApi(),
        _fetchDrugCategoriesFromApi(),
        _fetchFormCategoriesFromApi(),
        _fetchBoxesFromApi(),
      ]);

  void _initSupplierCloudListener() {
    _supplierSub?.cancel();
    _fetchSuppliersFromApi();
  }

  Future<void> _fetchSuppliersFromApi() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || !await _api.ensureSession()) return;
    try {
      final raw = await _api.listPharmacySuppliers(clinicId);
      final fromServer = raw.map((item) => PharmacySupplier.fromMap(ClinicSystemApiService.pharmacySupplierResponseToJson(item))).toList();
      final again = await _pushUnsyncedSuppliers(fromServer) ? await _api.listPharmacySuppliers(clinicId) : raw;
      if (again.isNotEmpty || _pendingSuppliers.isNotEmpty) {
        // Changes still waiting to be sent win over the server's older copy.
        final cloudSuppliers = {
          for (final item in again) item['id'] as String: PharmacySupplier.fromMap(ClinicSystemApiService.pharmacySupplierResponseToJson(item)),
          ..._pendingSuppliers,
        }.values.toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _suppliers = cloudSuppliers;

        // Save to SQLite
        for (var s in cloudSuppliers) {
          await _localDb.saveMasterData('pharmacy_suppliers', {...s.toMap(), 'clinicId': clinicId}, isSynced: !_pendingSuppliers.containsKey(s.id));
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

  /// Adds a supplier: on the server first, so a rejected one is reported instead of vanishing
  /// on the next sync; kept on this device (and sent later) when there is no connection.
  Future<PharmacySupplier> addSupplier(PharmacySupplier supplier) async {
    final clinicId = _clinicIdOrDefault;
    var saved = supplier;
    var synced = false;
    if (await _serverReady()) {
      try {
        final raw = await _api.createPharmacySupplier(clinicId: clinicId, supplierJson: supplier.toMap());
        saved = PharmacySupplier.fromMap(ClinicSystemApiService.pharmacySupplierResponseToJson(raw));
        synced = true;
      } catch (e) {
        if (!_isOffline(e)) rethrow;
      }
    }
    _suppliers.removeWhere((s) => s.id == saved.id);
    _suppliers.add(saved);
    _suppliers.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _localDb.saveMasterData('pharmacy_suppliers', {...saved.toMap(), 'clinicId': clinicId}, isSynced: synced);
    await _setSupplierPending(saved.id, synced ? null : saved);
    notifyListeners();
    return saved;
  }

  /// Saves changes to a supplier: on the server first, or kept on this device and sent on the
  /// next refresh when there is no connection (see [isSupplierPending]).
  Future<void> updateSupplier(PharmacySupplier supplier) async {
    final clinicId = _clinicIdOrDefault;
    var synced = false;
    if (await _serverReady()) {
      try {
        await _api.updatePharmacySupplier(clinicId: clinicId, supplierId: supplier.id, supplierJson: supplier.toMap());
        synced = true;
      } on ClinicSystemApiException catch (e) {
        // Made offline earlier and never reached the server: create it now.
        if (e.statusCode == 404) {
          await _api.createPharmacySupplier(clinicId: clinicId, supplierJson: supplier.toMap());
          synced = true;
        } else if (!_isOffline(e)) {
          rethrow;
        }
      } catch (e) {
        if (!_isOffline(e)) rethrow;
      }
    }
    final index = _suppliers.indexWhere((s) => s.id == supplier.id);
    if (index == -1) {
      _suppliers.add(supplier);
    } else {
      _suppliers[index] = supplier;
    }
    _suppliers.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _localDb.saveMasterData('pharmacy_suppliers', {...supplier.toMap(), 'clinicId': clinicId}, isSynced: synced);
    await _setSupplierPending(supplier.id, synced ? null : supplier);
    // The accounts list shows the name and phone too.
    final account = _supplierAccounts.indexWhere((a) => a.supplierId == supplier.id);
    if (account != -1) _supplierAccounts[account] = _supplierAccounts[account].withDetails(name: supplier.name, phone: supplier.contactNumber);
    notifyListeners();
  }

  Future<void> deleteSupplier(String id) async {
    final clinicId = _clinicIdOrDefault;
    if (await _serverReady()) {
      try {
        await _api.deletePharmacySupplier(clinicId: clinicId, supplierId: id);
      } on ClinicSystemApiException catch (e) {
        if (e.statusCode != 404 && !_isOffline(e)) rethrow;
      } catch (e) {
        if (!_isOffline(e)) rethrow;
      }
    }
    _suppliers.removeWhere((s) => s.id == id);
    _supplierAccounts.removeWhere((a) => a.supplierId == id);
    await _localDb.deleteMasterData('pharmacy_suppliers', id);
    await _setSupplierPending(id, null);
    notifyListeners();
  }

  /// Suppliers added or changed while the server was away, by id. Kept whole in preferences
  /// because the web version's local database does not survive a reload.
  final Map<String, PharmacySupplier> _pendingSuppliers = {};
  bool _pendingSuppliersLoaded = false;
  static const _pendingSuppliersKey = 'pharmacy_pending_suppliers_v2';

  /// Before 1.0.89 only the ids of suppliers added offline were kept.
  static const _unsentSuppliersKey = 'pharmacy_unsent_suppliers';

  /// True while a supplier's latest changes are only on this device.
  bool isSupplierPending(String id) => _pendingSuppliers.containsKey(id);

  Future<void> _loadPendingSuppliers() async {
    if (_pendingSuppliersLoaded) return;
    final prefs = await SharedPreferences.getInstance();
    final found = <String, PharmacySupplier>{};
    final oldIds = prefs.getStringList(_unsentSuppliersKey) ?? const <String>[];
    if (oldIds.isNotEmpty) {
      for (final row in await _localDb.getMasterData('pharmacy_suppliers', _clinicIdOrDefault)) {
        if (oldIds.contains(row['id'])) found[row['id'] as String] = PharmacySupplier.fromMap(row);
      }
    }
    final raw = prefs.getString(_pendingSuppliersKey);
    if (raw != null) {
      for (final m in jsonDecode(raw) as List) {
        final s = PharmacySupplier.fromMap(Map<String, dynamic>.from(m as Map));
        found[s.id] = s;
      }
    }
    if (_pendingSuppliersLoaded) return; // another call finished while this one was reading
    _pendingSuppliersLoaded = true;
    _pendingSuppliers.addAll(found);
    if (oldIds.isNotEmpty) {
      await _savePendingSuppliers();
      await prefs.remove(_unsentSuppliersKey);
    }
  }

  Future<void> _savePendingSuppliers() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingSuppliersKey, jsonEncode(_pendingSuppliers.values.map((s) => s.toMap()).toList()));
  }

  /// Remembers [supplier] as waiting to be sent, or forgets it when null.
  Future<void> _setSupplierPending(String id, PharmacySupplier? supplier) async {
    await _loadPendingSuppliers();
    if (supplier == null) {
      if (_pendingSuppliers.remove(id) == null) return;
    } else {
      _pendingSuppliers[id] = supplier;
    }
    await _savePendingSuppliers();
  }

  /// Sends suppliers added or changed while offline. Returns true if any were sent.
  Future<bool> _pushUnsyncedSuppliers(List<PharmacySupplier> server) async {
    await _loadPendingSuppliers();
    final clinicId = _clinicIdOrDefault;
    var sent = false;
    for (final local in _pendingSuppliers.values.toList()) {
      try {
        if (server.any((r) => r.id == local.id)) {
          await _api.updatePharmacySupplier(clinicId: clinicId, supplierId: local.id, supplierJson: local.toMap());
        } else {
          await _api.createPharmacySupplier(clinicId: clinicId, supplierJson: local.toMap());
        }
        sent = true;
        // Unless it was changed again while this was being sent.
        if (identical(_pendingSuppliers[local.id], local)) await _setSupplierPending(local.id, null);
      } catch (e) {
        debugPrint('PharmacyProvider: supplier ${local.name} still not sent: $e');
      }
    }
    return sent;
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
        final raw = await _api.updatePharmacyDrug(clinicId: clinicId, drugId: updatedDrug.id, drugJson: updatedDrug.toMap());
        // The server may rescale stock (pack size changed): take its totals.
        _applyOperationResult({'drugs': [raw]});
      } on ClinicSystemApiException catch (e) {
        if (e.code == 'PHARMACY_DRUG_NOT_FOUND') {
          await _ensureDrugOnServer(updatedDrug.id);
        } else {
          debugPrint('PharmacyProvider: update drug failed for ${updatedDrug.id}: $e');
        }
      } catch (e) {
        debugPrint('PharmacyProvider: update drug failed for ${updatedDrug.id}: $e');
      }
      await _localDb.saveMasterData('pharmacy_drugs', _drugs[index].toMap(), isSynced: true);
      notifyListeners();
    }
  }

  /// Saves changes to a drug on the server and only then on this device. Unlike [updateDrug],
  /// a failure is thrown, so the screen can say the change was not saved.
  Future<void> saveDrugOnServer(PharmacyDrug drug) async {
    final clinicId = _clinicIdOrDefault;
    Future<Map<String, dynamic>> send() => _api.updatePharmacyDrug(clinicId: clinicId, drugId: drug.id, drugJson: drug.toMap());
    final raw = await _withDrugsOnServer([drug.id], send);
    _applyOperationResult({'drugs': [raw]});
    notifyListeners();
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

  /// Older entry point kept for callers that still pass a ready transaction: sells its items.
  Future<void> processSale(PharmacyTransaction tx) async {
    await sell(tx.items, customerName: tx.customerName);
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
    await sell(transactionItems, customerName: customerName);
  }

  // ---------------------------------------------------------------- point-of-sale settings

  int _roundTo = 0;

  /// Totals are rounded to the nearest multiple of this (e.g. 250 IQD); 0 means no rounding.
  int get roundTo => _roundTo;

  Future<void> _loadPosSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _roundTo = prefs.getInt('pharmacy_round_to') ?? 0;
    notifyListeners();
  }

  Future<void> setRoundTo(int value) async {
    _roundTo = value < 0 ? 0 : value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('pharmacy_round_to', _roundTo);
    notifyListeners();
  }

  /// Rounds a sale total down to a multiple of [roundTo] (in the customer's favour, so the
  /// difference is recorded as discount).
  double roundTotal(double value) {
    if (_roundTo <= 0) return value;
    return ((value / _roundTo).floor() * _roundTo).toDouble();
  }

  /// Names the open invoice. [customerId] links it to a saved customer (or unlinks it when null).
  void renameCurrentSession(String name, {String? customerId}) {
    _activeSessions[_currentSessionIndex] =
        currentSession.copyWith(patientName: name, customerId: customerId, clearCustomer: customerId == null);
    notifyListeners();
  }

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

  // ===================================================================== stock (batches)
  //
  // Sales, deliveries and returns go to the clinic server, which takes stock from the batch
  // that expires first inside one transaction. With no connection, a sale is still recorded on
  // this device and queued; the queue is sent as soon as the server is reachable again.

  static const _outboxKey = 'pharmacy_outbox_v1';
  Timer? _outboxTimer;
  final _uuid = const Uuid();
  List<Map<String, dynamic>> _outbox = [];
  bool _outboxLoaded = false;
  bool _flushing = false;
  String? _lastSyncError;

  /// Operations recorded on this device that haven't reached the server yet.
  int get pendingSyncCount => _outbox.length;
  String? get lastSyncError => _lastSyncError;

  String get _clinicIdOrDefault => _currentUser?.clinicId ?? 'main_clinic';

  Future<bool> _serverReady() => _api.ensureSession();

  static bool _isOffline(Object e) => e is! ClinicSystemApiException || e.statusCode == null || e.statusCode! >= 500;

  /// The server couldn't be reached at all (as opposed to answering with an error).
  static bool _unreachable(Object e) =>
      ConnectionMonitor.isUnreachable(e) || (e is ClinicSystemApiException && e.statusCode == null);

  Future<void> _ensureOutboxLoaded() async {
    if (_outboxLoaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_outboxKey);
    if (raw != null) {
      try {
        _outbox = (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (_) {
        _outbox = [];
      }
    }
    _outboxLoaded = true;
  }

  Future<void> _saveOutbox() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_outboxKey, jsonEncode(_outbox));
  }

  /// Sends queued offline operations. Safe to call often: each operation carries its own id,
  /// so the server ignores one it has already applied.
  ///
  /// Returns null when everything was sent, or why it stopped (also kept in [lastSyncError]).
  Future<String?> flushOutbox() async {
    await _ensureOutboxLoaded();
    if (_flushing || _outbox.isEmpty) return null;
    // Sign in again by itself if the session was dropped; only a missing login stops here.
    if (!await _api.ensureSession()) {
      _lastSyncError = 'sync_needs_login';
      notifyListeners();
      return _lastSyncError;
    }
    _flushing = true;
    String? stoppedBy;
    try {
      while (_outbox.isNotEmpty) {
        final op = _outbox.first;
        final clinicId = op['clinicId'] as String;
        final body = Map<String, dynamic>.from(op['body'] as Map);
        // Drugs created on this device while offline are sent first when the server lacks them.
        final drugIds = [for (final i in (body['items'] as List? ?? const [])) if (i is Map && i['drugId'] is String) i['drugId'] as String];
        Map<String, dynamic> result = const {};
        try {
          switch (op['kind']) {
            case 'receipt':
              result = await _withDrugsOnServer(drugIds, () => _api.createPharmacyReceipt(clinicId: clinicId, body: body));
              break;
            case 'return':
              result = await _api.createPharmacyReturn(clinicId: clinicId, body: body);
              break;
            case 'customer_save':
              final cid = op['customerId'] as String;
              if (op['isNew'] == true) {
                await _api.createPharmacyCustomer(clinicId: clinicId, body: {...body, 'id': cid});
              } else {
                await _api.updatePharmacyCustomer(clinicId: clinicId, customerId: cid, body: body);
              }
              result = const {};
              break;
            case 'customer_payment':
              await _api.addPharmacyCustomerPayment(clinicId: clinicId, customerId: op['customerId'] as String, body: body);
              result = const {};
              break;
            case 'stock_count':
              final r = await _api.pharmacyStockCount(clinicId: clinicId, body: body);
              result = {'drugs': r['drugs']};
              break;
            case 'reprice':
              result = {'drugs': await _api.pharmacyReprice(clinicId: clinicId, body: body)};
              break;
            case 'supplier_payment':
              await _api.addPharmacySupplierPayment(clinicId: clinicId, supplierId: op['supplierId'] as String, body: body);
              result = const {};
              break;
            default:
              result = await _withDrugsOnServer(drugIds, () => _api.createPharmacySale(clinicId: clinicId, body: body));
          }
          _lastSyncError = null;
        } catch (e) {
          if (_unreachable(e)) {
            stoppedBy = 'sync_unreachable';
            break;
          }
          final status = e is ClinicSystemApiException ? e.statusCode : null;
          if (status == 401 || status == 403) {
            // Signed out and the saved password no longer works: keep it for after the next login.
            stoppedBy = 'sync_needs_login';
            break;
          }
          if (status != null && status >= 500) {
            // The server answered but failed: keep it and say why, instead of waiting silently.
            stoppedBy = e is ClinicSystemApiException ? e.message : '$e';
            break;
          }
          // The server refused it (e.g. a drug was deleted meanwhile), or the app could not build
          // the request: keep a note and move on so one bad entry doesn't block everything behind it.
          _lastSyncError = e is ClinicSystemApiException ? e.message : e.toString();
          debugPrint('PharmacyProvider: dropped queued ${op['kind']}: $e');
        }
        _outbox.removeAt(0);
        await _saveOutbox();
        // The server has it now: a problem reading its answer must not send it twice or stop the queue.
        try {
          _applyOperationResult(result);
          _markTransactionSynced(body['id'] as String?);
        } catch (e) {
          debugPrint('PharmacyProvider: could not apply the answer to ${op['kind']}: $e');
        }
      }
    } finally {
      _flushing = false;
      if (stoppedBy != null) _lastSyncError = stoppedBy;
      await _saveTransactions();
      notifyListeners();
    }
    return stoppedBy;
  }

  void _markTransactionSynced(String? id) {
    if (id == null) return;
    final i = _transactions.indexWhere((t) => t.id == id);
    if (i != -1) _transactions[i] = _transactions[i].copyWith(synced: true);
  }

  /// Applies a stock operation's response: new drug totals and the recorded transaction.
  void _applyOperationResult(Map<String, dynamic> result) {
    for (final raw in (result['drugs'] as List? ?? const [])) {
      final drug = PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(Map<String, dynamic>.from(raw as Map)));
      final i = _drugs.indexWhere((d) => d.id == drug.id);
      if (i == -1) {
        _drugs.add(drug);
      } else {
        _drugs[i] = drug.copyWith(imagePath: drug.imagePath ?? _drugs[i].imagePath);
      }
      _localDb.saveMasterData('pharmacy_drugs', _drugs[i == -1 ? _drugs.length - 1 : i].toMap(), isSynced: true);
    }
    final txRaw = result['transaction'];
    if (txRaw is Map) {
      final tx = PharmacyTransaction.fromMap(Map<String, dynamic>.from(txRaw));
      final i = _transactions.indexWhere((t) => t.id == tx.id);
      if (i == -1) {
        _transactions.insert(0, tx);
      } else {
        _transactions[i] = tx;
      }
    }
  }

  /// Makes sure a drug that so far only exists on this device (e.g. from the national catalog)
  /// exists on the server before stock is moved against it.
  Future<void> _ensureDrugOnServer(String drugId) async {
    final drug = _drugs.where((d) => d.id == drugId).firstOrNull;
    if (drug == null) return;
    try {
      await _api.createPharmacyDrug(clinicId: _clinicIdOrDefault, drugJson: drug.copyWith(quantity: 0, clinicId: _clinicIdOrDefault).toMap());
    } on ClinicSystemApiException catch (e) {
      if (e.statusCode != 409) rethrow; // 409: already there, which is what we want.
    }
  }

  Future<T> _withDrugsOnServer<T>(Iterable<String> drugIds, Future<T> Function() send) async {
    try {
      return await send();
    } on ClinicSystemApiException catch (e) {
      if (e.code != 'PHARMACY_DRUG_NOT_FOUND') rethrow;
      for (final id in drugIds.toSet()) {
        await _ensureDrugOnServer(id);
      }
      return await send();
    }
  }

  /// Sells [items] (quantities in units). Throws [ClinicSystemApiException] with code
  /// PHARMACY_INSUFFICIENT_STOCK when the server has less unexpired stock than asked for.
  /// With no connection the sale is kept on this device and sent later.
  Future<PharmacyTransaction> sell(
    List<TransactionItem> items, {
    double discount = 0,
    String paymentMethod = 'cash',
    String? customerName,
    String? patientId,
    String? prescriptionId,
    String? customerId,
    double paidNow = 0,
    /// Loyalty points spent; their value must already be in [discount].
    int redeemPoints = 0,
  }) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final id = _uuid.v4();
    final now = DateTime.now();
    final body = {
      'id': id,
      'items': items
          .map((i) => {
                'drugId': i.drugId,
                'quantity': i.quantity,
                'unitPrice': i.pricePerUnit,
                if (i.isAdHoc) ...{
                  'name': i.drugName,
                  'itemType': i.itemType ?? 'other',
                  if (i.unitCost != null) 'unitCost': i.unitCost,
                  if (i.barcode != null) 'barcode': i.barcode,
                },
              })
          .toList(),
      'discount': discount,
      'paymentMethod': paymentMethod,
      'customerName': customerName,
      'patientId': patientId,
      'prescriptionId': prescriptionId,
      'date': now.toUtc().toIso8601String(),
      if (customerId != null) 'customerId': customerId,
      if (paidNow > 0) 'paidNow': paidNow,
      if (redeemPoints > 0) 'redeemPoints': redeemPoints,
    };
    if (await _serverReady()) {
      try {
        final result = await _withDrugsOnServer(items.where((i) => !i.isAdHoc).map((i) => i.drugId), () => _api.createPharmacySale(clinicId: clinicId, body: body));
        _applyOperationResult(result);
        await _saveTransactions();
        notifyListeners();
        return _transactions.firstWhere((t) => t.id == id);
      } catch (e) {
        if (!_isOffline(e)) rethrow;
      }
    }
    // Offline: record here, take stock off locally, and queue it for the server.
    final gross = items.fold<double>(0, (s, i) => s + i.subtotal);
    final tx = PharmacyTransaction(
      id: id,
      type: TransactionType.sale,
      items: items,
      totalAmount: gross - discount,
      date: now,
      customerName: customerName,
      handledBy: _currentUser?.username,
      clinicId: clinicId,
      discount: discount,
      paymentMethod: paymentMethod,
      customerId: customerId,
      synced: false,
    );
    for (final item in items) {
      final i = _drugs.indexWhere((d) => d.id == item.drugId);
      if (i != -1) {
        final left = _drugs[i].quantity - item.quantity;
        _drugs[i] = _drugs[i].copyWith(quantity: left < 0 ? 0 : left);
        _localDb.saveMasterData('pharmacy_drugs', _drugs[i].toMap(), isSynced: false);
      }
    }
    _transactions.insert(0, tx);
    if (customerId != null) {
      _adjustCustomerBalance(
        customerId,
        paymentMethod == 'credit' ? (gross - discount) - paidNow : 0,
        points: pointsFor(gross - discount) - redeemPoints,
      );
      await _saveCustomersCache();
    }
    _outbox.add({'kind': 'sale', 'clinicId': clinicId, 'body': {...body, 'allowShortfall': true}});
    await _saveOutbox();
    await _saveTransactions();
    notifyListeners();
    return tx;
  }

  /// Records a delivery. Each line becomes (or adds to) a batch with its own expiry date.
  Future<void> receive(
    List<ReceiveLineDraft> lines, {
    String? supplierId,
    String? invoiceNumber,
    /// 'credit' when bought on credit from [supplierId] ("آجل"); 'cash' when paid on delivery.
    String paymentMethod = 'cash',
    /// The invoice's date; now when left out.
    DateTime? date,
  }) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final id = _uuid.v4();
    String? fmt(DateTime? d) => d == null ? null : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final body = {
      'id': id,
      'supplierId': supplierId,
      'invoiceNumber': invoiceNumber,
      'paymentMethod': supplierId == null ? 'cash' : paymentMethod,
      'date': (date ?? DateTime.now()).toUtc().toIso8601String(),
      'items': lines.map((l) {
        final drug = _drugs.where((d) => d.id == l.drugId).firstOrNull;
        final upp = drug?.unitsPerPack ?? 1;
        return {
          'drugId': l.drugId,
          'batchNumber': l.batchNumber,
          'expiryDate': fmt(l.expiryDate),
          'quantity': l.packs * upp + l.looseUnits,
          'purchasePrice': l.purchasePrice,
          if (l.sellingPrice != null) 'sellingPrice': l.sellingPrice,
        };
      }).toList(),
    };
    if (await _serverReady()) {
      try {
        final result = await _withDrugsOnServer(lines.map((l) => l.drugId), () => _api.createPharmacyReceipt(clinicId: clinicId, body: body));
        _applyOperationResult(result);
        await _saveTransactions();
        notifyListeners();
        return;
      } catch (e) {
        if (!_isOffline(e)) rethrow;
      }
    }
    for (final l in lines) {
      final i = _drugs.indexWhere((d) => d.id == l.drugId);
      if (i != -1) {
        final d = _drugs[i];
        final added = l.packs * d.unitsPerPack + l.looseUnits;
        final earliest = (d.expirationDate == null || (l.expiryDate != null && l.expiryDate!.isBefore(d.expirationDate!))) ? l.expiryDate : d.expirationDate;
        _drugs[i] = d.copyWith(
          quantity: d.quantity + added,
          expirationDate: earliest,
          batchNumber: earliest == l.expiryDate ? l.batchNumber : d.batchNumber,
          purchasePrice: l.purchasePrice,
          sellingPrice: l.sellingPrice,
        );
        _localDb.saveMasterData('pharmacy_drugs', _drugs[i].toMap(), isSynced: false);
      }
    }
    _outbox.add({'kind': 'receipt', 'clinicId': clinicId, 'body': body});
    await _saveOutbox();
    notifyListeners();
  }

  // ---------------------------------------------------------------- credit customers

  List<PharmacyCustomer> _customers = [];
  List<PharmacyCustomer> get customers => _customers;
  static const _customersKey = 'pharmacy_customers_cache_v1';
  StreamSubscription? _reconnectSub;

  Future<void> _saveCustomersCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customersKey, jsonEncode(_customers.map((c) => c.toMap()).toList()));
  }

  void _adjustCustomerBalance(String customerId, double delta, {int points = 0}) {
    final i = _customers.indexWhere((c) => c.id == customerId);
    if (i == -1) return;
    final c = _customers[i];
    _customers[i] = PharmacyCustomer(
      id: c.id, name: c.name, phone: c.phone, notes: c.notes, creditLimit: c.creditLimit,
      balance: c.balance + delta, lastActivity: DateTime.now(), points: (c.points + points).clamp(0, 1 << 30),
    );
  }

  /// Loads customer accounts with their balances (cached on the device for offline sales).
  Future<List<PharmacyCustomer>> fetchCustomers() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await flushOutbox();
      final raw = await _api.listPharmacyCustomers(_clinicIdOrDefault);
      _customers = raw.map(PharmacyCustomer.fromMap).toList();
      await prefs.setString(_customersKey, jsonEncode(_customers.map((c) => c.toMap()).toList()));
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      if (_customers.isEmpty) {
        final cached = prefs.getString(_customersKey);
        if (cached != null) {
          _customers = (jsonDecode(cached) as List).map((m) => PharmacyCustomer.fromMap(Map<String, dynamic>.from(m as Map))).toList();
        }
      }
    }
    notifyListeners();
    return _customers;
  }

  Future<PharmacyCustomer> saveCustomer({String? id, required String name, String? phone, String? notes, double? creditLimit}) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final body = {'name': name, 'phone': phone, 'notes': notes, 'creditLimit': creditLimit};
    final newId = id ?? _uuid.v4();
    PharmacyCustomer saved;
    try {
      final raw = id == null
          ? await _api.createPharmacyCustomer(clinicId: clinicId, body: {...body, 'id': newId})
          : await _api.updatePharmacyCustomer(clinicId: clinicId, customerId: id, body: body);
      saved = PharmacyCustomer.fromMap(raw);
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      // No connection: keep it here and send it when the server is back (the id makes it safe to resend).
      final old = _customers.where((c) => c.id == newId).firstOrNull;
      saved = PharmacyCustomer(
        id: newId, name: name, phone: phone, notes: notes, creditLimit: creditLimit,
        balance: old?.balance ?? 0, lastActivity: DateTime.now(),
      );
      _outbox.add({'kind': 'customer_save', 'clinicId': clinicId, 'isNew': id == null, 'customerId': newId, 'body': body});
      await _saveOutbox();
    }
    final i = _customers.indexWhere((c) => c.id == saved.id);
    if (i == -1) {
      _customers.insert(0, saved);
    } else {
      _customers[i] = saved;
    }
    await _saveCustomersCache();
    notifyListeners();
    return saved;
  }

  Future<void> deleteCustomer(String id) async {
    await _api.deletePharmacyCustomer(clinicId: _clinicIdOrDefault, customerId: id);
    _customers.removeWhere((c) => c.id == id);
    notifyListeners();
  }

  Future<(PharmacyCustomer, List<CustomerStatementEntry>)> fetchStatement(String customerId) async {
    final Map<String, dynamic> raw;
    try {
      raw = await _api.pharmacyCustomerStatement(clinicId: _clinicIdOrDefault, customerId: customerId);
    } catch (e) {
      final cached = _customers.where((c) => c.id == customerId).firstOrNull;
      if (!_isOffline(e) || cached == null) rethrow;
      return (cached, _localStatement(customerId));
    }
    final customer = PharmacyCustomer.fromMap(Map<String, dynamic>.from(raw['customer'] as Map));
    final entries = (raw['entries'] as List).map((m) => CustomerStatementEntry.fromMap(Map<String, dynamic>.from(m as Map))).toList();
    final i = _customers.indexWhere((c) => c.id == customerId);
    if (i != -1) _customers[i] = customer;
    notifyListeners();
    return (customer, entries);
  }

  Future<void> addCustomerPayment(String customerId, double amount, {String? note}) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final body = {'id': _uuid.v4(), 'amount': amount, 'note': note, 'date': DateTime.now().toUtc().toIso8601String()};
    try {
      await _api.addPharmacyCustomerPayment(clinicId: clinicId, customerId: customerId, body: body);
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      _outbox.add({'kind': 'customer_payment', 'clinicId': clinicId, 'customerId': customerId, 'body': body});
      await _saveOutbox();
      _adjustCustomerBalance(customerId, -amount);
      await _saveCustomersCache();
      notifyListeners();
      return;
    }
    await fetchStatement(customerId);
  }

  /// A customer's account from what this device knows, for when the server can't be reached:
  /// its credit sales and returns, plus payments still waiting to be sent.
  List<CustomerStatementEntry> _localStatement(String customerId) {
    final entries = <CustomerStatementEntry>[];
    for (final t in _transactions.where((t) => t.customerId == customerId)) {
      if (t.type == TransactionType.sale && t.paymentMethod == 'credit') {
        entries.add(CustomerStatementEntry(type: 'sale', id: t.id, date: t.date, amount: t.totalAmount, invoiceNumber: t.invoiceNumber));
      } else if (t.type == TransactionType.refund && t.paymentMethod == 'credit') {
        entries.add(CustomerStatementEntry(type: 'return', id: t.id, date: t.date, amount: -t.totalAmount, invoiceNumber: t.invoiceNumber));
      }
    }
    for (final op in _outbox.where((o) => o['kind'] == 'customer_payment' && o['customerId'] == customerId)) {
      final b = Map<String, dynamic>.from(op['body'] as Map);
      entries.add(CustomerStatementEntry(
        type: 'payment', id: '${b['id']}', date: DateTime.tryParse('${b['date']}')?.toLocal() ?? DateTime.now(),
        amount: -(b['amount'] as num).toDouble(), note: b['note'] as String?,
      ));
    }
    entries.sort((a, b) => a.date.compareTo(b.date));
    return entries;
  }

  // ---------------------------------------------------------------- supplier accounts

  List<SupplierAccount> _supplierAccounts = [];
  List<SupplierAccount> get supplierAccounts => _supplierAccounts;
  static const _supplierAccountsKey = 'pharmacy_supplier_accounts_cache_v1';

  /// What the pharmacy owes each supplier (cached on the device for when the server is away).
  Future<List<SupplierAccount>> fetchSupplierAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await flushOutbox();
      final raw = await _api.listPharmacySupplierAccounts(_clinicIdOrDefault);
      _supplierAccounts = raw.map(SupplierAccount.fromMap).toList();
      await prefs.setString(_supplierAccountsKey, jsonEncode(_supplierAccounts.map((a) => a.toMap()).toList()));
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      if (_supplierAccounts.isEmpty) {
        final cached = prefs.getString(_supplierAccountsKey);
        if (cached != null) {
          _supplierAccounts = (jsonDecode(cached) as List).map((m) => SupplierAccount.fromMap(Map<String, dynamic>.from(m as Map))).toList();
        }
      }
      if (_supplierAccounts.isEmpty) rethrow;
    }
    notifyListeners();
    return _supplierAccounts;
  }

  Future<(SupplierAccount, List<CustomerStatementEntry>)> fetchSupplierStatement(String supplierId) async {
    final raw = await _api.pharmacySupplierStatement(clinicId: _clinicIdOrDefault, supplierId: supplierId);
    final account = SupplierAccount.fromMap(Map<String, dynamic>.from(raw['supplier'] as Map));
    final entries = (raw['entries'] as List).map((m) => CustomerStatementEntry.fromMap(Map<String, dynamic>.from(m as Map))).toList();
    final i = _supplierAccounts.indexWhere((a) => a.supplierId == supplierId);
    if (i != -1) _supplierAccounts[i] = account;
    notifyListeners();
    return (account, entries);
  }

  /// Records a payment to a supplier. [method] is 'cash' (from the drawer) or 'bank'.
  Future<void> addSupplierPayment(String supplierId, double amount, {String method = 'cash', String? note}) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final body = {'id': _uuid.v4(), 'amount': amount, 'method': method, 'note': note};
    try {
      await _api.addPharmacySupplierPayment(clinicId: clinicId, supplierId: supplierId, body: body);
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      _outbox.add({'kind': 'supplier_payment', 'clinicId': clinicId, 'supplierId': supplierId, 'body': body});
      await _saveOutbox();
      final i = _supplierAccounts.indexWhere((a) => a.supplierId == supplierId);
      if (i != -1) _supplierAccounts[i] = _supplierAccounts[i].withPayment(amount);
      notifyListeners();
      return;
    }
    await fetchSupplierAccounts();
  }

  // ---------------------------------------------------------------- cash shifts

  /// The open shift, or null when none is open. Needs the server.
  Future<PharmacyShift?> fetchCurrentShift() async {
    await flushOutbox();
    final raw = await _api.currentPharmacyShift(_clinicIdOrDefault);
    return raw == null ? null : PharmacyShift.fromMap(raw);
  }

  Future<List<PharmacyShift>> fetchShifts() async {
    final raw = await _api.listPharmacyShifts(_clinicIdOrDefault);
    return raw.map(PharmacyShift.fromMap).toList();
  }

  Future<PharmacyShift> openShift(double openingCash) async {
    final raw = await _api.openPharmacyShift(clinicId: _clinicIdOrDefault, body: {'id': _uuid.v4(), 'openingCash': openingCash});
    return PharmacyShift.fromMap(raw);
  }

  /// Sends everything waiting first, so the shift's figures include this device's offline sales.
  Future<PharmacyShift> closeShift(String shiftId, double countedCash, {String? notes}) async {
    await flushOutbox();
    if (pendingSyncCount > 0) throw StateError('pending');
    final raw = await _api.closePharmacyShift(clinicId: _clinicIdOrDefault, shiftId: shiftId, body: {'countedCash': countedCash, 'notes': notes});
    return PharmacyShift.fromMap(raw);
  }

  // ---------------------------------------------------------------- shared settings and loyalty

  Map<String, String> _settings = {};
  static const _settingsKey = 'pharmacy_shared_settings_v1';

  /// Dinars per dollar, or null when not set.
  double? get usdRate => double.tryParse(_settings['usd_rate'] ?? '');
  /// One point per this much spent; null when points are off.
  double? get loyaltyPerAmount {
    final v = double.tryParse(_settings['loyalty_per_amount'] ?? '');
    return v == null || v <= 0 ? null : v;
  }
  /// What a point is worth when spent.
  double get loyaltyPointValue => double.tryParse(_settings['loyalty_point_value'] ?? '') ?? 0;
  bool get loyaltyOn => loyaltyPerAmount != null && loyaltyPointValue > 0;

  int pointsFor(double amount) {
    final per = loyaltyPerAmount;
    return per == null || amount <= 0 ? 0 : (amount / per).floor();
  }

  /// Settings every device of the pharmacy shares (exchange rate, loyalty rules).
  Future<Map<String, String>> fetchSettings() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      _settings = await _api.pharmacySettings(_clinicIdOrDefault);
      await prefs.setString(_settingsKey, jsonEncode(_settings));
    } catch (e) {
      final cached = prefs.getString(_settingsKey);
      if (cached != null && _settings.isEmpty) _settings = Map<String, String>.from(jsonDecode(cached) as Map);
      if (!_isOffline(e) && e is! ClinicSystemApiException) rethrow;
    }
    notifyListeners();
    return _settings;
  }

  /// Saves shared settings on the server (needs the connection). An empty value clears one.
  Future<void> saveSettings(Map<String, String?> values) async {
    _settings = await _api.savePharmacySettings(clinicId: _clinicIdOrDefault, values: values);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(_settings));
    notifyListeners();
  }

  // ---------------------------------------------------------------- stock count

  /// Sets each drug's stock to what was counted (drugId -> units). Works offline: the change
  /// shows here at once and reaches the server when it is back. Returns the drugs that changed.
  Future<int> submitCount(Map<String, int> counted, {String? note}) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final body = {
      'id': _uuid.v4(),
      'note': note,
      'lines': counted.entries.map((e) => {'drugId': e.key, 'counted': e.value}).toList(),
    };
    var changed = 0;
    for (final e in counted.entries) {
      final i = _drugs.indexWhere((d) => d.id == e.key);
      if (i != -1 && _drugs[i].quantity != e.value) changed++;
    }
    try {
      final r = await _api.pharmacyStockCount(clinicId: clinicId, body: body);
      _applyOperationResult({'drugs': r['drugs']});
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      for (final c in counted.entries) {
        final i = _drugs.indexWhere((d) => d.id == c.key);
        if (i == -1) continue;
        _drugs[i] = _drugs[i].copyWith(quantity: c.value);
        _localDb.saveMasterData('pharmacy_drugs', _drugs[i].toMap(), isSynced: false);
      }
      _outbox.add({'kind': 'stock_count', 'clinicId': clinicId, 'body': body});
      await _saveOutbox();
    }
    notifyListeners();
    return changed;
  }

  // ---------------------------------------------------------------- supplier returns and prices

  /// Sends units of batches back to a supplier (batchId -> units). Needs the server.
  Future<void> returnToSupplier(String supplierId, Map<String, int> batches, {String? reason}) async {
    final result = await _api.pharmacySupplierReturn(clinicId: _clinicIdOrDefault, body: {
      'id': _uuid.v4(),
      'supplierId': supplierId,
      'reason': reason,
      'items': batches.entries.map((e) => {'batchId': e.key, 'quantity': e.value}).toList(),
    });
    _applyOperationResult(result);
    await _saveTransactions();
    notifyListeners();
  }

  /// Raises (or lowers, when negative) the selling prices of [drugIds] by [percent], rounded up to
  /// [roundTo]. Works offline like a sale.
  Future<void> reprice(List<String> drugIds, double percent, {int roundTo = 0}) async {
    await _ensureOutboxLoaded();
    final clinicId = _clinicIdOrDefault;
    final body = {'drugIds': drugIds, 'percent': percent, 'roundTo': roundTo};
    try {
      _applyOperationResult({'drugs': await _api.pharmacyReprice(clinicId: clinicId, body: body)});
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      double round(double v) {
        final r = v * (1 + percent / 100);
        return roundTo > 0 ? (r / roundTo).ceil() * roundTo.toDouble() : (r * 100).round() / 100;
      }
      for (final id in drugIds) {
        final i = _drugs.indexWhere((d) => d.id == id);
        if (i == -1) continue;
        final d = _drugs[i];
        _drugs[i] = d.copyWith(sellingPrice: round(d.sellingPrice), unitPrice: d.unitPrice == null ? null : round(d.unitPrice!));
        _localDb.saveMasterData('pharmacy_drugs', _drugs[i].toMap(), isSynced: false);
      }
      _outbox.add({'kind': 'reprice', 'clinicId': clinicId, 'body': body});
      await _saveOutbox();
    }
    notifyListeners();
  }

  /// Returns [items] (drugId -> units) from sale [saleId] back into stock.
  Future<void> returnSale(String saleId, Map<String, int> items, {String? reason}) async {
    final clinicId = _clinicIdOrDefault;
    final body = {
      'id': _uuid.v4(),
      'saleId': saleId,
      'reason': reason,
      'items': items.entries.where((e) => e.value > 0).map((e) => {'drugId': e.key, 'quantity': e.value}).toList(),
    };
    final result = await _api.createPharmacyReturn(clinicId: clinicId, body: body);
    _applyOperationResult(result);
    await _saveTransactions();
    notifyListeners();
  }

  Future<List<PharmacyBatch>> fetchBatches(String? drugId, {bool includeEmpty = false}) async {
    final raw = await _api.listPharmacyBatches(_clinicIdOrDefault, drugId: drugId, includeEmpty: includeEmpty);
    return raw.map(PharmacyBatch.fromMap).toList();
  }

  Future<List<ExpiringBatch>> fetchExpiring({int days = 90}) async {
    final raw = await _api.listExpiringPharmacyBatches(_clinicIdOrDefault, days: days);
    return raw.map(ExpiringBatch.fromMap).toList();
  }

  Future<List<StockMovement>> fetchMovements({String? drugId, int limit = 200}) async {
    final raw = await _api.listPharmacyMovements(_clinicIdOrDefault, drugId: drugId, limit: limit);
    return raw.map(StockMovement.fromMap).toList();
  }

  Future<PharmacySalesSummary> fetchSummary({DateTime? from, DateTime? to}) async {
    final raw = await _api.pharmacySalesSummary(
      clinicId: _clinicIdOrDefault,
      from: from?.toUtc().toIso8601String(),
      to: to?.toUtc().toIso8601String(),
    );
    return PharmacySalesSummary.fromMap(raw);
  }

  /// Corrects a batch's count ("adjust") or writes stock off ("dispose"); a reason is required.
  Future<void> adjustBatch(PharmacyBatch batch, {required String type, required int newQuantity, required String reason}) async {
    await _api.adjustPharmacyBatch(clinicId: _clinicIdOrDefault, batchId: batch.id, type: type, newQuantity: newQuantity, reason: reason);
    await _refreshDrug(batch.drugId);
  }

  Future<void> updateBatch(PharmacyBatch batch, {String? batchNumber, DateTime? expiryDate, double? purchasePrice}) async {
    await _api.updatePharmacyBatch(
      clinicId: _clinicIdOrDefault,
      batchId: batch.id,
      batchNumber: batchNumber,
      expiryDate: expiryDate == null ? null : '${expiryDate.year.toString().padLeft(4, '0')}-${expiryDate.month.toString().padLeft(2, '0')}-${expiryDate.day.toString().padLeft(2, '0')}',
      purchasePrice: purchasePrice,
    );
    await _refreshDrug(batch.drugId);
  }

  Future<void> _refreshDrug(String drugId) async {
    final all = await _api.listPharmacyDrugs(_clinicIdOrDefault);
    final raw = all.where((m) => m['id'] == drugId).firstOrNull;
    if (raw == null) return;
    _applyOperationResult({'drugs': [raw]});
    notifyListeners();
  }

  /// Finds the drug for a scanned code: this device's list first, then the server's barcode
  /// table (which also holds the extra barcodes a drug may have).
  Future<PharmacyDrug?> findDrugByCodes(List<String> codes) async {
    for (final c in codes) {
      final local = _drugs.where((d) => d.barcode == c || d.code == c).firstOrNull;
      if (local != null) return local;
    }
    if (!await _serverReady()) return null;
    for (final c in codes) {
      try {
        final raw = await _api.lookupPharmacyBarcode(clinicId: _clinicIdOrDefault, barcode: c);
        if (raw != null) {
          final drug = PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(raw));
          return _drugs.where((d) => d.id == drug.id).firstOrNull ?? drug;
        }
      } catch (e) {
        debugPrint('PharmacyProvider: barcode lookup failed: $e');
        return null;
      }
    }
    return null;
  }

  Future<List<String>> fetchBarcodes(String drugId) =>
      _api.listPharmacyDrugBarcodes(clinicId: _clinicIdOrDefault, drugId: drugId);

  /// Links another barcode to a drug (the same medicine can come from several distributors).
  Future<void> addBarcode(String drugId, String barcode) async {
    try {
      await _api.addPharmacyDrugBarcode(clinicId: _clinicIdOrDefault, drugId: drugId, barcode: barcode);
    } on ClinicSystemApiException catch (e) {
      if (e.code != 'PHARMACY_DRUG_NOT_FOUND') rethrow;
      await _ensureDrugOnServer(drugId);
      await _api.addPharmacyDrugBarcode(clinicId: _clinicIdOrDefault, drugId: drugId, barcode: barcode);
    }
  }

  Future<void> removeBarcode(String drugId, String barcode) =>
      _api.removePharmacyDrugBarcode(clinicId: _clinicIdOrDefault, drugId: drugId, barcode: barcode);

  /// Creates a new drug on the server right away (used by receiving when a scanned barcode is
  /// unknown) and returns it.
  Future<PharmacyDrug> createDrugNow(PharmacyDrug drug) async {
    final clinicId = _clinicIdOrDefault;
    final withClinic = drug.copyWith(clinicId: clinicId, quantity: 0);
    try {
      final raw = await _api.createPharmacyDrug(clinicId: clinicId, drugJson: withClinic.toMap());
      final created = PharmacyDrug.fromMap(ClinicSystemApiService.pharmacyDrugResponseToJson(raw));
      _drugs.add(created);
      notifyListeners();
      // The drug is on the server now: a failure of the local cache must not report the save
      // as failed (the form stayed open and the next try warned about the drug itself).
      try {
        await _localDb.saveMasterData('pharmacy_drugs', created.toMap(), isSynced: true);
      } catch (e) {
        debugPrint('PharmacyProvider: local cache of new drug skipped: $e');
      }
      return created;
    } catch (e) {
      if (!_isOffline(e)) rethrow;
      _drugs.add(withClinic);
      await _localDb.saveMasterData('pharmacy_drugs', withClinic.toMap(), isSynced: false);
      notifyListeners();
      return withClinic;
    }
  }

  /// Reloads transactions from the server (sales, deliveries, returns) and keeps any still
  /// waiting in the offline queue.
  Future<void> refreshTransactions() async {
    if (!await _serverReady()) return;
    try {
      final raw = await _api.listPharmacyTransactions(_clinicIdOrDefault);
      final server = raw.map((m) => PharmacyTransaction.fromMap(ClinicSystemApiService.pharmacyTransactionResponseToJson(m))).toList();
      final unsynced = _transactions.where((t) => !t.synced && !server.any((s) => s.id == t.id));
      _transactions = [...unsynced, ...server]..sort((a, b) => b.date.compareTo(a.date));
      await _saveTransactions();
      notifyListeners();
    } catch (e) {
      debugPrint('PharmacyProvider: refresh transactions failed: $e');
    }
  }

  @override
  void dispose() {
    _outboxTimer?.cancel();
    _reconnectSub?.cancel();
    _cloudSub?.cancel();
    _txSub?.cancel();
    _prescriptionSub?.cancel();
    _boxSub?.cancel();
    _supplierSub?.cancel();
    super.dispose();
  }
}

/// A not-in-catalog item as sold so far, for price suggestions and the "add to catalog" report.
class AdHocSoldItem {
  final String name;
  final String itemType;
  final int timesSold;
  final int quantity;
  final double total;
  final double lastPrice;
  final double? lastCost;
  final String? barcode;
  final DateTime lastSold;

  const AdHocSoldItem({
    required this.name,
    required this.itemType,
    required this.timesSold,
    required this.quantity,
    required this.total,
    required this.lastPrice,
    required this.lastCost,
    required this.barcode,
    required this.lastSold,
  });
}
