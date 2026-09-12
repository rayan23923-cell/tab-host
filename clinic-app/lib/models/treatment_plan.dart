import 'package:uuid/uuid.dart';

class ServicePerformed {
  final String name;
  final double cost; // Price to patient
  final double expense; // Clinic cost
  final double doctorPercentage; // 0-100
  final String? toothId; // Associated tooth if specific

  ServicePerformed({
    required this.name, 
    required this.cost, 
    this.expense = 0.0,
    this.doctorPercentage = 0.0,
    this.toothId
  });

  double get income => cost - expense;
  double get doctorShare => income * (doctorPercentage / 100);
  double get netIncome => income - doctorShare;

  Map<String, dynamic> toJson() => {
    'name': name,
    'cost': cost,
    'expense': expense,
    'doctorPercentage': doctorPercentage,
    'toothId': toothId,
  };

  factory ServicePerformed.fromJson(Map<String, dynamic> json) => ServicePerformed(
    name: json['name'],
    cost: (json['cost'] as num).toDouble(),
    expense: (json['expense'] as num?)?.toDouble() ?? 0.0,
    doctorPercentage: (json['doctorPercentage'] as num?)?.toDouble() ?? 0.0,
    toothId: json['toothId'],
  );
}

class Payment {
  final double amount;
  final DateTime date;
  final String? currency; // 'IQD' or 'USD'
  final double? exchangeRate;
  final double? originalAmount; // The amount in the original currency if USD

  Payment({
    required this.amount, 
    required this.date, 
    this.currency, 
    this.exchangeRate,
    this.originalAmount,
  });

  Map<String, dynamic> toJson() => {
    'amount': amount,
    'date': date.toIso8601String(),
    'currency': currency,
    'exchangeRate': exchangeRate,
    'originalAmount': originalAmount,
  };

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
    amount: (json['amount'] as num).toDouble(),
    date: DateTime.parse(json['date']),
    currency: json['currency'],
    exchangeRate: (json['exchangeRate'] as num?)?.toDouble(),
    originalAmount: (json['originalAmount'] as num?)?.toDouble(),
  );
}

class TreatmentPlan {
  final String id;
  final String patientId;
  final String type; // e.g., 'Exo', 'Endo', 'Scaling', etc.
  final List<String> toothIds; // Associated tooth numbers (empty for general treatments)
  final String doctorName;
  final String? doctorId;
  final List<ServicePerformed> services;
  final double totalCost;
  final String notes;
  final List<Payment> payments;
  final DateTime date;

  TreatmentPlan({
    required this.id,
    required this.patientId,
    required this.type,
    this.toothIds = const [],
    required this.doctorName,
    this.doctorId,
    required this.services,
    required this.totalCost,
    required this.notes,
    required this.payments,
    required this.date,
  });

  double get totalPaid => payments.fold(0.0, (sum, p) => sum + p.amount);

  factory TreatmentPlan.create({
    required String patientId,
    required String type,
    List<String>? toothIds,
    required String doctorName,
    String? doctorId,
    required List<ServicePerformed> services,
    required double totalCost,
    required List<Payment> payments,
    required String notes,
  }) {
    return TreatmentPlan(
      id: const Uuid().v4(),
      patientId: patientId,
      type: type,
      toothIds: toothIds ?? [],
      doctorName: doctorName,
      doctorId: doctorId,
      services: services,
      totalCost: totalCost,
      payments: payments,
      notes: notes,
      date: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'patientId': patientId,
    'type': type,
    'toothIds': toothIds,
    'doctorName': doctorName,
    'doctorId': doctorId,
    'services': services.map((s) => s.toJson()).toList(),
    'totalCost': totalCost,
    'payments': payments.map((p) => p.toJson()).toList(),
    'notes': notes,
    'date': date.toIso8601String(),
  };

  factory TreatmentPlan.fromJson(Map<String, dynamic> json) => TreatmentPlan(
    id: json['id'],
    patientId: json['patientId'],
    type: json['type'],
    toothIds: List<String>.from(json['toothIds'] ?? (json['toothId'] != null ? [json['toothId']] : [])),
    doctorName: json['doctorName'] ?? 'Unknown',
    doctorId: json['doctorId'],
    services: (json['services'] as List<dynamic>?)
            ?.map((s) => ServicePerformed.fromJson(s))
            .toList() ??
        [],
    totalCost: (json['totalCost'] as num).toDouble(),
    payments: (json['payments'] as List<dynamic>?)
            ?.map((p) => Payment.fromJson(p))
            .toList() ??
        (json['paidAmount'] != null 
          ? [Payment(amount: (json['paidAmount'] as num).toDouble(), date: DateTime.parse(json['date']))]
          : []),
    notes: json['notes'] ?? '',
    date: DateTime.parse(json['date']),
  );
}
