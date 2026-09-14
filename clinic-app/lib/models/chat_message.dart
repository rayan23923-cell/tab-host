/// One staff-to-staff message from clinic-system's `/messages` endpoint. A
/// null [recipientId] means it's a broadcast to the whole clinic; otherwise
/// it's a direct message between [senderId] and [recipientId].
class ChatMessage {
  final String id;
  final String clinicId;
  final String senderId;
  final String senderName;
  final String? recipientId;
  final String body;
  final DateTime createdAt;
  final DateTime? readAt;

  const ChatMessage({
    required this.id,
    required this.clinicId,
    required this.senderId,
    required this.senderName,
    required this.recipientId,
    required this.body,
    required this.createdAt,
    required this.readAt,
  });

  bool get isBroadcast => recipientId == null;

  ChatMessage copyWith({DateTime? readAt}) => ChatMessage(
        id: id,
        clinicId: clinicId,
        senderId: senderId,
        senderName: senderName,
        recipientId: recipientId,
        body: body,
        createdAt: createdAt,
        readAt: readAt ?? this.readAt,
      );

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        clinicId: json['clinicId'] as String,
        senderId: json['senderId'] as String,
        senderName: json['senderName'] as String,
        recipientId: json['recipientId'] as String?,
        body: json['body'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        readAt: json['readAt'] != null ? DateTime.parse(json['readAt'] as String) : null,
      );
}

/// Minimal per-account info from `/staff-directory`, just enough to pick a
/// message recipient — see clinic-system's `StaffDirectoryEntryResponse`.
class StaffDirectoryEntry {
  final String id;
  final String username;
  final String defaultRole;

  const StaffDirectoryEntry({required this.id, required this.username, required this.defaultRole});

  factory StaffDirectoryEntry.fromJson(Map<String, dynamic> json) => StaffDirectoryEntry(
        id: json['id'] as String,
        username: json['username'] as String,
        defaultRole: json['defaultRole'] as String,
      );
}
