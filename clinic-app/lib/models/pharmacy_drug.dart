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
  final String? genericName;
  /// How many sellable units (strips, ampoules...) make one pack. Stock is counted in units.
  final int unitsPerPack;
  /// Name of one unit, e.g. "شريط". Null when the drug is only sold by the pack.
  final String? unitName;
  /// Price of one unit; null means sellingPrice / unitsPerPack.
  final double? unitPrice;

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
    this.genericName,
    this.unitsPerPack = 1,
    this.unitName,
    this.unitPrice,
  });

  double get effectiveUnitPrice => unitPrice ?? (unitsPerPack > 0 ? sellingPrice / unitsPerPack : sellingPrice);

  bool get soldByUnit => unitsPerPack > 1;

  /// Whole packs in stock.
  int get packs => unitsPerPack > 0 ? quantity ~/ unitsPerPack : quantity;

  /// Loose units left over after whole packs.
  int get looseUnits => unitsPerPack > 0 ? quantity % unitsPerPack : 0;

  bool get isOutOfStock => quantity <= 0;

  bool get isExpired => expirationDate != null && expirationDate!.isBefore(DateTime.now());
  
  bool get isExpiringSoon {
    if (expirationDate == null) return false;
    final now = DateTime.now();
    final difference = expirationDate!.difference(now).inDays;
    return difference >= 0 && difference <= 60; // Warn if expiring within 60 days
  }

  /// [lowStockThreshold] is in packs.
  bool get isLowStock => packs <= lowStockThreshold;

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
      'genericName': genericName,
      'unitsPerPack': unitsPerPack,
      'unitName': unitName,
      'unitPrice': unitPrice,
    };
  }

  factory PharmacyDrug.fromMap(Map<String, dynamic> map) {
    return PharmacyDrug(
      id: map['id'],
      name: map['name'],
      category: map['category'] ?? 'Other',
      formCategory: map['formCategory'] ?? map['type'] ?? 'Other',
      batchNumber: map['batchNumber'],
      expirationDate: map['expirationDate'] != null ? DateTime.tryParse(map['expirationDate'].toString()) : null,
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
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
      genericName: map['genericName'],
      unitsPerPack: (map['unitsPerPack'] as num?)?.toInt() ?? 1,
      unitName: map['unitName'],
      unitPrice: (map['unitPrice'] as num?)?.toDouble(),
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
    String? genericName,
    int? unitsPerPack,
    String? unitName,
    double? unitPrice,
    bool clearUnitPrice = false,
    bool clearSupplier = false,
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
      supplierId: clearSupplier ? null : (supplierId ?? this.supplierId),
      code: code ?? this.code,
      strength: strength ?? this.strength,
      usageAr: usageAr ?? this.usageAr,
      clinicId: clinicId ?? this.clinicId,
      genericName: genericName ?? this.genericName,
      unitsPerPack: unitsPerPack ?? this.unitsPerPack,
      unitName: unitName ?? this.unitName,
      unitPrice: clearUnitPrice ? null : (unitPrice ?? this.unitPrice),
    );
  }
}
