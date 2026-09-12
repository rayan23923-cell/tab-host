class LabGroup {
  final String id;
  final String name;
  final String type; // 'group' or 'offer'
  final List<String> testIds;
  final double price; // 0.0 for groups
  final String description;
  final String clinicId;

  const LabGroup({
    required this.id,
    required this.name,
    required this.type,
    required this.testIds,
    this.price = 0.0,
    this.description = '',
    this.clinicId = 'global',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'testIds': testIds,
      'price': price,
      'description': description,
      'clinicId': clinicId,
    };
  }

  factory LabGroup.fromMap(Map<String, dynamic> map) {
    return LabGroup(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      type: map['type'] ?? 'group',
      testIds: List<String>.from(map['testIds'] ?? []),
      price: (map['price'] ?? 0.0).toDouble(),
      description: map['description'] ?? '',
      clinicId: map['clinicId'] ?? 'global',
    );
  }

  LabGroup copyWith({
    String? id,
    String? name,
    String? type,
    List<String>? testIds,
    double? price,
    String? description,
    String? clinicId,
  }) {
    return LabGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      testIds: testIds ?? this.testIds,
      price: price ?? this.price,
      description: description ?? this.description,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
