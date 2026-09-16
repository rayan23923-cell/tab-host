import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/clinic_user.dart';
import '../models/expense.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import 'log_provider.dart';

class ExpenseProvider with ChangeNotifier {
  static const String _entityType = 'expenses';

  List<Expense> _expenses = [];
  bool _isLoading = false;
  bool _hasMoreExpenses = true;
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _localDb = LocalDbService();
  LogProvider? _logProvider;
  ClinicUser? _currentUser;
  StreamSubscription? _connectivitySub;

  /// Ids of expenses saved locally that haven't reached clinic-system yet — see the same field on
  /// `NoteProvider` for the full rationale. Expenses previously had no local persistence at all
  /// (pure in-memory list), so a network blip during add/edit/delete used to just silently fail.
  Set<String> _pendingSyncIds = {};

  ExpenseProvider() {
    _loadExpenses();
    _initConnectivityListener();
  }

  /// Same pattern as `PatientProvider._initConnectivityListener` — flush anything that couldn't
  /// reach clinic-system the moment the network comes back.
  void _initConnectivityListener() {
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      if (hasConnection) {
        syncPendingExpenses();
      }
    });
  }

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _expenses.clear();
      _hasMoreExpenses = true;

      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadExpenses();
         fetchInitialExpenses();
      } else {
         debugPrint('ExpenseProvider: Skipping sync until valid clinic is established');
      }
    }
  }

  void setLogProvider(LogProvider provider) {
    _logProvider = provider;
  }

  List<Expense> get expenses => _expenses;
  bool get isLoading => _isLoading;
  bool get hasMoreExpenses => _hasMoreExpenses;

  Future<void> _loadExpenses() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final localData = await _localDb.getEntities(_entityType, clinicId);
      _expenses = localData.map((item) => Expense.fromMap(item)).toList();
      _pendingSyncIds = await _localDb.getUnsyncedEntityIds(_entityType, clinicId);
    } catch (e) {
      debugPrint('ExpenseProvider: Error loading local expenses: $e');
      _expenses = [];
    }
    notifyListeners();
  }

  Future<void> fetchInitialExpenses() async {
    if (_isLoading && _expenses.isNotEmpty) return;
    _isLoading = true;
    _hasMoreExpenses = true;
    notifyListeners();

    await _fetchExpenses();
  }

  /// clinic-system's `GET /clinics/{id}/expenses` returns the whole clinic's
  /// list in one call — no cursor-based pagination yet (unlike the Firestore
  /// query this replaces) — so this always fetches everything and marks the
  /// list complete; `fetchMoreExpenses` calling this again is a harmless no-op.
  Future<void> fetchMoreExpenses() async {
    if (_isLoading || !_hasMoreExpenses) return;
    _isLoading = true;
    notifyListeners();

    await _fetchExpenses();
  }

  /// Merges the server's list into [_expenses] rather than replacing it outright — an expense
  /// with a pending local change (in [_pendingSyncIds]) is left alone so a routine refresh can't
  /// clobber an offline edit before it's had a chance to push (see [_reconcileWithServer]).
  Future<void> _fetchExpenses() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        debugPrint('ExpenseProvider: Skipping fetch (not logged in to clinic-system)');
        _hasMoreExpenses = false;
        return;
      }

      final raw = await _api.listExpenses(clinicId);
      final fetched = raw.map((item) => Expense.fromMap(ClinicSystemApiService.expenseResponseToJson(item))).toList();
      for (final e in fetched) {
        if (_pendingSyncIds.contains(e.id)) continue;
        final index = _expenses.indexWhere((existing) => existing.id == e.id);
        if (index == -1) {
          _expenses.add(e);
        } else {
          _expenses[index] = e;
        }
        await _localDb.saveEntity(_entityType, e.toMap(), isSynced: true);
      }
      _hasMoreExpenses = false;
    } catch (e) {
      debugPrint('Error fetching expenses: $e');
      _hasMoreExpenses = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls clinic-system's full expense list and pushes any local expense it's missing or out of
  /// date on. Shared by the manual "sync now" action ([syncWithCloudBidirectional], which shows a
  /// loading state) and the quiet automatic retry ([syncPendingExpenses], which doesn't).
  Future<String> _reconcileWithServer({required bool showLoading}) async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic' || !_api.isLoggedIn) {
      debugPrint('ExpenseProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listExpenses(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverExpense = Expense.fromMap(ClinicSystemApiService.expenseResponseToJson(item));
        serverIds.add(serverExpense.id);
        if (_pendingSyncIds.contains(serverExpense.id)) continue;

        final index = _expenses.indexWhere((e) => e.id == serverExpense.id);
        if (index == -1) {
          _expenses.add(serverExpense);
          pulled++;
        } else {
          _expenses[index] = serverExpense;
        }
        await _localDb.saveEntity(_entityType, serverExpense.toMap(), isSynced: true);
      }

      for (final id in _pendingSyncIds.toList()) {
        final index = _expenses.indexWhere((e) => e.id == id);
        if (index == -1) continue;
        final expense = _expenses[index];
        final expenseToSync = expense.clinicId.isEmpty ? expense.copyWith(clinicId: clinicId) : expense;
        try {
          if (serverIds.contains(id)) {
            await _api.updateExpense(clinicId: clinicId, expenseId: id, expenseJson: expenseToSync.toMap());
          } else {
            await _api.createExpense(clinicId: clinicId, expenseJson: expenseToSync.toMap());
          }
          await _markSynced(id);
          pushed++;
        } catch (e) {
          debugPrint('ExpenseProvider: push failed for $id: $e');
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Expenses): $e');
      if (showLoading) {
        _isLoading = false;
        notifyListeners();
      }
      return 'Sync Error: $e';
    }

    if (showLoading) {
      _isLoading = false;
    }
    notifyListeners();
    return 'Expenses Synced: pulled $pulled, pushed $pushed';
  }

  Future<String> syncWithCloudBidirectional() => _reconcileWithServer(showLoading: true);

  /// Quiet counterpart of [syncWithCloudBidirectional] fired automatically when connectivity
  /// returns — a no-op unless there's actually something pending.
  Future<void> syncPendingExpenses() async {
    if (_pendingSyncIds.isEmpty) return;
    debugPrint('ExpenseProvider: connectivity restored, retrying ${_pendingSyncIds.length} unsynced item(s)...');
    await _reconcileWithServer(showLoading: false);
  }

  Future<void> _markSynced(String id) async {
    _pendingSyncIds.remove(id);
    await _localDb.updateEntitySyncStatus(_entityType, id, true);
  }

  Future<void> addExpense(Expense expense) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final expenseWithClinic = expense.copyWith(clinicId: clinicId);
    _expenses.add(expenseWithClinic);
    _pendingSyncIds.add(expenseWithClinic.id);
    await _localDb.saveEntity(_entityType, expenseWithClinic.toMap(), isSynced: false);
    notifyListeners();

    try {
      await _api.createExpense(clinicId: clinicId, expenseJson: expenseWithClinic.toMap());
      await _markSynced(expenseWithClinic.id);
    } catch (e) {
      debugPrint('ExpenseProvider: create failed for ${expense.id}: $e');
    }

    _logProvider?.addLog(
      action: 'create',
      entityType: 'expense',
      entityId: expense.id,
      details: 'Added expense: ${expense.description} (${expense.amount})',
    );

    notifyListeners();
  }

  Future<void> updateExpense(Expense updatedExpense) async {
    final index = _expenses.indexWhere((e) => e.id == updatedExpense.id);
    if (index == -1) return;

    _expenses[index] = updatedExpense;
    _pendingSyncIds.add(updatedExpense.id);
    await _localDb.saveEntity(_entityType, updatedExpense.toMap(), isSynced: false);
    notifyListeners();

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.updateExpense(clinicId: clinicId, expenseId: updatedExpense.id, expenseJson: updatedExpense.toMap());
      await _markSynced(updatedExpense.id);
    } catch (e) {
      debugPrint('ExpenseProvider: update failed for ${updatedExpense.id}: $e');
    }

    _logProvider?.addLog(
      action: 'update',
      entityType: 'expense',
      entityId: updatedExpense.id,
      details: 'Updated expense: ${updatedExpense.description}',
    );

    notifyListeners();
  }

  Future<void> deleteExpense(String id) async {
    final expenseIndex = _expenses.indexWhere((e) => e.id == id);
    if (expenseIndex == -1) return;

    final expense = _expenses[expenseIndex];
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _expenses.removeAt(expenseIndex);
    _pendingSyncIds.remove(id);
    await _localDb.deleteEntity(_entityType, id);
    notifyListeners();

    try {
      await _api.deleteExpense(clinicId: clinicId, expenseId: id);
    } catch (e) {
      debugPrint('ExpenseProvider: delete failed for $id: $e');
    }

    _logProvider?.addLog(
      action: 'delete',
      entityType: 'expense',
      entityId: id,
      details: 'Deleted expense: ${expense.description}',
    );

    notifyListeners();
  }

  double getTotalExpenses() {
    return _expenses.fold(0, (sum, item) => sum + item.amount);
  }

  Map<ExpenseCategory, double> getExpensesByCategory() {
    final Map<ExpenseCategory, double> breakdown = {};
    for (var expense in _expenses) {
      breakdown[expense.category] = (breakdown[expense.category] ?? 0) + expense.amount;
    }
    return breakdown;
  }

  double getTotalExpensesByDepartment(String department, {DateTime? start, DateTime? end}) {
    return _expenses
        .where((e) {
          bool match = e.department == department;
          if (start != null && e.date.isBefore(start)) match = false;
          if (end != null && e.date.isAfter(end)) match = false;
          return match;
        })
        .fold(0, (sum, item) => sum + item.amount);
  }

  double getDeviceExpensesByDepartment(String department, {DateTime? start, DateTime? end}) {
    return _expenses
        .where((e) {
          bool match = e.department == department && e.category == ExpenseCategory.equipment;
          if (start != null && e.date.isBefore(start)) match = false;
          if (end != null && e.date.isAfter(end)) match = false;
          return match;
        })
        .fold(0, (sum, item) => sum + item.amount);
  }

  double getMaterialExpensesByDepartment(String department, {DateTime? start, DateTime? end}) {
    return _expenses
        .where((e) {
          bool match = e.department == department && e.category == ExpenseCategory.supplies;
          if (start != null && e.date.isBefore(start)) match = false;
          if (end != null && e.date.isAfter(end)) match = false;
          return match;
        })
        .fold(0, (sum, item) => sum + item.amount);
  }

  Map<String, double> getStaffExpenseBreakdown({DateTime? start, DateTime? end}) {
    final Map<String, double> breakdown = {};
    for (var e in _expenses) {
      if (start != null && e.date.isBefore(start)) continue;
      if (end != null && e.date.isAfter(end)) continue;

      if (e.staffId != null) {
        breakdown[e.staffId!] = (breakdown[e.staffId!] ?? 0) + e.amount;
      }
    }
    return breakdown;
  }

  List<Expense> filterExpenses({
    DateTime? startDate,
    DateTime? endDate,
    ExpenseCategory? category,
  }) {
    return _expenses.where((e) {
      bool matchesDate = true;
      if (startDate != null && e.date.isBefore(startDate)) matchesDate = false;
      if (endDate != null && e.date.isAfter(endDate)) matchesDate = false;

      bool matchesCategory = true;
      if (category != null && e.category != category) matchesCategory = false;

      return matchesDate && matchesCategory;
    }).toList();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }
}
