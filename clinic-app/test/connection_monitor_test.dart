import 'dart:io';

import 'package:azo_clinic/config/api_config.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:azo_clinic/services/connection_monitor.dart';
import 'package:azo_clinic/services/server_discovery_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Servers by host: true when it is the clinic's (accepts the session), false for an empty one.
Future<void> check(Map<String, bool> servers, {List<DiscoveredServer> found = const [], int times = 1}) {
  Future<http.Response> handle(http.Request r) async {
    final ours = servers[r.url.host];
    if (ours == null) throw const SocketException('no route to host');
    if (r.url.path == '/health') return http.Response('{"server":"UP","database":"UP"}', 200);
    if (!ours) return http.Response('{"error":{"code":"UNAUTHORIZED","message":"no"}}', 401);
    // A valid session of a user who is not a super admin.
    return http.Response('{"error":{"code":"FORBIDDEN","message":"no"}}', 403);
  }

  return http.runWithClient(() async {
    ConnectionMonitor.instance.discover = () async => found;
    for (var i = 0; i < times; i++) {
      await ConnectionMonitor.instance.checkNow();
    }
  }, () => MockClient(handle));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.example.mikrotik_manager/updater');
  const real = '203.0.113.9';
  var isServerDevice = false;

  Future<void> start(String baseUrl, {bool signedIn = true}) async {
    SharedPreferences.setMockInitialValues({
      if (signedIn) 'clinic_system_access_token': 'A1',
      if (signedIn) 'clinic_system_refresh_token': 'R1',
    });
    ClinicSystemApiService().resetForTest();
    ClinicSystemApiService.sessionCredentials = null;
    await ApiConfig.setBaseUrl(baseUrl);
  }

  setUp(() {
    isServerDevice = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => call.method == 'serverInUse' ? isServerDevice : null);
  });

  // Each test starts online, so the count of failed checks starts from zero.
  Future<void> online(String host) => check({host: true});

  test('an empty server on this device is not used while the real one is away', () async {
    await start('http://$real:8080');
    await online(real);
    await check({'127.0.0.1': false}, times: 3);
    expect(ApiConfig.baseUrl, 'http://$real:8080');
    expect(ConnectionMonitor.instance.state, ServerConnection.offline);
    await online(real);
    expect(ConnectionMonitor.instance.state, ServerConnection.online);
  });

  test("the clinic's own server on this device is used when its network address is gone", () async {
    await start('http://$real:8080');
    await online(real);
    await check({'127.0.0.1': true});
    expect(ApiConfig.baseUrl, 'http://127.0.0.1:8080');
  });

  final servers = [
    DiscoveredServer(name: 'phone', ip: '198.51.100.7', port: 8080),
    DiscoveredServer(name: 'tablet', ip: real, port: 8080),
  ];

  test("a device left on its own address returns to the clinic's server, not another phone's", () async {
    await start('http://127.0.0.1:8080');
    await online('127.0.0.1');
    await check({real: true, '198.51.100.7': false}, found: servers, times: 2);
    expect(ApiConfig.baseUrl, 'http://$real:8080');
  });

  test('signed out, the only server on the network is used, and none when there are several', () async {
    await start('http://127.0.0.1:8080', signedIn: false);
    await online('127.0.0.1');
    await check({real: true, '198.51.100.7': false}, found: servers, times: 2);
    expect(ApiConfig.baseUrl, 'http://127.0.0.1:8080');
    await check({real: true}, found: [servers[1]]);
    expect(ApiConfig.baseUrl, 'http://$real:8080');
  });

  test('the server device never leaves its own server', () async {
    isServerDevice = true;
    await start('http://127.0.0.1:8080');
    await online('127.0.0.1');
    await check({real: true}, found: servers, times: 3);
    expect(ApiConfig.baseUrl, 'http://127.0.0.1:8080');
  });
}
