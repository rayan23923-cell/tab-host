/// A customer the pharmacy sells to on credit ("آجل"), with what they owe.
class PharmacyCustomer {
  final String id;
  final String name;
  final String? phone;
  final String? notes;
  final double? creditLimit;
  final double balance;
  final DateTime? lastActivity;
  /// Loyalty points the customer can spend.
  final int points;

  const PharmacyCustomer({
    required this.id,
    required this.name,
    this.phone,
    this.notes,
    this.creditLimit,
    this.balance = 0,
    this.lastActivity,
    this.points = 0,
  });

  bool get overLimit => creditLimit != null && balance > creditLimit!;

  factory PharmacyCustomer.fromMap(Map<String, dynamic> m) => PharmacyCustomer(
        id: m['id'] as String,
        name: m['name'] as String? ?? '',
        phone: m['phone'] as String?,
        notes: m['notes'] as String?,
        creditLimit: (m['creditLimit'] as num?)?.toDouble(),
        balance: (m['balance'] as num?)?.toDouble() ?? 0,
        lastActivity: DateTime.tryParse(m['lastActivity']?.toString() ?? '')?.toLocal(),
        points: (m['points'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'notes': notes,
        'creditLimit': creditLimit,
        'balance': balance,
        'lastActivity': lastActivity?.toUtc().toIso8601String(),
        'points': points,
      };
}

/// One line of a customer's account: a credit sale (+), a return (-) or a payment (-).
class CustomerStatementEntry {
  final String type;
  final String id;
  final DateTime date;
  final double amount;
  final String? invoiceNumber;
  final String? note;

  const CustomerStatementEntry({required this.type, required this.id, required this.date, required this.amount, this.invoiceNumber, this.note});

  factory CustomerStatementEntry.fromMap(Map<String, dynamic> m) => CustomerStatementEntry(
        type: m['type'] as String? ?? '',
        id: m['id'] as String? ?? '',
        date: DateTime.tryParse(m['date']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        invoiceNumber: m['invoiceNumber']?.toString(),
        note: m['note'] as String?,
      );
}
