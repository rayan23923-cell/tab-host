class Note {
  final String id;
  final String title;
  final String content;
  final DateTime updatedAt;
  final String clinicId;

  Note({
    required this.id,
    required this.title,
    required this.content,
    required this.updatedAt,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'updatedAt': updatedAt.toIso8601String(),
    'clinicId': clinicId,
  };

  factory Note.fromJson(Map<String, dynamic> json) => Note(
    id: json['id'],
    title: json['title'],
    content: json['content'],
    updatedAt: DateTime.parse(json['updatedAt']),
    clinicId: json['clinicId'] ?? 'main_clinic',
  );

  Note copyWith({
    String? title,
    String? content,
    DateTime? updatedAt,
    String? clinicId,
  }) {
    return Note(
      id: this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      updatedAt: updatedAt ?? this.updatedAt,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
