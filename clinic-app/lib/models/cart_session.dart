import 'pharmacy_transaction.dart';
import 'prescription.dart';

class CartSession {
  final String id;
  final String patientName;
  final List<TransactionItem> cart;
  final Prescription? originalPrescription;
  final DateTime createdAt;

  /// The saved (credit) customer this invoice was named after, if one was picked.
  final String? customerId;

  CartSession({
    required this.id,
    this.patientName = 'Walk-in Patient',
    required this.cart,
    this.originalPrescription,
    DateTime? createdAt,
    this.customerId,
  }) : createdAt = createdAt ?? DateTime.now();

  CartSession copyWith({
    String? patientName,
    List<TransactionItem>? cart,
    Prescription? originalPrescription,
    String? customerId,
    bool clearCustomer = false,
  }) {
    return CartSession(
      id: id,
      patientName: patientName ?? this.patientName,
      cart: cart ?? List.from(this.cart),
      originalPrescription: originalPrescription ?? this.originalPrescription,
      createdAt: createdAt,
      customerId: clearCustomer ? null : (customerId ?? this.customerId),
    );
  }
}
