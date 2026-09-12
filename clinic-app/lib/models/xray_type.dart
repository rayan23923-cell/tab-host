class XRayType {
  final String id;
  final String name;
  final String category; // e.g., Dental, Head & Neck, Spine
  final String modality; // e.g., 2D X-Ray, 3D CBCT, Fluoroscopy
  final List<String> views;
  final List<String> tags;
  final double basePrice;
  final double reportPrice;
  final Map<String, dynamic> inputRequired; // Using map for flexibility (tooth_selector, etc.)
  final String clinicId;

  const XRayType({
    required this.id,
    required this.name,
    required this.category,
    required this.modality,
    this.views = const [],
    this.tags = const [],
    this.basePrice = 0.0,
    this.reportPrice = 0.0,
    this.inputRequired = const {'type': 'none'},
    this.clinicId = 'global',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'modality': modality,
      'views': views,
      'tags': tags,
      'basePrice': basePrice,
      'reportPrice': reportPrice,
      'inputRequired': inputRequired,
      'clinicId': clinicId,
    };
  }

  factory XRayType.fromMap(Map<String, dynamic> map) {
    return XRayType(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      category: map['category'] ?? '',
      modality: map['modality'] ?? '',
      views: List<String>.from(map['views'] ?? []),
      tags: List<String>.from(map['tags'] ?? []),
      basePrice: (map['basePrice'] ?? 0.0).toDouble(),
      reportPrice: (map['reportPrice'] ?? 0.0).toDouble(),
      inputRequired: Map<String, dynamic>.from(map['inputRequired'] ?? {'type': 'none'}),
      clinicId: map['clinicId'] ?? 'global',
    );
  }

  XRayType copyWith({
    String? id,
    String? name,
    String? category,
    String? modality,
    List<String>? views,
    List<String>? tags,
    double? basePrice,
    double? reportPrice,
    Map<String, dynamic>? inputRequired,
    String? clinicId,
  }) {
    return XRayType(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      modality: modality ?? this.modality,
      views: views ?? this.views,
      tags: tags ?? this.tags,
      basePrice: basePrice ?? this.basePrice,
      reportPrice: reportPrice ?? this.reportPrice,
      inputRequired: inputRequired ?? this.inputRequired,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
