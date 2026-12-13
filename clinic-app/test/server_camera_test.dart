import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:azo_clinic/platform/camera_socket.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:azo_clinic/services/server_camera_service.dart';
import 'package:azo_clinic/widgets/server_camera_live_tab.dart';
import 'package:azo_clinic/widgets/server_camera_settings_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class FakeL10n extends ChangeNotifier implements L10nProvider {
  FakeL10n({this.isArabic = true});
  @override
  final bool isArabic;
  @override
  String translate(String key, {Map<String, dynamic>? arguments}) => key;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePermissions extends ChangeNotifier implements PermissionProvider {
  FakePermissions({this.canModifyData = true, this.manager = false});
  @override
  final bool canModifyData;
  final bool manager;
  @override
  bool canAccess(String feature) => manager;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeService implements ServerCameraService {
  FakeService(this.cameras);
  final List<ServerCameraInfo> cameras;
  @override
  Future<ServerCameraList> list() async => ServerCameraList(cameras: cameras);
  final checked = <ServerCameraInfo>[];
  @override
  Future<CameraCheckReport> check({String? id, ServerCameraInfo? camera, String password = '', required bool arabic}) async {
    if (camera != null) checked.add(camera);
    return const CameraCheckReport(ok: true, steps: [CameraCheckStep(key: 'device', ok: true, title: 'الكاميرا ترد', detail: '')]);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSocket implements CameraSocket {
  final controller = StreamController<CameraSocketMessage>();
  bool closed = false;
  final sent = <String>[];
  @override
  Stream<CameraSocketMessage> get messages => controller.stream;
  @override
  void send(String text) => sent.add(text);
  @override
  Future<void> close() async {
    closed = true;
    await controller.close();
  }

  void status(String state, {int presses = 0, String? messageAr}) => controller.add(CameraSocketMessage.text(jsonEncode({
        'type': 'status',
        'state': state,
        'photoPresses': presses,
        'fps': 12,
        if (messageAr != null) 'messageAr': messageAr,
      })));
}

final jpeg = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]);

ServerCameraInfo cam(String id, String name, int order) =>
    ServerCameraInfo(id: id, name: name, kind: 'mjpeg', address: '10.0.0.$order', port: 80, order: order);

void main() {
  group('server camera data', () {
    test('status lines parse and anything else is ignored', () {
      final s = ServerCameraStatus.tryParse(jsonEncode({
        'type': 'status',
        'state': 'error',
        'code': 'NO_VIDEO',
        'messageAr': 'لا تصل الصورة',
        'messageEn': 'No video',
        'fps': 0,
        'photoPresses': 3,
        'battery': 80,
      }))!;
      expect(s.state, ServerCameraState.error);
      expect(s.code, 'NO_VIDEO');
      expect(s.message(arabic: true), 'لا تصل الصورة');
      expect(s.message(arabic: false), 'No video');
      expect(s.battery, 80);
      expect(ServerCameraStatus.tryParse('not json'), isNull);
      expect(ServerCameraStatus.tryParse('{"type":"other"}'), isNull);
    });

    test('the camera list keeps the clinic order', () {
      final list = ServerCameraList.fromJson({
        'cameras': [
          {'id': 'b', 'name': 'B', 'order': 2},
          {'id': 'a', 'name': 'A', 'order': 1},
        ],
        'serverAddresses': ['192.168.1.20'],
      });
      expect(list.cameras.map((c) => c.id), ['a', 'b']);
      expect(list.serverAddresses, ['192.168.1.20']);
    });

    test('check report picks the language', () {
      final json = {
        'ok': false,
        'steps': [
          {'key': 'port', 'ok': false, 'titleAr': 'المنفذ', 'titleEn': 'Port', 'detailAr': 'مغلق', 'detailEn': 'closed'},
        ],
        'openPorts': [8080],
      };
      expect(CameraCheckReport.fromJson(json, arabic: true).steps.single.detail, 'مغلق');
      expect(CameraCheckReport.fromJson(json, arabic: false).steps.single.title, 'Port');
      expect(CameraCheckReport.fromJson(json, arabic: false).openPorts, [8080]);
    });

    test('the live address follows the server, with wss behind https', () {
      final live = ServerCameraLive(cameraId: 'cam 1', baseUrl: 'https://clinic.example:8443', fps: 5, token: () async => 't');
      final uri = live.liveUri();
      expect(uri.scheme, 'wss');
      expect(uri.port, 8443);
      expect(uri.path, '/api/v1/cameras/cam%201/live');
      expect(uri.queryParameters['fps'], '5');
      expect(uri.queryParameters['ack'], '1');
      expect(ServerCameraLive(cameraId: 'x', baseUrl: 'http://192.168.1.5:8080', token: () async => 't').liveUri().scheme, 'ws');
    });
  });

  group('ServerCameraLive', () {
    test('passes pictures on, counts button presses and reconnects after a drop', () async {
      final sockets = <FakeSocket>[];
      final live = ServerCameraLive(
        cameraId: 'a',
        baseUrl: 'http://127.0.0.1:8080',
        token: () async => 'token',
        reconnectDelay: const Duration(milliseconds: 20),
        connector: (uri, token) async {
          expect(token, 'token');
          final s = FakeSocket();
          sockets.add(s);
          return s;
        },
      );
      final presses = <int>[];
      final frames = <Uint8List>[];
      live.buttonPresses.listen(presses.add);
      live.frames.listen(frames.add);
      live.start();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(sockets, hasLength(1));

      sockets.first.status('live', presses: 4);
      sockets.first.controller.add(CameraSocketMessage.picture(jpeg));
      sockets.first.status('live', presses: 5);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(frames.single, jpeg);
      expect(sockets.first.sent, ['ack']);
      expect(live.latestFrame, jpeg);
      expect(presses, [1]);
      expect(live.currentStatus.state, ServerCameraState.live);

      await sockets.first.controller.close();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(live.currentStatus.code, 'RECONNECTING');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(sockets, hasLength(2));

      await live.dispose();
      expect(sockets.last.closed, isTrue);
    });

    test('says so when the server cannot be reached', () async {
      final live = ServerCameraLive(
        cameraId: 'a',
        baseUrl: 'http://127.0.0.1:8080',
        token: () async => 'token',
        reconnectDelay: const Duration(seconds: 30),
        connector: (uri, token) async => throw StateError('refused'),
      );
      live.start();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(live.currentStatus.state, ServerCameraState.error);
      expect(live.currentStatus.code, 'SERVER_UNREACHABLE');
      await live.dispose();
    });
  });

  group('camera settings', () {
    test('server validation errors read in plain words', () {
      expect(cameraErrorText(ClinicSystemApiException('INVALID_CAMERA', 'Camera name is required'), arabic: true), 'اكتب اسماً للكاميرا.');
      expect(cameraErrorText(ClinicSystemApiException('INVALID_CAMERA', 'Camera address is required'), arabic: false), contains('address'));
      expect(cameraErrorText(ClinicSystemApiException('X', 'something else'), arabic: true), 'something else');
      expect(cameraErrorText(ClinicSystemApiException('NOT_FOUND', 'Not found', statusCode: 404), arabic: true), contains('حدّث تطبيق السيرفر'));
    });

    testWidgets('a new camera can be checked before it has a name, but not saved without one', (tester) async {
      final service = FakeService(const []);
      await tester.pumpWidget(ChangeNotifierProvider<L10nProvider>.value(
        value: FakeL10n(),
        child: MaterialApp(home: ServerCameraSettingsSheet(service: service)),
      ));
      await tester.pump();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('فحص'));
      await tester.pumpAndSettle();
      // An older server still wants a name, so the address stands in for it during a check.
      expect(service.checked.last.name, '192.168.1.1');
      expect(service.checked.last.address, '192.168.1.1');
      expect(find.text('كل شيء يعمل، والصورة تصل.'), findsOneWidget);
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ'));
      await tester.pump();
      expect(find.textContaining('اكتب اسماً للكاميرا'), findsOneWidget);
    });
  });

  group('ServerCameraLiveTab', () {
    Widget host(Widget child, {FakePermissions? permissions}) => MultiProvider(
          providers: [
            ChangeNotifierProvider<L10nProvider>.value(value: FakeL10n()),
            ChangeNotifierProvider<PermissionProvider>.value(value: permissions ?? FakePermissions()),
          ],
          child: MaterialApp(home: Scaffold(body: child)),
        );

    testWidgets('shows cameras in order, streams the chosen one, and saves on the camera button', (tester) async {
      final sockets = <String, FakeSocket>{};
      final saved = <Uint8List>[];
      final lives = <String, ServerCameraLive>{};
      await tester.pumpWidget(host(ServerCameraLiveTab(
        patientId: 'p1',
        active: true,
        service: FakeService([cam('a', 'الأولى', 1), cam('b', 'الثانية', 2)]),
        liveFactory: (id) => lives[id] = ServerCameraLive(
          cameraId: id,
          baseUrl: 'http://127.0.0.1:8080',
          token: () async => 't',
          connector: (uri, token) async => sockets[id] = FakeSocket(),
        ),
        saver: (context, patientId, bytes) async => saved.add(bytes),
      )));
      await tester.pump();
      await tester.pump();

      // Numbered chips in the clinic's order; the picture is labelled with the same number.
      expect(find.descendant(of: find.byKey(const ValueKey('camera-chip-a')), matching: find.text('1. الأولى')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('camera-chip-b')), matching: find.text('2. الثانية')), findsOneWidget);
      expect(sockets.keys, ['a']);

      sockets['a']!.status('live', presses: 1);
      sockets['a']!.controller.add(CameraSocketMessage.picture(jpeg));
      sockets['a']!.status('live', presses: 2);
      await tester.pump();
      await tester.pump();
      expect(saved, [jpeg]);

      // Show all: the second camera starts streaming too.
      await tester.tap(find.byKey(const ValueKey('camera-show-all')));
      await tester.pump();
      await tester.pump();
      expect(sockets.keys.toSet(), {'a', 'b'});

      // Hidden: every stream stops.
      await tester.pumpWidget(host(ServerCameraLiveTab(
        patientId: 'p1',
        active: false,
        service: FakeService(const []),
        saver: (context, patientId, bytes) async {},
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(lives.values.where((l) => l.isRunning), isEmpty);
      expect(
        {for (final e in sockets.entries) e.key: e.value.closed},
        {'a': true, 'b': true},
      );
    });

    testWidgets('an error shows the server reason and a check button', (tester) async {
      final sockets = <FakeSocket>[];
      await tester.pumpWidget(host(ServerCameraLiveTab(
        patientId: 'p1',
        active: true,
        service: FakeService([cam('a', 'الأولى', 1)]),
        liveFactory: (id) => ServerCameraLive(
          cameraId: id,
          baseUrl: 'http://127.0.0.1:8080',
          token: () async => 't',
          connector: (uri, token) async {
            final s = FakeSocket();
            sockets.add(s);
            return s;
          },
        ),
      )));
      await tester.pump();
      await tester.pump();
      sockets.single.status('error', messageAr: 'المنفذ 8080 مغلق');
      await tester.pump();
      await tester.pump();
      expect(find.text('المنفذ 8080 مغلق'), findsOneWidget);
      expect(find.text('فحص الاتصال'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no cameras: managers get an add button, others a hint', (tester) async {
      await tester.pumpWidget(host(
        ServerCameraLiveTab(patientId: 'p1', active: true, service: FakeService(const [])),
        permissions: FakePermissions(manager: true),
      ));
      await tester.pump();
      expect(find.text('إضافة كاميرا'), findsOneWidget);

      await tester.pumpWidget(host(
        ServerCameraLiveTab(key: const ValueKey('other'), patientId: 'p1', active: true, service: FakeService(const [])),
      ));
      await tester.pump();
      expect(find.textContaining('اطلب من مدير العيادة'), findsOneWidget);
    });
  });
}
