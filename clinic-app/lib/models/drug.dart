class Drug {
  final String id;
  final String name;
  final String instructions;
  final String category;
  final List<String> allergyTags;
  final bool isPregnancyWarning;
  final String clinicId;

  Drug({
    required this.id,
    required this.name,
    this.instructions = '',
    this.category = '',
    this.allergyTags = const [],
    this.isPregnancyWarning = false,
    this.clinicId = 'global',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'instructions': instructions,
    'category': category,
    'allergyTags': allergyTags,
    'isPregnancyWarning': isPregnancyWarning,
    'clinicId': clinicId,
  };

  factory Drug.fromJson(Map<String, dynamic> json) => Drug(
    id: json['id'],
    name: json['name'],
    instructions: json['instructions'] ?? '',
    category: json['category'] ?? '',
    allergyTags: List<String>.from(json['allergyTags'] ?? []),
    isPregnancyWarning: json['isPregnancyWarning'] ?? false,
    clinicId: json['clinicId'] ?? 'global',
  );

  Drug copyWith({
    String? name,
    String? instructions,
    String? category,
    List<String>? allergyTags,
    bool? isPregnancyWarning,
    String? clinicId,
  }) {
    return Drug(
      id: id,
      name: name ?? this.name,
      instructions: instructions ?? this.instructions,
      category: category ?? this.category,
      allergyTags: allergyTags ?? this.allergyTags,
      isPregnancyWarning: isPregnancyWarning ?? this.isPregnancyWarning,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
