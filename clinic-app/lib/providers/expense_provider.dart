import 'dart:async';
import '../models/clinic_user.dart';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/expense.dart';
import '../services/firebase_sync_service.dart';
import 'log_provider.dart';

class ExpenseProvider with ChangeNotifier {
  List<Expense> _expenses = [];
  bool _isLoading = false;
  bool _hasMoreExpenses = true;
  DocumentSnapshot? _lastExpenseSnapshot;
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  LogProvider? _logProvider;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _expenses.clear();
      _lastExpenseSnapshot = null;
      _hasMoreExpenses = true;
      
      final clinicId = _currentUser?.clinicId;
      if (clinicId != null && clinicId != 'main_clinic') {
         _loadExpenses();
         fetchInitialExpenses();
         syncWithCloudBidirectional();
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

  ExpenseProvider() {
    _loadExpenses();
    fetchInitialExpenses();
  }

  Future<void> fetchInitialExpenses() async {
    if (_isLoading && _expenses.isNotEmpty) return;
    _isLoading = true;
    _hasMoreExpenses = true;
    _lastExpenseSnapshot = null;
    notifyListeners();

    await _fetchExpenses();
  }

  Future<void> fetchMoreExpenses() async {
    if (_isLoading || !_hasMoreExpenses) return;
    _isLoading = true;
    notifyListeners();

    await _fetchExpenses();
  }

  Future<void> _fetchExpenses() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'expenses',
        limit: 20,
        startAfter: _lastExpenseSnapshot,
        orderByField: 'date',
        descending: true,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newExpenses = snapshot.docs.map((doc) => Expense.fromMap(doc.data())).toList();
        
        for (var e in newExpenses) {
          final index = _expenses.indexWhere((le) => le.id == e.id);
          if (index == -1) {
            _expenses.add(e);
          } else {
            _expenses[index] = e;
          }
        }
        
        _lastExpenseSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 20) {
          _hasMoreExpenses = false;
        }
      } else {
        _hasMoreExpenses = false;
      }
      
      await _saveExpenses();
    } catch (e) {
      debugPrint('Error fetching expenses: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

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
      final cloudData = await _firebaseSync.fetchCollection(
        'expenses',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('ExpenseProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudExpense = Expense.fromMap(item);
         cloudIds.add(cloudExpense.id);
         
         final index = _expenses.indexWhere((e) => e.id == cloudExpense.id);
         if (index == -1) {
           _expenses.add(cloudExpense);
           pulled++;
         } else {
           _expenses[index] = cloudExpense;
         }
      }
      
      await _saveExpenses();
      
      for (var e in _expenses) {
        if (!cloudIds.contains(e.id)) {
          final expenseToSync = e.clinicId.isEmpty ? e.copyWith(clinicId: clinicId) : e;
          await _firebaseSync.syncData('expenses', e.id, expenseToSync.toMap());
          pushed++;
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

  Future<void> _loadExpenses() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _isLoading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? expensesData = prefs.getString('clinic_expenses_$clinicId');
      if (expensesData != null) {
        final List<dynamic> decoded = jsonDecode(expensesData);
        _expenses = decoded.map((item) => Expense.fromMap(item)).toList();
      } else {
        _expenses = [];
      }
    } catch (e) {
      debugPrint('Error loading expenses: $e');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _saveExpenses() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final prefs = await SharedPreferences.getInstance();
      final String encoded = jsonEncode(_expenses.map((item) => item.toMap()).toList());
      await prefs.setString('clinic_expenses_$clinicId', encoded);
    } catch (e) {
      debugPrint('Error saving expenses: $e');
    }
  }

  Future<void> addExpense(Expense expense) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final expenseWithClinic = expense.copyWith(clinicId: clinicId);
    _expenses.add(expenseWithClinic);
    await _saveExpenses();
    await _firebaseSync.syncData('expenses', expense.id, expenseWithClinic.toMap());
    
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
      await _saveExpenses();
      await _firebaseSync.syncData('expenses', updatedExpense.id, updatedExpense.toMap());
      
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
      _expenses.removeAt(expenseIndex);
      await _saveExpenses();
      await _firebaseSync.deleteData('expenses', id);
      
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
