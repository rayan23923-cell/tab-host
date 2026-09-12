import 'package:uuid/uuid.dart';

enum ExpenseCategory {
  rent,
  utilities,
  salaries,
  supplies,
  equipment,
  marketing,
  maintenance,
  taxes,
  other
}

enum PaymentMethod {
  cash,
  card,
  bankTransfer,
  other
}

class Expense {
  final String id;
  final String description;
  final double amount;
  final DateTime date;
  final ExpenseCategory category;
  final PaymentMethod paymentMethod;
  final String notes;
  final List<String> attachmentPaths;
  final String? department;
  final String? staffId;
  final String clinicId;

  Expense({
    required this.id,
    required this.description,
    required this.amount,
    required this.date,
    required this.category,
    this.paymentMethod = PaymentMethod.cash,
    this.notes = '',
    this.attachmentPaths = const [],
    this.department,
    this.staffId,
    this.clinicId = 'main_clinic',
  });

  factory Expense.create({
    required String description,
    required double amount,
    required DateTime date,
    required ExpenseCategory category,
    PaymentMethod paymentMethod = PaymentMethod.cash,
    String notes = '',
    List<String> attachmentPaths = const [],
    String? department,
    String? staffId,
    String clinicId = 'main_clinic',
  }) {
    return Expense(
      id: const Uuid().v4(),
      description: description,
      amount: amount,
      date: date,
      category: category,
      paymentMethod: paymentMethod,
      notes: notes,
      attachmentPaths: attachmentPaths,
      department: department,
      staffId: staffId,
      clinicId: clinicId,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'description': description,
      'amount': amount,
      'date': date.toIso8601String(),
      'category': category.index,
      'paymentMethod': paymentMethod.index,
      'notes': notes,
      'attachmentPaths': attachmentPaths,
      'department': department,
      'staffId': staffId,
      'clinicId': clinicId,
    };
  }

  factory Expense.fromMap(Map<String, dynamic> map) {
    return Expense(
      id: map['id'],
      description: map['description'],
      amount: (map['amount'] as num).toDouble(),
      date: DateTime.parse(map['date']),
      category: ExpenseCategory.values[map['category']],
      paymentMethod: PaymentMethod.values[map['paymentMethod'] ?? 0],
      notes: map['notes'] ?? '',
      attachmentPaths: List<String>.from(map['attachmentPaths'] ?? []),
      department: map['department'],
      staffId: map['staffId'],
      clinicId: map['clinicId'] ?? 'main_clinic',
    );
  }

  Expense copyWith({
    String? description,
    double? amount,
    DateTime? date,
    ExpenseCategory? category,
    PaymentMethod? paymentMethod,
    String? notes,
    List<String>? attachmentPaths,
    String? department,
    String? staffId,
    String? clinicId,
  }) {
    return Expense(
      id: id,
      description: description ?? this.description,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      category: category ?? this.category,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      notes: notes ?? this.notes,
      attachmentPaths: attachmentPaths ?? this.attachmentPaths,
      department: department ?? this.department,
      staffId: staffId ?? this.staffId,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
