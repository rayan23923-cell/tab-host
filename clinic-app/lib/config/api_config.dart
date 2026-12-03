import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

/// Address of the clinic-system Ktor server (see `clinic-system/` in this
/// repository) that now handles login and patient data instead of Firestore.
///
/// Defaults to `localhost` for development. On a real deployment this must
/// point at the LAN address of the machine running `clinic-system`'s `:api`
/// module (e.g. `http://192.168.1.50:8080`) — there is no discovery for it
/// yet, so set it once via [setBaseUrl] (wire this to a settings field when
/// one exists).
class ApiConfig {
  static const String _prefsKey = 'clinic_system_api_base_url';
  static const String defaultBaseUrl = 'http://localhost:8080';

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
  }

  static Future<void> setBaseUrl(String url) async {
    if (kIsWeb) return;
    _baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, _baseUrl);
  }
}
