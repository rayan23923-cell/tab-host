import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'connection_monitor.dart';

/// The Android app comes in two editions, from the same package and signing key:
///
/// - **server** ("عيادة + سيرفر"): bundles the clinic server and its "Clinic Host" icon. Only the
///   device that runs the server needs it.
/// - **clinic** ("عيادة فقط"): the app alone, smaller, for every other device.
///
/// Installing one edition over the other keeps the device's data, so updates can move a device
/// between them.
class AppEdition {
  static const server = 'server';
  static const clinic = 'clinic';
  static const _channel = MethodChannel('com.example.mikrotik_manager/updater');
  static const _choiceKey = 'app_edition_choice';

  static String? _current;

  /// The edition installed on this device. Builds older than the split all had the server.
  static Future<String> current() async {
    if (_current != null) return _current!;
    try {
      _current = await _channel.invokeMethod<String>('edition') ?? server;
    } catch (_) {
      _current = server;
    }
    return _current!;
  }

  /// The edition someone picked in Settings, if any.
  static Future<String?> chosen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_choiceKey);
  }

  static Future<void> choose(String edition) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_choiceKey, edition);
  }

  /// Whether the bundled server was ever opened on this device.
  static Future<bool> serverUsedHere() async {
    try {
      return await _channel.invokeMethod<bool>('serverUsedHere') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// The edition this device's next update should install.
  ///
  /// A pick made in Settings wins. Otherwise a device keeps the clinic edition, and a device with
  /// the server edition keeps it only if it actually runs the server (it was opened here, or one
  /// answers on this device); any other device moves to the clinic edition.
  static Future<String> target() async {
    final pick = await chosen();
    if (pick == server || pick == clinic) return pick!;
    return decide(
      current: await current(),
      serverUsedHere: await serverUsedHere(),
      serverAnswersHere: () => ConnectionMonitor.isClinicServer(ApiConfig.loopbackUrl(_port())),
    );
  }

  /// The rule behind [target], apart from the device, for tests.
  @visibleForTesting
  static Future<String> decide({
    required String current,
    required bool serverUsedHere,
    required Future<bool> Function() serverAnswersHere,
  }) async {
    if (current == clinic) return clinic;
    if (serverUsedHere || await serverAnswersHere()) return server;
    return clinic;
  }

  static int _port() {
    final uri = Uri.tryParse(ApiConfig.baseUrl);
    return uri != null && ApiConfig.isLoopback(uri.host) && uri.hasPort ? uri.port : 8080;
  }

  static String label(String edition, bool ar) => edition == server
      ? (ar ? 'عيادة + سيرفر' : 'Clinic + server')
      : (ar ? 'عيادة فقط' : 'Clinic only');
}
