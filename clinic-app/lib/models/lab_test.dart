class LabTest {
  final String id;
  final String name;
  final String department;
  final String category; // Sub-section like "Kidney Function"
  final String sampleType;
  final String unit;
  
  // Normal Value
  final String normalRange; // General display string
  final String? normalRangeMale;
  final String? normalRangeFemale;

  // Panic Values (Numeric parsing might be needed later, storing as String for now)
  final String? panicLow;
  final String? panicHigh;
  
  final String? reagentType;
  final String? notes;
  final String? formula; // Mathematical relationship
  final String? description; // Additional clinical context
  final double price;
  final String clinicId;

  // Input Configuration
  final String inputType; // 'text', 'number', 'dropdown', 'range_select', 'multi_select'
  final List<String>? options;
  final String? defaultValue;
  final Map<String, String>? abnormalFindings; // Map option value to finding description

  const LabTest({
    required this.id,
    required this.name,
    required this.department,
    this.category = '',
    this.sampleType = '',
    this.unit = '',
    this.normalRange = '',
    this.normalRangeMale,
    this.normalRangeFemale,
    this.panicLow,
    this.panicHigh,
    this.reagentType,
    this.notes,
    this.formula,
    this.description,
    this.price = 0.0,
    this.inputType = 'text',
    this.options,
    this.defaultValue,
    this.abnormalFindings,
    this.clinicId = 'global',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'department': department,
      'category': category,
      'sampleType': sampleType,
      'unit': unit,
      'normalRange': normalRange,
      'normalRangeMale': normalRangeMale,
      'normalRangeFemale': normalRangeFemale,
      'panicLow': panicLow,
      'panicHigh': panicHigh,
      'reagentType': reagentType,
      'notes': notes,
      'formula': formula,
      'description': description,
      'price': price,
      'inputType': inputType,
      'options': options,
      'defaultValue': defaultValue,
      'abnormalFindings': abnormalFindings,
      'clinicId': clinicId,
    };
  }

  factory LabTest.fromMap(Map<String, dynamic> map) {
    return LabTest(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      department: map['department'] ?? '',
      category: map['category'] ?? '',
      sampleType: map['sampleType'] ?? '',
      unit: map['unit'] ?? '',
      normalRange: map['normalRange'] ?? '',
      normalRangeMale: map['normalRangeMale'],
      normalRangeFemale: map['normalRangeFemale'],
      panicLow: map['panicLow'],
      panicHigh: map['panicHigh'],
      reagentType: map['reagentType'],
      notes: map['notes'],
      formula: map['formula'],
      description: map['description'],
      price: (map['price'] ?? 0.0).toDouble(),
      inputType: map['inputType'] ?? 'text',
      options: map['options'] != null ? List<String>.from(map['options']) : null,
      defaultValue: map['defaultValue'],
      abnormalFindings: map['abnormalFindings'] != null ? Map<String, String>.from(map['abnormalFindings']) : null,
      clinicId: map['clinicId'] ?? 'global',
    );
  }

  LabTest copyWith({
    String? id,
    String? name,
    String? department,
    String? category,
    String? sampleType,
    String? unit,
    String? normalRange,
    String? normalRangeMale,
    String? normalRangeFemale,
    String? panicLow,
    String? panicHigh,
    String? reagentType,
    String? notes,
    String? formula,
    String? description,
    double? price,
    String? inputType,
    List<String>? options,
    String? defaultValue,
    Map<String, String>? abnormalFindings,
    String? clinicId,
  }) {
    return LabTest(
      id: id ?? this.id,
      name: name ?? this.name,
      department: department ?? this.department,
      category: category ?? this.category,
      sampleType: sampleType ?? this.sampleType,
      unit: unit ?? this.unit,
      normalRange: normalRange ?? this.normalRange,
      normalRangeMale: normalRangeMale ?? this.normalRangeMale,
      normalRangeFemale: normalRangeFemale ?? this.normalRangeFemale,
      panicLow: panicLow ?? this.panicLow,
      panicHigh: panicHigh ?? this.panicHigh,
      reagentType: reagentType ?? this.reagentType,
      notes: notes ?? this.notes,
      formula: formula ?? this.formula,
      description: description ?? this.description,
      price: price ?? this.price,
      inputType: inputType ?? this.inputType,
      options: options ?? this.options,
      defaultValue: defaultValue ?? this.defaultValue,
      abnormalFindings: abnormalFindings ?? this.abnormalFindings,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
