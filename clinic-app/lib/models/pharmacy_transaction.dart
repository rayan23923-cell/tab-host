enum TransactionType {
  sale,
  purchase,
  /// A customer return of (part of) a sale. Stored as "return" on the server.
  refund,
  /// Goods sent back to a supplier. Stored as "supplier_return".
  supplierReturn;

  String get wireName => switch (this) {
        TransactionType.refund => 'return',
        TransactionType.supplierReturn => 'supplier_return',
        _ => name,
      };

  static TransactionType fromWire(String? value) {
    if (value == 'return') return TransactionType.refund;
    if (value == 'supplier_return') return TransactionType.supplierReturn;
    return TransactionType.values.firstWhere((t) => t.name == value, orElse: () => TransactionType.sale);
  }
}

class PharmacyTransaction {
  final String id;
  final TransactionType type;
  final List<TransactionItem> items;
  final double totalAmount;
  final DateTime date;
  final String? customerName;
  final String? handledBy;
  final String clinicId;
  final double discount;
  /// What the sold stock cost (from batch purchase prices), for profit.
  final double costAmount;
  final String? paymentMethod;
  /// For a return: the id of the sale it returns.
  final String? referenceId;
  final String? invoiceNumber;
  /// For a credit sale (and its returns): the customer account it is charged to.
  final String? customerId;
  /// False while the sale waits on this device to reach the server.
  final bool synced;

  PharmacyTransaction({
    required this.id,
    required this.type,
    required this.items,
    required this.totalAmount,
    required this.date,
    this.customerName,
    this.handledBy,
    this.clinicId = 'main_clinic',
    this.discount = 0,
    this.costAmount = 0,
    this.paymentMethod,
    this.referenceId,
    this.invoiceNumber,
    this.customerId,
    this.synced = true,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'type': type.wireName,
      'items': items.map((i) => i.toMap()).toList(),
      'totalAmount': totalAmount,
      'date': date.toIso8601String(),
      'customerName': customerName,
      'handledBy': handledBy,
      'clinicId': clinicId,
      'discount': discount,
      'costAmount': costAmount,
      'paymentMethod': paymentMethod,
      'referenceId': referenceId,
      'invoiceNumber': invoiceNumber,
      'customerId': customerId,
      'synced': synced,
    };
  }

  factory PharmacyTransaction.fromMap(Map<String, dynamic> map) {
    return PharmacyTransaction(
      id: map['id'],
      type: TransactionType.fromWire(map['type'] as String?),
      items: ((map['items'] as List?) ?? const []).map((i) => TransactionItem.fromMap(Map<String, dynamic>.from(i as Map))).toList(),
      totalAmount: (map['totalAmount'] as num).toDouble(),
      date: DateTime.tryParse(map['date']?.toString() ?? '') ?? DateTime.now(),
      customerName: map['customerName'],
      handledBy: map['handledBy'],
      clinicId: map['clinicId'] ?? 'main_clinic',
      discount: (map['discount'] as num?)?.toDouble() ?? 0,
      costAmount: (map['costAmount'] as num?)?.toDouble() ?? 0,
      paymentMethod: map['paymentMethod'],
      referenceId: map['referenceId'],
      invoiceNumber: map['invoiceNumber']?.toString(),
      customerId: map['customerId'],
      synced: map['synced'] ?? true,
    );
  }

  PharmacyTransaction copyWith({
    String? id,
    TransactionType? type,
    List<TransactionItem>? items,
    double? totalAmount,
    DateTime? date,
    String? customerName,
    String? handledBy,
    String? clinicId,
    bool? synced,
  }) {
    return PharmacyTransaction(
      id: id ?? this.id,
      type: type ?? this.type,
      items: items ?? this.items,
      totalAmount: totalAmount ?? this.totalAmount,
      date: date ?? this.date,
      customerName: customerName ?? this.customerName,
      handledBy: handledBy ?? this.handledBy,
      clinicId: clinicId ?? this.clinicId,
      discount: discount,
      costAmount: costAmount,
      paymentMethod: paymentMethod,
      referenceId: referenceId,
      invoiceNumber: invoiceNumber,
      customerId: customerId,
      synced: synced ?? this.synced,
    );
  }
}

class TransactionItem {
  final String drugId;
  final String drugName;
  final int quantity;
  final double pricePerUnit;
  final double subtotal;

  /// For an item sold that is not in the catalog: drug, supplies, cosmetics, baby or other.
  final String? itemType;

  /// For an item not in the catalog: cost per unit if the seller knows it.
  final double? unitCost;

  /// For an item not in the catalog: a scanned barcode nothing matched.
  final String? barcode;

  TransactionItem({
    required this.drugId,
    required this.drugName,
    required this.quantity,
    required this.pricePerUnit,
    required this.subtotal,
    this.itemType,
    this.unitCost,
    this.barcode,
  });

  /// An item sold that is not in the catalog. Its id starts with [adHocPrefix].
  bool get isAdHoc => drugId.startsWith(adHocPrefix);

  static const adHocPrefix = 'adhoc-';

  Map<String, dynamic> toMap() {
    return {
      'drugId': drugId,
      'drugName': drugName,
      'quantity': quantity,
      'pricePerUnit': pricePerUnit,
      'subtotal': subtotal,
      if (isAdHoc) 'adHoc': true,
      if (itemType != null) 'itemType': itemType,
      if (unitCost != null) 'unitCost': unitCost,
      if (barcode != null) 'barcode': barcode,
    };
  }

  factory TransactionItem.fromMap(Map<String, dynamic> map) {
    return TransactionItem(
      drugId: map['drugId'] ?? '',
      drugName: map['drugName'] ?? '',
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
      pricePerUnit: (map['pricePerUnit'] as num?)?.toDouble() ?? 0,
      subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0,
      itemType: map['itemType'] as String?,
      unitCost: (map['unitCost'] as num?)?.toDouble(),
      barcode: map['barcode'] as String?,
    );
  }
}
