class StockMaterial {
  final String id;
  final String name;
  final int quantity;
  final double price;
  final DateTime? expirationDate;
  final String clinicId;
  final int lowStockThreshold;
  final bool notifyOnExpiration;

  StockMaterial({
    required this.id,
    required this.name,
    this.quantity = 0,
    this.price = 0.0,
    this.expirationDate,
    this.clinicId = 'main_clinic',
    this.lowStockThreshold = 5,
    this.notifyOnExpiration = true,
  });

  bool get isLowStock => quantity <= lowStockThreshold;
  bool get isExpired => expirationDate != null && expirationDate!.isBefore(DateTime.now());
  bool get isExpiringSoon {
    if (expirationDate == null) return false;
    final now = DateTime.now();
    final difference = expirationDate!.difference(now).inDays;
    return difference >= 0 && difference <= 30; // Warn if expiring within 30 days
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'quantity': quantity,
    'price': price,
    'expirationDate': expirationDate?.toIso8601String(),
    'clinicId': clinicId,
    'lowStockThreshold': lowStockThreshold,
    'notifyOnExpiration': notifyOnExpiration,
  };

  factory StockMaterial.fromJson(Map<String, dynamic> json) => StockMaterial(
    id: json['id'],
    name: json['name'],
    quantity: json['quantity'] ?? 0,
    price: (json['price'] as num?)?.toDouble() ?? 0.0,
    expirationDate: json['expirationDate'] != null ? DateTime.parse(json['expirationDate']) : null,
    clinicId: json['clinicId'] ?? 'main_clinic',
    lowStockThreshold: json['lowStockThreshold'] ?? 5,
    notifyOnExpiration: json['notifyOnExpiration'] ?? true,
  );

  StockMaterial copyWith({
    String? name,
    int? quantity,
    double? price,
    DateTime? expirationDate,
    String? clinicId,
    int? lowStockThreshold,
    bool? notifyOnExpiration,
  }) {
    return StockMaterial(
      id: id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      price: price ?? this.price,
      expirationDate: expirationDate ?? this.expirationDate,
      clinicId: clinicId ?? this.clinicId,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      notifyOnExpiration: notifyOnExpiration ?? this.notifyOnExpiration,
    );
  }
}
