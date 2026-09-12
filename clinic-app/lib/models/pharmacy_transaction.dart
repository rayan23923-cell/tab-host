enum TransactionType { sale, purchase }

class PharmacyTransaction {
  final String id;
  final TransactionType type;
  final List<TransactionItem> items;
  final double totalAmount;
  final DateTime date;
  final String? customerName;
  final String? handledBy;
  final String clinicId;

  PharmacyTransaction({
    required this.id,
    required this.type,
    required this.items,
    required this.totalAmount,
    required this.date,
    this.customerName,
    this.handledBy,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'type': type.name,
      'items': items.map((i) => i.toMap()).toList(),
      'totalAmount': totalAmount,
      'date': date.toIso8601String(),
      'customerName': customerName,
      'handledBy': handledBy,
      'clinicId': clinicId,
    };
  }

  factory PharmacyTransaction.fromMap(Map<String, dynamic> map) {
    return PharmacyTransaction(
      id: map['id'],
      type: TransactionType.values.byName(map['type']),
      items: (map['items'] as List).map((i) => TransactionItem.fromMap(i)).toList(),
      totalAmount: (map['totalAmount'] as num).toDouble(),
      date: DateTime.parse(map['date']),
      customerName: map['customerName'],
      handledBy: map['handledBy'],
      clinicId: map['clinicId'] ?? 'main_clinic',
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
    );
  }
}

class TransactionItem {
  final String drugId;
  final String drugName;
  final int quantity;
  final double pricePerUnit;
  final double subtotal;

  TransactionItem({
    required this.drugId,
    required this.drugName,
    required this.quantity,
    required this.pricePerUnit,
    required this.subtotal,
  });

  Map<String, dynamic> toMap() {
    return {
      'drugId': drugId,
      'drugName': drugName,
      'quantity': quantity,
      'pricePerUnit': pricePerUnit,
      'subtotal': subtotal,
    };
  }

  factory TransactionItem.fromMap(Map<String, dynamic> map) {
    return TransactionItem(
      drugId: map['drugId'],
      drugName: map['drugName'],
      quantity: map['quantity'],
      pricePerUnit: (map['pricePerUnit'] as num).toDouble(),
      subtotal: (map['subtotal'] as num).toDouble(),
    );
  }
}
