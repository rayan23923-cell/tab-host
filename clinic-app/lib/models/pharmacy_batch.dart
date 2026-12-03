/// One delivery of a drug, with its own batch number, expiry date, remaining quantity (in units)
/// and purchase price (per pack). Mirrors clinic-system's `PharmacyBatchResponse`.
class PharmacyBatch {
  final String id;
  final String drugId;
  final String? batchNumber;
  final DateTime? expiryDate;
  final int quantity;
  final int initialQuantity;
  final double purchasePrice;
  final String? supplierId;
  final String? invoiceNumber;
  final DateTime? receivedAt;

  PharmacyBatch({
    required this.id,
    required this.drugId,
    this.batchNumber,
    this.expiryDate,
    required this.quantity,
    required this.initialQuantity,
    required this.purchasePrice,
    this.supplierId,
    this.invoiceNumber,
    this.receivedAt,
  });

  bool get isExpired {
    if (expiryDate == null) return false;
    final today = DateTime.now();
    return expiryDate!.isBefore(DateTime(today.year, today.month, today.day));
  }

  int? get daysToExpiry {
    if (expiryDate == null) return null;
    final today = DateTime.now();
    return expiryDate!.difference(DateTime(today.year, today.month, today.day)).inDays;
  }

  factory PharmacyBatch.fromMap(Map<String, dynamic> map) => PharmacyBatch(
        id: map['id'],
        drugId: map['drugId'],
        batchNumber: map['batchNumber'],
        expiryDate: map['expiryDate'] != null ? DateTime.tryParse(map['expiryDate']) : null,
        quantity: (map['quantity'] as num?)?.toInt() ?? 0,
        initialQuantity: (map['initialQuantity'] as num?)?.toInt() ?? 0,
        purchasePrice: (map['purchasePrice'] as num?)?.toDouble() ?? 0,
        supplierId: map['supplierId'],
        invoiceNumber: map['invoiceNumber'],
        receivedAt: map['receivedAt'] != null ? DateTime.tryParse(map['receivedAt']) : null,
      );
}

class ExpiringBatch {
  final PharmacyBatch batch;
  final String drugName;
  ExpiringBatch(this.batch, this.drugName);

  factory ExpiringBatch.fromMap(Map<String, dynamic> map) =>
      ExpiringBatch(PharmacyBatch.fromMap(Map<String, dynamic>.from(map['batch'])), map['drugName'] ?? '');
}

/// One change to stock. [quantityDelta] is positive for stock coming in.
class StockMovement {
  final String id;
  final String drugId;
  final String? batchId;
  /// opening, receive, sale, return, adjust, dispose
  final String type;
  final int quantityDelta;
  final double? unitCost;
  final double? unitPrice;
  final String? reason;
  final String? referenceId;
  final String? userName;
  final DateTime createdAt;

  StockMovement({
    required this.id,
    required this.drugId,
    this.batchId,
    required this.type,
    required this.quantityDelta,
    this.unitCost,
    this.unitPrice,
    this.reason,
    this.referenceId,
    this.userName,
    required this.createdAt,
  });

  factory StockMovement.fromMap(Map<String, dynamic> map) => StockMovement(
        id: map['id'],
        drugId: map['drugId'],
        batchId: map['batchId'],
        type: map['type'] ?? 'adjust',
        quantityDelta: (map['quantityDelta'] as num?)?.toInt() ?? 0,
        unitCost: (map['unitCost'] as num?)?.toDouble(),
        unitPrice: (map['unitPrice'] as num?)?.toDouble(),
        reason: map['reason'],
        referenceId: map['referenceId'],
        userName: map['userName'],
        createdAt: DateTime.tryParse(map['createdAt'] ?? '')?.toLocal() ?? DateTime.now(),
      );
}

class PharmacySalesSummary {
  final int salesCount;
  final double salesTotal;
  final double discountTotal;
  final double costTotal;
  final int returnsCount;
  final double returnsTotal;
  final double netSales;
  final double grossProfit;
  final double purchasesTotal;
  final double disposedCost;

  PharmacySalesSummary({
    required this.salesCount,
    required this.salesTotal,
    required this.discountTotal,
    required this.costTotal,
    required this.returnsCount,
    required this.returnsTotal,
    required this.netSales,
    required this.grossProfit,
    required this.purchasesTotal,
    required this.disposedCost,
  });

  factory PharmacySalesSummary.fromMap(Map<String, dynamic> m) {
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0;
    return PharmacySalesSummary(
      salesCount: (m['salesCount'] as num?)?.toInt() ?? 0,
      salesTotal: d('salesTotal'),
      discountTotal: d('discountTotal'),
      costTotal: d('costTotal'),
      returnsCount: (m['returnsCount'] as num?)?.toInt() ?? 0,
      returnsTotal: d('returnsTotal'),
      netSales: d('netSales'),
      grossProfit: d('grossProfit'),
      purchasesTotal: d('purchasesTotal'),
      disposedCost: d('disposedCost'),
    );
  }
}

/// One line of a delivery being received.
class ReceiveLineDraft {
  final String drugId;
  final String drugName;
  final String? batchNumber;
  final DateTime? expiryDate;
  /// In packs, as typed; converted to units when sent.
  final int packs;
  /// Extra loose units (strips) on top of the packs.
  final int looseUnits;
  final double purchasePrice;
  final double? sellingPrice;

  ReceiveLineDraft({
    required this.drugId,
    required this.drugName,
    this.batchNumber,
    this.expiryDate,
    required this.packs,
    this.looseUnits = 0,
    required this.purchasePrice,
    this.sellingPrice,
  });
}
