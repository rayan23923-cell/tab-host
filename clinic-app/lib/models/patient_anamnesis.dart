class PatientAnamnesis {
  final String conditionId;
  final String conditionName;
  final String notes;
  final DateTime dateAdded;

  PatientAnamnesis({
    required this.conditionId,
    required this.conditionName,
    this.notes = '',
    required this.dateAdded,
  });

  factory PatientAnamnesis.fromJson(Map<String, dynamic> json) {
    return PatientAnamnesis(
      conditionId: json['conditionId'],
      conditionName: json['conditionName'] ?? '',
      notes: json['notes'] ?? '',
      dateAdded: DateTime.parse(json['dateAdded']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'conditionId': conditionId,
      'conditionName': conditionName,
      'notes': notes,
      'dateAdded': dateAdded.toIso8601String(),
    };
  }

  PatientAnamnesis copyWith({
    String? conditionId,
    String? conditionName,
    String? notes,
    DateTime? dateAdded,
  }) {
    return PatientAnamnesis(
      conditionId: conditionId ?? this.conditionId,
      conditionName: conditionName ?? this.conditionName,
      notes: notes ?? this.notes,
      dateAdded: dateAdded ?? this.dateAdded,
    );
  }
}
