import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../config/api_config.dart';
import '../platform/realtime_socket.dart';
import 'clinic_system_api_service.dart';

/// Keeps one WebSocket open to clinic-system's `/api/v1/clinics/{clinicId}/realtime` for as long
/// as someone's logged in, so a new message (see `MessageProvider`) lands the instant it's sent
/// instead of waiting for the next poll.
///
/// This is deliberately a plain WebSocket (dart:io in the app, the browser's own on the web — see
/// `platform/realtime_socket.dart`) rather than anything Firebase/FCM-based: the clinic's Wi-Fi network run
/// by `clinic-host` has no guaranteed real internet access, so a push service that depends on
/// reaching Google's servers simply wouldn't work here — this LAN connection *is* the
/// notification transport, not a fallback for one.
class RealtimeService {
  static final RealtimeService _instance = RealtimeService._internal();
  factory RealtimeService() => _instance;
  RealtimeService._internal();

  RealtimeSocket? _socket;
  Timer? _reconnectTimer;
  String? _clinicId;
  bool _manuallyDisconnected = true;
  bool _connecting = false;

  final _eventController = StreamController<Map<String, dynamic>>.broadcast();

  /// Decoded JSON events pushed by the server, e.g. `{"type": "message", "message": {...}}`.
  Stream<Map<String, dynamic>> get events => _eventController.stream;

  bool get isConnected => _socket != null;

  /// Starts (or restarts, if already connected to a different clinic) the connection. Safe to
  /// call repeatedly — reconnecting to the same clinic while already connected is a no-op.
  void connect({required String clinicId}) {
    if (_clinicId == clinicId && !_manuallyDisconnected && (_socket != null || _connecting)) return;
    _clinicId = clinicId;
    _manuallyDisconnected = false;
    _reconnectTimer?.cancel();
    unawaited(_connectOnce());
  }

  void disconnect() {
    _manuallyDisconnected = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _clinicId = null;
    _socket?.close();
    _socket = null;
  }

  Future<void> _connectOnce() async {
    if (_manuallyDisconnected || _connecting || _socket != null) return;
    final clinicId = _clinicId;
    if (clinicId == null) return;

    _connecting = true;
    try {
      final token = await ClinicSystemApiService().currentAccessToken();
      if (token == null) return;

      final base = Uri.parse(ApiConfig.baseUrl);
      final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
      final uri = Uri(
        scheme: wsScheme,
        host: base.host,
        port: base.port,
        path: '/api/v1/clinics/$clinicId/realtime',
      );

      // dart:io WebSocket in the app, the browser's own WebSocket (token as ?token=) on the web.
      final socket = await connectRealtimeSocket(uri, token).timeout(const Duration(seconds: 8));

      if (_manuallyDisconnected || _clinicId != clinicId) {
        // connect()/disconnect() raced us while the handshake was in flight.
        await socket.close();
        return;
      }

      _socket = socket;
      debugPrint('RealtimeService: connected (clinic=$clinicId)');

      socket.messages.listen(
        (data) {
          try {
            final decoded = jsonDecode(data);
            if (decoded is Map) _eventController.add(Map<String, dynamic>.from(decoded));
          } catch (e) {
            debugPrint('RealtimeService: could not decode event: $e');
          }
        },
        onDone: () {
          _socket = null;
          _scheduleReconnect();
        },
        onError: (Object e) {
          debugPrint('RealtimeService: socket error: $e');
          _socket = null;
          _scheduleReconnect();
        },
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('RealtimeService: connect failed: $e');
      _socket = null;
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _scheduleReconnect() {
    if (_manuallyDisconnected) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () => unawaited(_connectOnce()));
  }
}
