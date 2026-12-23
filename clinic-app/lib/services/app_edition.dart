import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'connection_monitor.dart';

/// The Android app comes in two editions, from the same package and signing key:
///
/// - **clinic** ("عيادة فقط"): the app alone. Every device gets this one.
/// - **server** ("عيادة + سيرفر"): the old edition that bundles the clinic server and its "Clinic
///   Host" icon. It is kept only for a device that still runs its server that way, until that
///   server is moved to the standalone server app (Clinic Host, com.clinichost.app), which has
///   its own versions and updates. The move happens from the bundled Clinic Host screen
///   (clinic-host's ServerMove); after it the device follows the clinic edition.
///
/// Installing one edition over the other keeps the device's data, so updates can move a device
/// between them. No update moves a device to the server edition anymore.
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

  static Future<bool> _ask(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Whether the bundled server was ever opened on this device.
  static Future<bool> serverUsedHere() => _ask('serverUsedHere');

  /// Whether this device is the clinic's server: the bundled server has really been used here, or
  /// the standalone server app is installed. Having the server edition is not enough.
  static Future<bool> serverInUse() => _ask('serverInUse');

  /// Whether the bundled server was moved to the standalone server app.
  static Future<bool> serverMoved() => _ask('serverMoved');

  /// Whether the standalone server app (Clinic Host) is installed on this device.
  static Future<bool> serverAppInstalled() => _ask('serverAppInstalled');

  /// Opens the standalone server app; with [move], it takes over the server bundled in this app.
  static Future<bool> openServerApp({bool move = false}) async {
    try {
      return await _channel.invokeMethod<bool>('openServerApp', {'move': move}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the bundled server's own screen (server edition only), where it is moved out.
  static Future<bool> openBundledServer() => _ask('openBundledServer');

  /// The edition this device's next update should install.
  static Future<String> target() async => decide(
        current: await current(),
        pick: await chosen(),
        serverMoved: await serverMoved(),
        serverUsedHere: await serverUsedHere(),
        serverAppInstalled: await serverAppInstalled(),
        serverAnswersHere: () => ConnectionMonitor.isClinicServer(ApiConfig.loopbackUrl(_port())),
      );

  /// The rule behind [target], apart from the device, for tests.
  ///
  /// The clinic edition is where every device ends up: a clinic-only device stays there, and a
  /// device whose bundled server moved to the standalone app goes there. A device with the server
  /// edition keeps it only while it still runs that bundled server, so the clinic's server never
  /// disappears in an update before it has moved. A pick of the clinic edition in Settings wins.
  @visibleForTesting
  static Future<String> decide({
    required String current,
    String? pick,
    bool serverMoved = false,
    required bool serverUsedHere,
    bool serverAppInstalled = false,
    required Future<bool> Function() serverAnswersHere,
  }) async {
    if (serverMoved || current == clinic || pick == clinic) return clinic;
    if (serverUsedHere) return server;
    // A server answering here is the standalone app's when that is installed, not this edition's.
    if (!serverAppInstalled && await serverAnswersHere()) return server;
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
