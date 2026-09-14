import 'dart:async';
import 'package:flutter/material.dart';
import '../models/chat_message.dart';
import '../models/clinic_user.dart';
import '../services/clinic_system_api_service.dart';
import '../services/notification_service.dart';
import '../services/realtime_service.dart';

/// Staff-to-staff messaging (broadcast + direct), backed by clinic-system's `/messages` REST
/// endpoints for history and [RealtimeService]'s WebSocket for instant delivery while connected.
/// See `clinic-system/README.md`'s realtime entry for why this doesn't use Firebase/FCM.
class MessageProvider with ChangeNotifier {
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final RealtimeService _realtime = RealtimeService();
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;

  ClinicUser? _currentUser;
  List<ChatMessage> _messages = [];
  List<StaffDirectoryEntry> _staff = [];
  bool _isLoading = false;

  /// Ids of notifications currently showing (and so still contributing to the launcher's unread
  /// badge — see `NotificationService.showMessageNotification`'s doc comment) that haven't been
  /// cancelled yet. Cleared message-by-message via [markRead], or all at once via
  /// [clearNotifications] when the user opens the Messages screen.
  final Set<int> _activeNotificationIds = {};

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  List<StaffDirectoryEntry> get staff => List.unmodifiable(_staff);
  bool get isLoading => _isLoading;

  int get unreadCount => _messages
      .where((m) => m.recipientId == _currentUser?.id && m.senderId != _currentUser?.id && m.readAt == null)
      .length;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id == user?.id && _currentUser?.clinicId == user?.clinicId) return;
    _currentUser = user;
    _realtimeSub?.cancel();
    _realtimeSub = null;
    _realtime.disconnect();
    _messages = [];
    _staff = [];
    clearNotifications();

    if (user != null && _api.isLoggedIn) {
      _realtimeSub = _realtime.events.listen(_onRealtimeEvent);
      _realtime.connect(clinicId: user.clinicId);
      unawaited(refresh());
    }
    notifyListeners();
  }

  Future<void> refresh() async {
    final user = _currentUser;
    if (user == null || !_api.isLoggedIn) return;
    _isLoading = true;
    notifyListeners();
    try {
      final rawMessages = await _api.fetchMessages(user.clinicId);
      _messages = rawMessages.map(ChatMessage.fromJson).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final rawStaff = await _api.fetchStaffDirectory(user.clinicId);
      _staff = rawStaff.map(StaffDirectoryEntry.fromJson).toList();
    } catch (e) {
      debugPrint('MessageProvider: refresh failed: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// [recipientId] null sends a broadcast to the whole clinic.
  Future<void> send({String? recipientId, required String body}) async {
    final user = _currentUser;
    if (user == null || body.trim().isEmpty) return;
    final raw = await _api.sendMessage(clinicId: user.clinicId, recipientId: recipientId, body: body.trim());
    final message = ChatMessage.fromJson(raw);
    if (_messages.every((m) => m.id != message.id)) {
      _messages.add(message);
      notifyListeners();
    }
  }

  /// Only the sender may edit their own message — the server enforces this too, this call just
  /// surfaces the same rule to any caller (see `ClinicSystemApiService.editMessage`).
  Future<void> editMessage(String messageId, String newBody) async {
    final user = _currentUser;
    if (user == null || newBody.trim().isEmpty) return;
    final raw = await _api.editMessage(clinicId: user.clinicId, messageId: messageId, body: newBody.trim());
    final updated = ChatMessage.fromJson(raw);
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index != -1) {
      _messages[index] = updated;
    } else {
      _messages.add(updated);
    }
    notifyListeners();
  }

  /// Only the sender may delete their own message.
  Future<void> deleteMessage(String messageId) async {
    final user = _currentUser;
    if (user == null) return;
    await _api.deleteMessage(clinicId: user.clinicId, messageId: messageId);
    _messages.removeWhere((m) => m.id == messageId);
    _dismissNotification(messageId);
    notifyListeners();
  }

  Future<void> markRead(String messageId) async {
    final user = _currentUser;
    if (user == null) return;
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1 || _messages[index].readAt != null) return;
    try {
      final raw = await _api.markMessageRead(clinicId: user.clinicId, messageId: messageId);
      _messages[index] = ChatMessage.fromJson(raw);
      _dismissNotification(messageId);
      notifyListeners();
    } catch (e) {
      debugPrint('MessageProvider: markRead failed: $e');
    }
  }

  /// Call when the user opens the Messages screen — they've now seen every message on screen,
  /// broadcasts included (which have no per-user [ChatMessage.readAt] to mark), so every
  /// still-active message notification should stop contributing to the launcher's unread badge.
  void clearNotifications() {
    for (final id in _activeNotificationIds) {
      NotificationService.cancelNotification(id);
    }
    _activeNotificationIds.clear();
  }

  void _dismissNotification(String messageId) {
    final id = messageId.hashCode;
    if (_activeNotificationIds.remove(id)) {
      NotificationService.cancelNotification(id);
    }
  }

  void _onRealtimeEvent(Map<String, dynamic> event) {
    switch (event['type']) {
      case 'message':
        _handleIncomingMessage(event);
        break;
      case 'message_updated':
        _handleUpdatedMessage(event);
        break;
      case 'message_deleted':
        _handleDeletedMessage(event);
        break;
    }
  }

  void _handleIncomingMessage(Map<String, dynamic> event) {
    final raw = event['message'];
    if (raw is! Map) return;

    final message = ChatMessage.fromJson(Map<String, dynamic>.from(raw));
    if (_messages.any((m) => m.id == message.id)) return;
    _messages.add(message);
    notifyListeners();

    if (message.senderId != _currentUser?.id) {
      final id = message.id.hashCode;
      _activeNotificationIds.add(id);
      NotificationService.showMessageNotification(
        id: id,
        title: message.senderName,
        body: message.body,
        payload: 'message',
      );
    }
  }

  /// An edit made on another device — upsert it in place. Doesn't re-fire a notification (a
  /// tweak to already-seen text isn't worth another sound), and only updates a message this
  /// account can already see (the server only ever pushes it to those anyway).
  void _handleUpdatedMessage(Map<String, dynamic> event) {
    final raw = event['message'];
    if (raw is! Map) return;
    final message = ChatMessage.fromJson(Map<String, dynamic>.from(raw));
    final index = _messages.indexWhere((m) => m.id == message.id);
    if (index == -1) return;
    _messages[index] = message;
    notifyListeners();
  }

  void _handleDeletedMessage(Map<String, dynamic> event) {
    final messageId = event['messageId'];
    if (messageId is! String) return;
    if (_messages.every((m) => m.id != messageId)) return;
    _messages.removeWhere((m) => m.id == messageId);
    _dismissNotification(messageId);
    notifyListeners();
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _realtime.disconnect();
    super.dispose();
  }
}
