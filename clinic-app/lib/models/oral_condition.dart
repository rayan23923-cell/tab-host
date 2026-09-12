class OralCondition {
  final String id;
  final String name;
  final String category; // e.g., 'Soft Tissue', 'Teeth', 'Bone', 'Systemic-Oral'
  final String? imagePath;
  final bool isLocked;
  final String clinicId;

  OralCondition({
    required this.id,
    required this.name,
    this.category = 'General',
    this.imagePath,
    this.isLocked = false,
    this.clinicId = 'global',
  });

  factory OralCondition.fromJson(Map<String, dynamic> json) {
    return OralCondition(
      id: json['id'],
      name: json['name'],
      category: json['category'] ?? 'General',
      imagePath: json['imagePath'],
      isLocked: json['isLocked'] ?? false,
      clinicId: json['clinicId'] ?? 'global',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'imagePath': imagePath,
      'isLocked': isLocked,
      'clinicId': clinicId,
    };
  }

  OralCondition copyWith({
    String? id,
    String? name,
    String? category,
    String? imagePath,
    bool? isLocked,
    String? clinicId,
  }) {
    return OralCondition(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      imagePath: imagePath ?? this.imagePath,
      isLocked: isLocked ?? this.isLocked,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
