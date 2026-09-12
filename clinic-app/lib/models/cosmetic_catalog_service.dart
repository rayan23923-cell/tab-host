import 'cosmetic_service.dart';
import 'package:uuid/uuid.dart';

class CosmeticCatalogService {
  final String id;
  final String name;
  final CosmeticServiceType type;
  final double price; // Price for the customer
  final double cost;  // Cost for the clinic
  final double doctorPercentage;

  CosmeticCatalogService({
    required this.id,
    required this.name,
    required this.type,
    required this.price,
    required this.cost,
    this.doctorPercentage = 0.0,
  });

  CosmeticCatalogService.create({
    required this.name,
    required this.type,
    required this.price,
    required this.cost,
    this.doctorPercentage = 0.0,
  }) : id = const Uuid().v4();

  double get income => price - cost;
  double get doctorIncome => income * (doctorPercentage / 100);
  double get netIncome => income - doctorIncome;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'price': price,
    'cost': cost,
    'doctorPercentage': doctorPercentage,
  };

  factory CosmeticCatalogService.fromJson(Map<String, dynamic> json) => CosmeticCatalogService(
    id: json['id'],
    name: json['name'],
    type: CosmeticServiceType.values.byName(json['type']),
    price: (json['price'] as num).toDouble(),
    cost: (json['cost'] as num).toDouble(),
    doctorPercentage: (json['doctorPercentage'] as num? ?? 0.0).toDouble(),
  );

  CosmeticCatalogService copyWith({
    String? name,
    CosmeticServiceType? type,
    double? price,
    double? cost,
    double? doctorPercentage,
  }) {
    return CosmeticCatalogService(
      id: id,
      name: name ?? this.name,
      type: type ?? this.type,
      price: price ?? this.price,
      cost: cost ?? this.cost,
      doctorPercentage: doctorPercentage ?? this.doctorPercentage,
    );
  }
}
