import 'ticket_element.dart';

enum TicketTemplateType {
  hotspot,
  drugDescription,
  extraction,
  instruction,
  queueTicket,
  prescription,
  treatmentPlan,
}

class TicketTemplate {
  final String id;
  String name;
  final TicketTemplateType type;
  List<TicketElement> elements;
  final DateTime createdAt;
  DateTime updatedAt;
  final String clinicId;

  TicketTemplate({
    required this.id,
    required this.name,
    required this.type,
    required this.elements,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.clinicId = 'main_clinic',
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.index,
        'elements': elements.map((e) => e.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'clinicId': clinicId,
      };

  factory TicketTemplate.fromJson(Map<String, dynamic> json) {
    return TicketTemplate(
      id: json['id'],
      name: json['name'],
      type: TicketTemplateType.values[json['type']],
      elements: (json['elements'] as List)
          .map((e) => TicketElement.fromJson(e))
          .toList(),
      createdAt: DateTime.parse(json['createdAt']),
      updatedAt: DateTime.parse(json['updatedAt']),
      clinicId: json['clinicId'] ?? 'main_clinic',
    );
  }

  TicketTemplate copyWith({
    String? name,
    List<TicketElement>? elements,
    String? clinicId,
  }) {
    return TicketTemplate(
      id: id,
      name: name ?? this.name,
      type: type,
      elements: elements ?? this.elements,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
      clinicId: clinicId ?? this.clinicId,
    );
  }

  // Helper method to get display name for template type
  static String getTypeDisplayName(TicketTemplateType type) {
    switch (type) {
      case TicketTemplateType.hotspot:
        return 'Hotspot Ticket';
      case TicketTemplateType.drugDescription:
        return 'Drug Description';
      case TicketTemplateType.extraction:
        return 'Extraction Instructions';
      case TicketTemplateType.instruction:
        return 'General Instructions';
      case TicketTemplateType.queueTicket:
        return 'Queue Ticket';
      case TicketTemplateType.prescription:
        return 'Prescription';
      case TicketTemplateType.treatmentPlan:
        return 'Treatment Plan';
    }
  }
}
