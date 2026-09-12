class PharmacySupplier {
  final String id;
  final String name;
  final String? contactNumber;
  final String? email;
  final String? address;
  final String? notes;

  PharmacySupplier({
    required this.id,
    required this.name,
    this.contactNumber,
    this.email,
    this.address,
    this.notes,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'contactNumber': contactNumber,
      'email': email,
      'address': address,
      'notes': notes,
    };
  }

  factory PharmacySupplier.fromMap(Map<String, dynamic> map) {
    return PharmacySupplier(
      id: map['id'],
      name: map['name'],
      contactNumber: map['contactNumber'],
      email: map['email'],
      address: map['address'],
      notes: map['notes'],
    );
  }

  PharmacySupplier copyWith({
    String? name,
    String? contactNumber,
    String? email,
    String? address,
    String? notes,
  }) {
    return PharmacySupplier(
      id: id,
      name: name ?? this.name,
      contactNumber: contactNumber ?? this.contactNumber,
      email: email ?? this.email,
      address: address ?? this.address,
      notes: notes ?? this.notes,
    );
  }
}
