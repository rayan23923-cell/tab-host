/// What the pharmacy owes one supplier: deliveries bought on credit less the payments made.
class SupplierAccount {
  final String supplierId;
  final String name;
  final String? phone;
  final double balance;
  final double creditPurchases;
  final double paid;
  final DateTime? lastActivity;

  const SupplierAccount({
    required this.supplierId,
    required this.name,
    this.phone,
    this.balance = 0,
    this.creditPurchases = 0,
    this.paid = 0,
    this.lastActivity,
  });

  factory SupplierAccount.fromMap(Map<String, dynamic> m) => SupplierAccount(
        supplierId: m['supplierId'] as String,
        name: m['name'] as String? ?? '',
        phone: m['phone'] as String?,
        balance: (m['balance'] as num?)?.toDouble() ?? 0,
        creditPurchases: (m['creditPurchases'] as num?)?.toDouble() ?? 0,
        paid: (m['paid'] as num?)?.toDouble() ?? 0,
        lastActivity: DateTime.tryParse(m['lastActivity']?.toString() ?? '')?.toLocal(),
      );

  Map<String, dynamic> toMap() => {
        'supplierId': supplierId,
        'name': name,
        'phone': phone,
        'balance': balance,
        'creditPurchases': creditPurchases,
        'paid': paid,
        'lastActivity': lastActivity?.toUtc().toIso8601String(),
      };

  SupplierAccount withDetails({required String name, String? phone}) => SupplierAccount(
        supplierId: supplierId, name: name, phone: phone, balance: balance,
        creditPurchases: creditPurchases, paid: paid, lastActivity: lastActivity,
      );

  SupplierAccount withPayment(double amount) => SupplierAccount(
        supplierId: supplierId, name: name, phone: phone, balance: balance - amount,
        creditPurchases: creditPurchases, paid: paid + amount, lastActivity: DateTime.now(),
      );
}

/// Money through the drawer during a shift.
class ShiftSummary {
  final int salesCount;
  final double cashSales;
  final double cardSales;
  final double creditSales;
  final double cashReturns;
  final double otherReturns;
  final double customerPayments;
  final double supplierPaymentsCash;
  final double cashPurchases;
  final double expectedCash;

  const ShiftSummary({
    this.salesCount = 0,
    this.cashSales = 0,
    this.cardSales = 0,
    this.creditSales = 0,
    this.cashReturns = 0,
    this.otherReturns = 0,
    this.customerPayments = 0,
    this.supplierPaymentsCash = 0,
    this.cashPurchases = 0,
    this.expectedCash = 0,
  });

  factory ShiftSummary.fromMap(Map<String, dynamic> m) {
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0;
    return ShiftSummary(
      salesCount: (m['salesCount'] as num?)?.toInt() ?? 0,
      cashSales: d('cashSales'),
      cardSales: d('cardSales'),
      creditSales: d('creditSales'),
      cashReturns: d('cashReturns'),
      otherReturns: d('otherReturns'),
      customerPayments: d('customerPayments'),
      supplierPaymentsCash: d('supplierPaymentsCash'),
      cashPurchases: d('cashPurchases'),
      expectedCash: d('expectedCash'),
    );
  }

  double get totalSales => cashSales + cardSales + creditSales;
}

/// A cash drawer shift ("الوردية").
class PharmacyShift {
  final String id;
  final DateTime openedAt;
  final String? openedBy;
  final double openingCash;
  final DateTime? closedAt;
  final String? closedBy;
  final double? countedCash;
  final double? expectedCash;
  /// Counted less expected: negative is a shortage.
  final double? difference;
  final String? notes;
  final ShiftSummary summary;

  const PharmacyShift({
    required this.id,
    required this.openedAt,
    this.openedBy,
    this.openingCash = 0,
    this.closedAt,
    this.closedBy,
    this.countedCash,
    this.expectedCash,
    this.difference,
    this.notes,
    this.summary = const ShiftSummary(),
  });

  bool get isOpen => closedAt == null;

  factory PharmacyShift.fromMap(Map<String, dynamic> m) => PharmacyShift(
        id: m['id'] as String,
        openedAt: DateTime.tryParse('${m['openedAt']}')?.toLocal() ?? DateTime.now(),
        openedBy: m['openedBy'] as String?,
        openingCash: (m['openingCash'] as num?)?.toDouble() ?? 0,
        closedAt: DateTime.tryParse(m['closedAt']?.toString() ?? '')?.toLocal(),
        closedBy: m['closedBy'] as String?,
        countedCash: (m['countedCash'] as num?)?.toDouble(),
        expectedCash: (m['expectedCash'] as num?)?.toDouble(),
        difference: (m['difference'] as num?)?.toDouble(),
        notes: m['notes'] as String?,
        summary: m['summary'] is Map ? ShiftSummary.fromMap(Map<String, dynamic>.from(m['summary'] as Map)) : const ShiftSummary(),
      );
}

/// How one item sold over a period, worked out on the device from its transactions.
class ItemStats {
  final String drugId;
  final String name;
  /// Units sold less units returned.
  int units = 0;
  double revenue = 0;
  double cost = 0;
  DateTime? lastSale;

  ItemStats(this.drugId, this.name);

  double get profit => revenue - cost;
}
