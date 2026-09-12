import 'package:uuid/uuid.dart';

class Clinic {
  final String id;
  final String name;
  final String adminEmail;
  final String adminPassword; // Will be hashed
  final bool isActive;
  final DateTime createdAt;
  final String address;
  final String phone;
  final Map<String, dynamic> settings;

  Clinic({
    required this.id,
    required this.name,
    required this.adminEmail,
    required this.adminPassword,
    this.isActive = true,
    required this.createdAt,
    this.address = '',
    this.phone = '',
    this.settings = const {},
  });

  Clinic.create({
    required this.name,
    required this.adminEmail,
    required this.adminPassword,
    this.address = '',
    this.phone = '',
    this.settings = const {},
  })  : id = const Uuid().v4(),
        isActive = true,
        createdAt = DateTime.now();

  Clinic copyWith({
    String? name,
    String? adminEmail,
    String? adminPassword,
    bool? isActive,
    String? address,
    String? phone,
    Map<String, dynamic>? settings,
  }) {
    return Clinic(
      id: id,
      name: name ?? this.name,
      adminEmail: adminEmail ?? this.adminEmail,
      adminPassword: adminPassword ?? this.adminPassword,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      settings: settings ?? this.settings,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'adminEmail': adminEmail,
      'adminPassword': adminPassword,
      'isActive': isActive,
      'createdAt': createdAt.toIso8601String(),
      'address': address,
      'phone': phone,
      'settings': settings,
    };
  }

  factory Clinic.fromMap(Map<String, dynamic> map) {
    return Clinic(
      id: map['id'],
      name: map['name'],
      adminEmail: map['adminEmail'],
      adminPassword: map['adminPassword'],
      isActive: map['isActive'] ?? true,
      createdAt: DateTime.parse(map['createdAt']),
      address: map['address'] ?? '',
      phone: map['phone'] ?? '',
      settings: Map<String, dynamic>.from(map['settings'] ?? {}),
    );
  }
}
