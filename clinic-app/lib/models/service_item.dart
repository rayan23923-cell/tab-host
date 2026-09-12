import 'package:uuid/uuid.dart';

class ServiceItem {
  final String id;
  final String name;
  final double cost; // Price charged to patient
  final double expense; // Clinic's expense/cost
  final double doctorPercentage; // Doctor's share percentage
  final String clinicId;

  ServiceItem({
    required this.id,
    required this.name,
    required this.cost,
    this.expense = 0.0,
    this.doctorPercentage = 0.0,
    this.clinicId = 'global',
  });

  ServiceItem.create({
    required this.name,
    required this.cost,
    this.expense = 0.0,
    this.doctorPercentage = 0.0,
    this.clinicId = 'global',
  }) : id = const Uuid().v4();

  // Financial calculations
  double get income => cost - expense;
  double get doctorShare => income * (doctorPercentage / 100);
  double get netIncome => income - doctorShare;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'cost': cost,
      'expense': expense,
      'doctorPercentage': doctorPercentage,
      'clinicId': clinicId,
    };
  }

  factory ServiceItem.fromJson(Map<String, dynamic> json) {
    return ServiceItem(
      id: json['id'],
      name: json['name'],
      cost: (json['cost'] as num).toDouble(),
      expense: json['expense'] != null ? (json['expense'] as num).toDouble() : 0.0,
      doctorPercentage: json['doctorPercentage'] != null ? (json['doctorPercentage'] as num).toDouble() : 0.0,
      clinicId: json['clinicId'] ?? 'global',
    );
  }

  ServiceItem copyWith({
    String? name,
    double? cost,
    double? expense,
    double? doctorPercentage,
    String? clinicId,
  }) {
    return ServiceItem(
      id: id,
      name: name ?? this.name,
      cost: cost ?? this.cost,
      expense: expense ?? this.expense,
      doctorPercentage: doctorPercentage ?? this.doctorPercentage,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
