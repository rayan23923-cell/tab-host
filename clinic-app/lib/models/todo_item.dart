class ToDoItem {
  final String id;
  final String title;
  bool isCompleted;
  final DateTime createdAt;
  final String clinicId;

  ToDoItem({
    required this.id,
    required this.title,
    this.isCompleted = false,
    required this.createdAt,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'isCompleted': isCompleted,
    'createdAt': createdAt.toIso8601String(),
    'clinicId': clinicId,
  };

  factory ToDoItem.fromJson(Map<String, dynamic> json) => ToDoItem(
    id: json['id'],
    title: json['title'],
    isCompleted: json['isCompleted'] ?? false,
    createdAt: DateTime.parse(json['createdAt']),
    clinicId: json['clinicId'] ?? 'main_clinic',
  );

  ToDoItem copyWith({
    String? title,
    bool? isCompleted,
    DateTime? createdAt,
    String? clinicId,
  }) {
    return ToDoItem(
      id: this.id,
      title: title ?? this.title,
      isCompleted: isCompleted ?? this.isCompleted,
      createdAt: createdAt ?? this.createdAt,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
