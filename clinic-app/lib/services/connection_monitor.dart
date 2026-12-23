import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'app_edition.dart';
import 'clinic_system_api_service.dart';
import 'server_discovery_service.dart';

enum ServerConnection { unknown, online, offline, reconnecting }

/// Watches the clinic server and keeps the app connected to it.
///
/// - Checks the server's /health every 30 seconds while online.
/// - When the server can't be reached, the app keeps working on its saved data, and this retries
///   on its own: after 3, 6, 12, … seconds up to one minute, and at once when Wi-Fi comes back.
/// - The server's address can change (the router gives the server tablet a new IP, which is the
///   usual cause of "No route to host"). After two failed checks this looks for the server on
///   the local network and switches to its new address by itself.
/// - [onReconnected] fires when the server is back, so queued work is sent.
class ConnectionMonitor extends ChangeNotifier {
  ConnectionMonitor._();
  static final ConnectionMonitor instance = ConnectionMonitor._();

  static const _serverNameKey = 'clinic_system_server_name';

  /// Finds the servers on this network; replaced in tests.
  @visibleForTesting
  Future<List<DiscoveredServer>> Function() discover =
      () => ServerDiscoveryService().discover(timeout: const Duration(seconds: 2));

  ServerConnection _state = ServerConnection.unknown;
  DateTime? _nextRetry;
  DateTime? _lastOnline;
  String? _movedTo;
  int _failures = 0;
  Timer? _timer;
  StreamSubscription? _connectivitySub;
  bool _checking = false;
  bool _started = false;
  final _reconnected = StreamController<void>.broadcast();

  ServerConnection get state => _state;
  bool get isOnline => _state == ServerConnection.online || _state == ServerConnection.unknown;
  DateTime? get nextRetry => _nextRetry;
  DateTime? get lastOnline => _lastOnline;

  /// Set when the server was found at a new address and the app switched to it.
  String? get movedTo => _movedTo;

  /// Fires each time the server is reachable again after being offline.
  Stream<void> get onReconnected => _reconnected.stream;

  void start() {
    if (_started) return;
    _started = true;
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none) && _state != ServerConnection.online) {
        checkNow();
      }
    });
    checkNow();
  }

  /// Any request that failed to reach the server can report it here, so the banner shows at once
  /// instead of at the next scheduled check.
  void reportUnreachable() {
    if (_state == ServerConnection.online || _state == ServerConnection.unknown) checkNow();
  }

  Future<void> checkNow() async {
    if (_checking) return;
    _checking = true;
    _timer?.cancel();
    if (_state == ServerConnection.offline) {
      _state = ServerConnection.reconnecting;
      notifyListeners();
    }
    try {
      var ok = await _ping(ApiConfig.baseUrl);
      // A server on this same device answers on loopback even with Wi-Fi off or a new IP.
      if (!ok) ok = await _tryThisDevice();
      if (!ok && _failures >= 1) ok = await _findMovedServer();
      final wasDown = _state == ServerConnection.offline || _state == ServerConnection.reconnecting;
      if (ok) {
        _failures = 0;
        _state = ServerConnection.online;
        _lastOnline = DateTime.now();
        _nextRetry = null;
        if (wasDown) _reconnected.add(null);
        _schedule(const Duration(seconds: 30));
      } else {
        _failures++;
        _state = ServerConnection.offline;
        final wait = Duration(seconds: (3 * (1 << (_failures - 1).clamp(0, 5).toInt())).clamp(3, 60).toInt());
        _nextRetry = DateTime.now().add(wait);
        _schedule(wait);
      }
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  void _schedule(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, checkNow);
  }

  static Future<bool> _ping(String baseUrl) async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/health')).timeout(const Duration(seconds: 5));
      // 503 still means the server answered (e.g. storage almost full): it's reachable.
      return res.statusCode < 500 || res.statusCode == 503;
    } catch (_) {
      return false;
    }
  }

  /// Switches to 127.0.0.1 when the clinic server runs on this device (the edition with the
  /// server, or the separate Clinic Host app) but the saved address is a network one.
  ///
  /// Only when that server knows this session. A device with the server edition may run an empty
  /// server of its own; switching to it while the real one restarted cut the device off from the
  /// clinic for good.
  Future<bool> _tryThisDevice() async {
    if (kIsWeb) return false;
    final current = Uri.tryParse(ApiConfig.baseUrl);
    if (current != null && ApiConfig.isLoopback(current.host)) return false;
    final ports = {if (current != null && current.hasPort) current.port, 8080};
    for (final port in ports) {
      final url = ApiConfig.loopbackUrl(port);
      if (await isClinicServer(url) && await ClinicSystemApiService().isOurServer(url) == true) {
        await ApiConfig.setBaseUrl(url);
        _movedTo = url;
        debugPrint('ConnectionMonitor: using the server on this device at $url');
        return true;
      }
    }
    return false;
  }

  /// Whether a clinic server answers at [baseUrl] (its /health names the server and database).
  static Future<bool> isClinicServer(String baseUrl) async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/health')).timeout(const Duration(seconds: 2));
      return (res.statusCode < 500 || res.statusCode == 503) && res.body.contains('"database"');
    } catch (_) {
      return false;
    }
  }

  /// Looks for the clinic server on this Wi-Fi network. If it answers at another address, the app
  /// switches to that address.
  ///
  /// A device left on its own address (127.0.0.1) without being the clinic's server looks too:
  /// that is how a device that once switched to its own empty server finds its way back.
  Future<bool> _findMovedServer() async {
    if (kIsWeb) return false;
    try {
      final current = Uri.tryParse(ApiConfig.baseUrl);
      if (current == null) return false;
      if (ApiConfig.isLoopback(current.host) && await AppEdition.serverInUse()) return false;
      final found = await discover();
      if (found.isEmpty) return false;
      final prefs = await SharedPreferences.getInstance();
      final knownName = prefs.getString(_serverNameKey);
      for (final s in found) {
        if (s.ip == current.host && s.port == current.port) continue;
        // Other devices may run servers of their own: follow only the one that knows this session.
        // Signed out, there is only the name to go by, or being the only one.
        final ours = await ClinicSystemApiService().isOurServer(s.baseUrl) ??
            (s.name == knownName || (knownName == null && found.length == 1));
        if (ours && await _ping(s.baseUrl)) {
          await ApiConfig.setBaseUrl(s.baseUrl);
          await prefs.setString(_serverNameKey, s.name);
          _movedTo = s.baseUrl;
          debugPrint('ConnectionMonitor: server moved to ${s.baseUrl}');
          return true;
        }
      }
    } catch (e) {
      debugPrint('ConnectionMonitor: discovery failed: $e');
    }
    return false;
  }

  /// Remembers the name of the server the user picked, so a later move can be followed.
  static Future<void> rememberServerName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverNameKey, name);
  }

  /// Whether [e] means the server couldn't be reached (as opposed to the server refusing).
  static bool isUnreachable(Object e) =>
      e is SocketException || e is TimeoutException || e is http.ClientException || e is HandshakeException;

  @override
  void dispose() {
    _timer?.cancel();
    _connectivitySub?.cancel();
    super.dispose();
  }
}
