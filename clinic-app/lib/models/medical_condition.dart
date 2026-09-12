class MedicalCondition {
  final String id;
  final String name;
  final String category; // e.g., 'Chronic', 'Allergy', 'Surgery'
  final String? imagePath;
  final bool isLocked;
  final String clinicId;

  MedicalCondition({
    required this.id,
    required this.name,
    this.category = 'General',
    this.imagePath,
    this.isLocked = false,
    this.clinicId = 'global',
  });

  factory MedicalCondition.fromJson(Map<String, dynamic> json) {
    return MedicalCondition(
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

  MedicalCondition copyWith({
    String? id,
    String? name,
    String? category,
    String? imagePath,
    bool? isLocked,
    String? clinicId,
  }) {
    return MedicalCondition(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      imagePath: imagePath ?? this.imagePath,
      isLocked: isLocked ?? this.isLocked,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
