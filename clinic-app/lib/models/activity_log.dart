class ActivityLog {
  final String id;
  final String? userId;
  final String userName;
  final String action; // 'create', 'update', 'delete', 'archive', 'restore'
  final String entityType; // 'patient', 'appointment', 'inventory', etc.
  final String entityId;
  final String details;
  final DateTime timestamp;
  final String clinicId;

  ActivityLog({
    required this.id,
    this.userId,
    required this.userName,
    required this.action,
    required this.entityType,
    required this.entityId,
    required this.details,
    required this.timestamp,
    this.clinicId = 'main_clinic',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'userName': userName,
    'action': action,
    'entityType': entityType,
    'entityId': entityId,
    'details': details,
    'timestamp': timestamp.toIso8601String(),
    'clinicId': clinicId,
  };

  factory ActivityLog.fromJson(Map<String, dynamic> json) => ActivityLog(
    id: json['id'],
    userId: json['userId'],
    userName: json['userName'] ?? 'Unknown',
    action: json['action'] ?? 'unknown',
    entityType: json['entityType'] ?? 'unknown',
    entityId: json['entityId'] ?? '',
    details: json['details'] ?? '',
    timestamp: DateTime.parse(json['timestamp']),
    clinicId: json['clinicId'] ?? 'main_clinic',
  );

  ActivityLog copyWith({
    String? id,
    String? userId,
    String? userName,
    String? action,
    String? entityType,
    String? entityId,
    String? details,
    DateTime? timestamp,
    String? clinicId,
  }) {
    return ActivityLog(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      userName: userName ?? this.userName,
      action: action ?? this.action,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      details: details ?? this.details,
      timestamp: timestamp ?? this.timestamp,
      clinicId: clinicId ?? this.clinicId,
    );
  }
}
