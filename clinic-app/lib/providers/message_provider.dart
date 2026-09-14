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

  Future<void> markRead(String messageId) async {
    final user = _currentUser;
    if (user == null) return;
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1 || _messages[index].readAt != null) return;
    try {
      final raw = await _api.markMessageRead(clinicId: user.clinicId, messageId: messageId);
      _messages[index] = ChatMessage.fromJson(raw);
      notifyListeners();
    } catch (e) {
      debugPrint('MessageProvider: markRead failed: $e');
    }
  }

  void _onRealtimeEvent(Map<String, dynamic> event) {
    if (event['type'] != 'message') return;
    final raw = event['message'];
    if (raw is! Map) return;

    final message = ChatMessage.fromJson(Map<String, dynamic>.from(raw));
    if (_messages.any((m) => m.id == message.id)) return;
    _messages.add(message);
    notifyListeners();

    if (message.senderId != _currentUser?.id) {
      NotificationService.showMessageNotification(
        id: message.id.hashCode,
        title: message.senderName,
        body: message.body,
        payload: 'message',
      );
    }
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _realtime.disconnect();
    super.dispose();
  }
}
