import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/clinic_user.dart';
import '../models/expense.dart';
import '../services/clinic_system_api_service.dart';
import 'log_provider.dart';

class ExpenseProvider with ChangeNotifier {
  List<Expense> _expenses = [];
  bool _isLoading = false;
  bool _hasMoreExpenses = true;
  final ClinicSystemApiService _api = ClinicSystemApiService();
  LogProvider? _logProvider;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _expenses.clear();
      _hasMoreExpenses = true;

      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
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

  Future<void> _fetchExpenses() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        debugPrint('ExpenseProvider: Skipping fetch (not logged in to clinic-system)');
        _hasMoreExpenses = false;
        return;
      }

      final raw = await _api.listExpenses(clinicId);
      _expenses = raw.map((item) => Expense.fromMap(ClinicSystemApiService.expenseResponseToJson(item))).toList();
      _hasMoreExpenses = false;
    } catch (e) {
      debugPrint('Error fetching expenses: $e');
      _hasMoreExpenses = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Pulls clinic-system's full expense list (server truth) and pushes up any
  /// expense this app has locally that the server doesn't know about yet.
  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('ExpenseProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listExpenses(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
        final serverExpense = Expense.fromMap(ClinicSystemApiService.expenseResponseToJson(item));
        serverIds.add(serverExpense.id);

        final index = _expenses.indexWhere((e) => e.id == serverExpense.id);
        if (index == -1) {
          _expenses.add(serverExpense);
          pulled++;
        } else {
          _expenses[index] = serverExpense;
        }
      }

      for (var e in _expenses) {
        if (!serverIds.contains(e.id)) {
          final expenseToSync = e.clinicId.isEmpty ? e.copyWith(clinicId: clinicId) : e;
          try {
            await _api.createExpense(clinicId: clinicId, expenseJson: expenseToSync.toMap());
            pushed++;
          } catch (e2) {
            debugPrint('ExpenseProvider: push failed for ${e.id}: $e2');
          }
        }
      }
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Expenses): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }

    _isLoading = false;
    notifyListeners();
    return 'Expenses Synced: pulled $pulled, pushed $pushed';
  }

  Future<void> addExpense(Expense expense) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final expenseWithClinic = expense.copyWith(clinicId: clinicId);
    _expenses.add(expenseWithClinic);
    try {
      await _api.createExpense(clinicId: clinicId, expenseJson: expenseWithClinic.toMap());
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
    if (index != -1) {
      _expenses[index] = updatedExpense;
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.updateExpense(clinicId: clinicId, expenseId: updatedExpense.id, expenseJson: updatedExpense.toMap());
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
  }

  Future<void> deleteExpense(String id) async {
    final expenseIndex = _expenses.indexWhere((e) => e.id == id);
    if (expenseIndex != -1) {
      final expense = _expenses[expenseIndex];
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      _expenses.removeAt(expenseIndex);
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
}
