import 'dart:async';
import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/chat_message.dart';
import '../models/clinic_user.dart';
import '../services/clinic_system_api_service.dart';
import '../services/local_db_service.dart';
import '../services/notification_service.dart';
import '../services/realtime_service.dart';

/// Staff-to-staff messaging (broadcast + direct), backed by clinic-system's `/messages` REST
/// endpoints for history and [RealtimeService]'s WebSocket for instant delivery while connected.
/// See `clinic-system/README.md`'s realtime entry for why this doesn't use Firebase/FCM.
class MessageProvider with ChangeNotifier {
  static const String _outboxType = 'message_outbox';

  final ClinicSystemApiService _api = ClinicSystemApiService();
  final RealtimeService _realtime = RealtimeService();
  final LocalDbService _localDb = LocalDbService();
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;
  StreamSubscription? _connectivitySub;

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

  MessageProvider() {
    // Same pattern as PatientProvider — a message typed while offline (see [send]) is queued
    // locally instead of just failing, and gets flushed automatically the moment the network
    // is back rather than waiting for the user to notice and hit send again.
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) {
        unawaited(flushOutbox());
      }
    });
  }

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id == user?.id && _currentUser?.clinicId == user?.clinicId) {
      // Same user — but on a restored session (app/page reopened) the user is known before the
      // server session is, so the realtime socket wasn't opened the first time. Open it now.
      if (user != null && _realtimeSub == null && _api.isLoggedIn) {
        _realtimeSub = _realtime.events.listen(_onRealtimeEvent);
        _realtime.connect(clinicId: user.clinicId);
        unawaited(refresh());
        unawaited(flushOutbox());
      }
      return;
    }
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
      unawaited(flushOutbox());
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

  /// [recipientId] null sends a broadcast to the whole clinic. On failure (typically offline),
  /// the message is queued to a local outbox and retried automatically — see [flushOutbox] —
  /// in addition to rethrowing so the caller can still show its usual "failed to send" feedback
  /// for this attempt.
  Future<void> send({String? recipientId, required String body}) async {
    final user = _currentUser;
    if (user == null || body.trim().isEmpty) return;
    final trimmedBody = body.trim();
    try {
      final raw = await _api.sendMessage(clinicId: user.clinicId, recipientId: recipientId, body: trimmedBody);
      final message = ChatMessage.fromJson(raw);
      if (_messages.every((m) => m.id != message.id)) {
        _messages.add(message);
        notifyListeners();
      }
    } catch (e) {
      await _queueOutbound(clinicId: user.clinicId, recipientId: recipientId, body: trimmedBody);
      rethrow;
    }
  }

  Future<void> _queueOutbound({required String clinicId, String? recipientId, required String body}) async {
    final localId = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    await _localDb.saveEntity(
      _outboxType,
      {
        'id': localId,
        'clinicId': clinicId,
        'recipientId': recipientId,
        'body': body,
      },
      isSynced: false,
    );
  }

  /// Retries every message queued by a failed [send], oldest first, stopping at the first one
  /// that still fails (still offline, or the server itself is down) rather than reordering the
  /// conversation by skipping ahead.
  ///
  /// clinic-system's `POST /messages` has no client-supplied id or idempotency key (see
  /// `MessagingRoutes.kt` — the server always mints a fresh one), so if a send's *request*
  /// truly reached the server but its *response* was what got lost (a drop right after the
  /// server processed it, rather than a plain offline failure), this retry sends the same text
  /// again and the recipient sees it twice. That's judged the better failure mode: a visible,
  /// deletable duplicate beats a message the sender believes went out but never did.
  Future<void> flushOutbox() async {
    final user = _currentUser;
    if (user == null || !_api.isLoggedIn) return;
    final pending = await _localDb.getEntities(_outboxType, user.clinicId);
    if (pending.isEmpty) return;

    debugPrint('MessageProvider: retrying ${pending.length} queued message(s)...');
    var sentAny = false;
    for (final item in pending) {
      try {
        final raw = await _api.sendMessage(
          clinicId: user.clinicId,
          recipientId: item['recipientId'] as String?,
          body: item['body'] as String,
        );
        final message = ChatMessage.fromJson(raw);
        if (_messages.every((m) => m.id != message.id)) {
          _messages.add(message);
        }
        await _localDb.deleteEntity(_outboxType, item['id'] as String);
        sentAny = true;
      } catch (e) {
        debugPrint('MessageProvider: outbox retry failed, will try again later: $e');
        break;
      }
    }
    if (sentAny) {
      _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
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
    _connectivitySub?.cancel();
    _realtime.disconnect();
    super.dispose();
  }
}
