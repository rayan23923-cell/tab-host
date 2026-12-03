import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Address of the clinic-system Ktor server (see `clinic-system/` in this
/// repository) that now handles login and patient data instead of Firestore.
///
/// Defaults to 127.0.0.1, the server bundled in the "clinic + server" edition on this same
/// device. Other devices point at the server's network address (found by discovery or a QR
/// code). An address that belongs to this device is always replaced by 127.0.0.1, so the app
/// keeps reaching its own server when Wi-Fi is off or the IP changes.
class ApiConfig {
  static const String _prefsKey = 'clinic_system_api_base_url';
  static const String defaultBaseUrl = 'http://127.0.0.1:8080';

  static String _baseUrl = defaultBaseUrl;

  static String get baseUrl => _baseUrl;

  /// Call once at app startup (e.g. in `main()`) to restore a previously
  /// configured server address.
  static Future<void> load() async {
    // The web version is served by the clinic-system server itself (see its WebUiRoutes.kt),
    // so the server is always the page's own origin: whatever address the browser used to
    // open the page. A saved address from elsewhere would only break it (cross-origin).
    if (kIsWeb) {
      _baseUrl = Uri.base.origin;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = prefs.getString(_prefsKey) ?? defaultBaseUrl;
    // A network address saved earlier that turns out to be this device: use loopback instead.
    final local = await sameDevice(_baseUrl);
    if (local != _baseUrl) {
      _baseUrl = local;
      await prefs.setString(_prefsKey, _baseUrl);
    }
  }

  static Future<void> setBaseUrl(String url) async {
    if (kIsWeb) return;
    _baseUrl = await sameDevice(url.trim().replaceAll(RegExp(r'/+$'), ''));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, _baseUrl);
  }

  static bool isLoopback(String host) => host == 'localhost' || host == '127.0.0.1' || host == '::1';

  /// The address that reaches a server on this same device without the network: loopback
  /// keeps working when Wi-Fi is off or the router hands the device a new IP.
  static String loopbackUrl(int port) => 'http://127.0.0.1:$port';

  /// [url] with its host replaced by 127.0.0.1 when that host is one of this device's own
  /// addresses, i.e. the server runs on this device. Any other address is returned as is.
  static Future<String> sameDevice(String url) async {
    final uri = Uri.tryParse(url);
    if (kIsWeb || uri == null || uri.host.isEmpty || isLoopback(uri.host) || uri.scheme != 'http') return url;
    try {
      final own = await ownAddresses();
      if (own.contains(uri.host)) return loopbackUrl(uri.hasPort ? uri.port : 80);
    } catch (_) {}
    return url;
  }

  /// This device's IP addresses on its network interfaces.
  static Future<Set<String>> ownAddresses() async {
    final out = <String>{};
    for (final i in await NetworkInterface.list(includeLoopback: false)) {
      for (final a in i.addresses) {
        out.add(a.address);
      }
    }
    return out;
  }
}
