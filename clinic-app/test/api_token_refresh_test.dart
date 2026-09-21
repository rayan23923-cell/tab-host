import 'dart:convert';
import 'dart:io';

import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server that behaves like clinic-system's auth: access tokens expire, refresh tokens are single-use.
class FakeAuthServer {
  final validAccess = <String>{};
  final validRefresh = <String>{'R1'};
  int refreshCalls = 0;
  int listCalls = 0;
  int issued = 1;
  bool offline = false;
  int? refreshStatus; // force this status for refresh calls

  Future<http.Response> handle(http.Request r) async {
    if (r.url.path == '/api/v1/auth/refresh') {
      refreshCalls++;
      await Future<void>.delayed(const Duration(milliseconds: 20)); // slow enough for others to pile up
      if (offline) throw const SocketException('network is unreachable');
      if (refreshStatus != null) return http.Response('{"success":false,"error":{"code":"X","message":"x"}}', refreshStatus!);
      final token = jsonDecode(r.body)['refreshToken'] as String;
      if (!validRefresh.remove(token)) return http.Response('{"success":false,"error":{"code":"INVALID_TOKEN","message":"used"}}', 401);
      issued++;
      validAccess.add('A$issued');
      validRefresh.add('R$issued');
      return http.Response(jsonEncode({'accessToken': 'A$issued', 'refreshToken': 'R$issued'}), 200);
    }
    listCalls++;
    final bearer = (r.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
    if (!validAccess.contains(bearer)) return http.Response('{"success":false,"error":{"code":"UNAUTHORIZED","message":"no"}}', 401);
    return http.Response('[]', 200);
  }
}

Future<T> withServer<T>(FakeAuthServer server, Future<T> Function(ClinicSystemApiService api) body) {
  return http.runWithClient(() => body(ClinicSystemApiService()), () => MockClient(server.handle));
}

Future<Map<String, String?>> storedTokens() async {
  final p = await SharedPreferences.getInstance();
  return {'access': p.getString('clinic_system_access_token'), 'refresh': p.getString('clinic_system_refresh_token')};
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'clinic_system_access_token': 'A1', 'clinic_system_refresh_token': 'R1'});
    ClinicSystemApiService().resetForTest();
  });

  test('several requests failing together share ONE refresh and all succeed afterwards', () async {
    final server = FakeAuthServer(); // A1 is expired
    await withServer(server, (api) async {
      final results = await Future.wait([api.listPatients('c'), api.listPatients('c'), api.listPatients('c')]);
      expect(results, everyElement(isEmpty));
    });

    expect(server.refreshCalls, 1, reason: 'a rotating refresh token can only be used once');
    final t = await storedTokens();
    expect(t['access'], 'A2');
    expect(t['refresh'], 'R2', reason: 'the session must survive, not be wiped by the losing callers');
  });

  test('the session keeps working over several rounds of expiry', () async {
    final server = FakeAuthServer();
    await withServer(server, (api) async {
      for (var round = 0; round < 3; round++) {
        server.validAccess.clear(); // every token expires
        await Future.wait([api.listPatients('c'), api.listPatients('c')]);
      }
    });
    expect(server.refreshCalls, 3);
    expect((await storedTokens())['refresh'], isNotNull);
  });

  test('a refresh token the server refuses ends the session', () async {
    final server = FakeAuthServer()..validRefresh.clear();
    await withServer(server, (api) async {
      await expectLater(api.listPatients('c'), throwsA(isA<ClinicSystemApiException>().having((e) => e.statusCode, 'status', 401)));
    });
    expect((await storedTokens())['access'], isNull);
    expect((await storedTokens())['refresh'], isNull);
  });

  test('a dropped connection during refresh does NOT log the user out', () async {
    final server = FakeAuthServer()..offline = true;
    await withServer(server, (api) async {
      await expectLater(api.listPatients('c'), throwsA(isA<ClinicSystemApiException>()));
    });
    expect((await storedTokens())['refresh'], 'R1', reason: 'the token is still good; try again when the network is back');

    // Network returns: the very same session recovers by itself.
    server.offline = false;
    await withServer(server, (api) async {
      expect(await api.listPatients('c'), isEmpty);
    });
    expect((await storedTokens())['refresh'], 'R2');
  });

  test('a server error (5xx) during refresh keeps the tokens too', () async {
    final server = FakeAuthServer()..refreshStatus = 503;
    await withServer(server, (api) async {
      await expectLater(api.listPatients('c'), throwsA(isA<ClinicSystemApiException>()));
    });
    expect((await storedTokens())['refresh'], 'R1');
  });

  test('a request that failed with an old token retries with the newer one instead of refreshing again', () async {
    final server = FakeAuthServer();
    await withServer(server, (api) async {
      await api.listPatients('c'); // refreshes once: tokens are now A2/R2
      server.validAccess
        ..clear()
        ..add('A2');
      await api.listPatients('c');
    });
    expect(server.refreshCalls, 1);
  });
}
