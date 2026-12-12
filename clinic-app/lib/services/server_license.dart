import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'connection_monitor.dart';

/// The clinic server's licence, as the server reports it (`GET /api/v1/license`).
///
/// - `TRIAL`: the free trial is running.
/// - `ACTIVE`: activated with a code from the licensing portal.
/// - `EXPIRED`: the trial ended; the server only lets the apps read.
/// - `STOPPED`: stopped from the licensing portal; the server only lets the apps sign in.
///
/// A server too old to have licences answers 404, and this stays [known] = false.
class ServerLicense extends ChangeNotifier {
  ServerLicense._();
  static final ServerLicense instance = ServerLicense._();

  /// Error codes the server sends when the licence refuses a request.
  static const blockedCodes = {'LICENSE_REQUIRED', 'SERVER_STOPPED'};

  Map<String, dynamic>? _status;
  Timer? _timer;
  StreamSubscription? _reconnectSub;
  bool _started = false;

  bool get known => _status != null;
  String get state => (_status?['state'] as String?) ?? '';
  String get message => (_status?['message'] as String?) ?? '';
  int get trialDaysLeft => (_status?['trialDaysLeft'] as num?)?.toInt() ?? 0;
  String get machineId => (_status?['machineId'] as String?) ?? '';
  String? get licensedTo => _status?['licensedTo'] as String?;
  String? get code => _status?['code'] as String?;
  String? get trialEndsAt => _status?['trialEndsAt'] as String?;
  String? get lastCheckAt => _status?['lastCheckAt'] as String?;

  bool get isActive => state == 'ACTIVE';
  bool get isTrial => state == 'TRIAL';
  bool get isExpired => state == 'EXPIRED';
  bool get isStopped => state == 'STOPPED';

  /// Whether the strip at the top of every screen shows: a blocked server, or a trial in its last 3 days.
  bool get needsAttention => isExpired || isStopped || (isTrial && trialDaysLeft <= 3);

  void start() {
    if (_started) return;
    _started = true;
    unawaited(refresh());
    _reconnectSub = ConnectionMonitor.instance.onReconnected.listen((_) => refresh());
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => refresh());
  }

  Future<void> refresh() async {
    try {
      final response = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/v1/license'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        set(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
      } else if (response.statusCode == 404) {
        set(null);
      }
    } catch (_) {
      // Unreachable: the connection strip already says so; keep the last status.
    }
  }

  @visibleForTesting
  void set(Map<String, dynamic>? status) {
    _status = status;
    notifyListeners();
  }

  /// Called for every refused request: the server knows better than our last status, so ask again.
  void reportBlocked(String code, String message) {
    if (!blockedCodes.contains(code)) return;
    final next = code == 'SERVER_STOPPED' ? 'STOPPED' : 'EXPIRED';
    if (state != next) {
      set({...?_status, 'state': next, 'message': message});
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _reconnectSub?.cancel();
    super.dispose();
  }
}
