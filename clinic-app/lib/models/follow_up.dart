import 'package:uuid/uuid.dart';

class FollowUp {
  final String id;
  final String title;
  final String description;
  final DateTime scheduledDate;
  final bool isCompleted;
  final bool remindMe;

  FollowUp({
    required this.id,
    required this.title,
    this.description = '',
    required this.scheduledDate,
    this.isCompleted = false,
    this.remindMe = true,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'scheduledDate': scheduledDate.toIso8601String(),
    'isCompleted': isCompleted,
    'remindMe': remindMe,
  };

  factory FollowUp.fromJson(Map<String, dynamic> json) => FollowUp(
    id: json['id'],
    title: json['title'],
    description: json['description'] ?? '',
    scheduledDate: DateTime.parse(json['scheduledDate']),
    isCompleted: json['isCompleted'] ?? false,
    remindMe: json['remindMe'] ?? true,
  );

  factory FollowUp.create({
    required String title,
    String description = '',
    required DateTime scheduledDate,
    bool remindMe = true,
  }) => FollowUp(
    id: const Uuid().v4(),
    title: title,
    description: description,
    scheduledDate: scheduledDate,
    remindMe: remindMe,
  );

  FollowUp copyWith({
    String? id,
    String? title,
    String? description,
    DateTime? scheduledDate,
    bool? isCompleted,
    bool? remindMe,
  }) {
    return FollowUp(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      isCompleted: isCompleted ?? this.isCompleted,
      remindMe: remindMe ?? this.remindMe,
    );
  }
}
