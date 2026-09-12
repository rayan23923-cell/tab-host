class PharmacyDrug {
  final String id;
  final String name;
  final String category; // Antibiotic, Analgesic, etc.
  final String formCategory; // Tablet, Syrup, Injection, Cream, etc.
  final String? batchNumber;
  final DateTime? expirationDate;
  final int quantity;
  final double purchasePrice;
  final double sellingPrice;
  final String? barcode;
  final String? imagePath;
  final String? supplierId;
  final String? manufacturer;
  final String? box;
  final String? boxPosition;
  final int lowStockThreshold;
  final String? code; // National ID
  final String? strength;
  final String? usageAr; // Arabic Usage Instructions
  final String clinicId;

  PharmacyDrug({
    required this.id,
    required this.name,
    required this.category,
    required this.formCategory,
    this.batchNumber,
    this.expirationDate,
    this.quantity = 0,
    this.purchasePrice = 0.0,
    this.sellingPrice = 0.0,
    this.barcode,
    this.manufacturer,
    this.box,
    this.boxPosition,
    this.lowStockThreshold = 10,
    this.imagePath,
    this.supplierId,
    this.code,
    this.strength,
    this.usageAr,
    this.clinicId = 'main_clinic',
  });

  bool get isExpired => expirationDate != null && expirationDate!.isBefore(DateTime.now());
  
  bool get isExpiringSoon {
    if (expirationDate == null) return false;
    final now = DateTime.now();
    final difference = expirationDate!.difference(now).inDays;
    return difference >= 0 && difference <= 60; // Warn if expiring within 60 days
  }

  bool get isLowStock => quantity <= lowStockThreshold;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'formCategory': formCategory,
      'batchNumber': batchNumber,
      'expirationDate': expirationDate?.toIso8601String(),
      'quantity': quantity,
      'purchasePrice': purchasePrice,
      'sellingPrice': sellingPrice,
      'barcode': barcode,
      'manufacturer': manufacturer,
      'box': box,
      'boxPosition': boxPosition,
      'lowStockThreshold': lowStockThreshold,
      'imagePath': imagePath,
      'supplierId': supplierId,
      'code': code,
      'strength': strength,
      'usageAr': usageAr,
      'clinicId': clinicId,
    };
  }

  factory PharmacyDrug.fromMap(Map<String, dynamic> map) {
    return PharmacyDrug(
      id: map['id'],
      name: map['name'],
      category: map['category'] ?? 'Other',
      formCategory: map['formCategory'] ?? map['type'] ?? 'Other',
      batchNumber: map['batchNumber'],
      expirationDate: map['expirationDate'] != null ? DateTime.parse(map['expirationDate']) : null,
      quantity: map['quantity'] ?? 0,
      purchasePrice: (map['purchasePrice'] as num?)?.toDouble() ?? 0.0,
      sellingPrice: (map['sellingPrice'] as num?)?.toDouble() ?? 0.0,
      barcode: map['barcode'],
      manufacturer: map['manufacturer'],
      box: map['box'],
      boxPosition: map['boxPosition'],
      lowStockThreshold: map['lowStockThreshold'] ?? 10,
      imagePath: map['imagePath'],
      supplierId: map['supplierId'],
      code: map['code'] ?? map['national_id'], // National ID
      strength: map['strength'],
      usageAr: map['usageAr'] ?? map['usage_ar'],
      clinicId: map['clinicId'] ?? 'main_clinic',
    );
  }

  PharmacyDrug copyWith({
    String? name,
    String? category,
    String? formCategory,
    String? batchNumber,
    DateTime? expirationDate,
    int? quantity,
    double? purchasePrice,
    double? sellingPrice,
    String? barcode,
    String? manufacturer,
    String? box,
    String? boxPosition,
    int? lowStockThreshold,
    String? imagePath,
    String? supplierId,
    String? code,
    String? strength,
    String? usageAr,
    String? clinicId,
  }) {
    return PharmacyDrug(
      id: id,
      name: name ?? this.name,
      category: category ?? this.category,
      formCategory: formCategory ?? this.formCategory,
      batchNumber: batchNumber ?? this.batchNumber,
      expirationDate: expirationDate ?? this.expirationDate,
      quantity: quantity ?? this.quantity,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      barcode: barcode ?? this.barcode,
      manufacturer: manufacturer ?? this.manufacturer,
      box: box ?? this.box,
      boxPosition: boxPosition ?? this.boxPosition,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      imagePath: imagePath ?? this.imagePath,
      supplierId: supplierId ?? this.supplierId,
      code: code ?? this.code,
      strength: strength ?? this.strength,
      usageAr: usageAr ?? this.usageAr,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
