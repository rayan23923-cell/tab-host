class PharmacyCartItem {
  final String drugId;
  final String drugName;
  final int quantity;
  final double pricePerUnit;

  PharmacyCartItem({
    required this.drugId,
    required this.drugName,
    required this.quantity,
    required this.pricePerUnit,
  });

  double get subtotal => quantity * pricePerUnit;
}
