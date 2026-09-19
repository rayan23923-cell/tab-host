import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/patient_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/services/anesok_camera/button_watcher.dart';
import 'package:azo_clinic/services/anesok_camera/camera_client.dart';
import 'package:azo_clinic/services/anesok_camera/camera_control.dart';
import 'package:azo_clinic/services/anesok_camera/hex.dart';
import 'package:azo_clinic/services/anesok_camera/wire.dart';
import 'package:azo_clinic/widgets/anesok_live_camera_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class FakeL10n extends ChangeNotifier implements L10nProvider {
  @override
  String translate(String key, {Map<String, dynamic>? arguments}) => key;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePermissions extends ChangeNotifier implements PermissionProvider {
  FakePermissions({required this.canModifyData});

  @override
  final bool canModifyData;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePatients extends ChangeNotifier implements PatientProvider {
  final uploads = <({String patientId, Uint8List bytes})>[];

  @override
  Future<void> uploadImage(String patientId, File file, {String? templateTag, String? caseTag}) async {
    uploads.add((patientId: patientId, bytes: await file.readAsBytes()));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Camera on loopback: answers the start command and streams one JPEG-shaped frame to the announced port.
class LoopbackCamera {
  LoopbackCamera(this.socket) {
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final cmd = CommandPacket.parseReply(dg.data);
      if (cmd == null || cmd.cmd != CommandPacket.startVideo) return;
      startCommands++;
      final port = dg.data[12] | (dg.data[13] << 8);
      Uint8List pkt(int counter, bool last, List<int> body) => Uint8List.fromList(
          [1, counter, 7, last ? 1 : 0, last ? 2 : 0, 0, 8, 0, 0, 0, 0xE0, 0x50, 0x80, 0x02, 0xE0, 0x01, ...body]);
      final packets = [pkt(10, false, jpeg.sublist(0, 6)), pkt(11, true, jpeg.sublist(6))];
      for (var i = 0; i < packets.length; i++) {
        Timer(Duration(milliseconds: 3 * i), () => _send(packets[i], dg.address, port));
      }
    });
  }

  final RawDatagramSocket socket;
  int startCommands = 0;
  static final jpeg = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 4, 5, 6, 0xFF, 0xD9]);

  void _send(Uint8List data, InternetAddress a, int port) {
    if (socket.send(data, a, port) == 0) Timer(const Duration(milliseconds: 1), () => _send(data, a, port));
  }

  static Future<LoopbackCamera> start() async => LoopbackCamera(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));
}

Widget _app({
  required FakePatients patients,
  required bool canModify,
  required bool active,
  required CameraClient client,
  required CameraButtonWatcher button,
  required Directory temp,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<L10nProvider>.value(value: FakeL10n()),
      ChangeNotifierProvider<PermissionProvider>.value(value: FakePermissions(canModifyData: canModify)),
      ChangeNotifierProvider<PatientProvider>.value(value: patients),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: AnesokLiveCameraTab(
          patientId: 'patient-42',
          active: active,
          client: client,
          control: CameraControl(cameraIp: '127.0.0.1', port: 1, attempts: 1, timeout: const Duration(milliseconds: 30)),
          button: button,
          tempDirectory: () async => temp,
        ),
      ),
    ),
  );
}

/// Widget tests cannot await real sockets on their fake clock, so poll with real time between pumps.
Future<bool> _waitFor(WidgetTester tester, bool Function() condition, {Duration timeout = const Duration(seconds: 4)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (condition()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump();
  }
  return condition();
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('anesok_tab_test'));
  tearDown(() => temp.deleteSync(recursive: true));

  testWidgets('capture saves the live frame into the right patient record', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final button = CameraButtonWatcher(port: 47631);
      final patients = FakePatients();
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: patients, canModify: true, active: true, client: client, button: button, temp: temp));
      expect(await _waitFor(tester, () => find.textContaining('camera_live').evaluate().isNotEmpty), isTrue, reason: 'stream should start');

      await tester.tap(find.byIcon(Icons.camera_alt));
      expect(await _waitFor(tester, () => patients.uploads.isNotEmpty), isTrue, reason: 'capture should upload');

      expect(patients.uploads.single.patientId, 'patient-42');
      expect(patients.uploads.single.bytes, LoopbackCamera.jpeg);
      expect(temp.listSync(), isEmpty, reason: 'temporary file must be removed after upload');

      await tester.pumpWidget(const SizedBox()); // dispose the tab
    });
  });

  testWidgets('the physical camera button captures the same way', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final button = CameraButtonWatcher(port: 47632);
      final patients = FakePatients();
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: patients, canModify: true, active: true, client: client, button: button, temp: temp));
      expect(await _waitFor(tester, () => find.textContaining('camera_live').evaluate().isNotEmpty), isTrue);

      // Heartbeats as the camera sends them: baseline counter 0, then one press.
      final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(sender.close);
      for (final hb in [
        'ee ff ee ff 40 0f 09 00 00 00 11 00 02 c9 01 00 00 00 00 e0 50 00 00 00 00 00 00 00 00',
        'ee ff ee ff 41 0f 09 00 00 00 11 00 02 c9 01 00 00 01 00 e0 50 00 00 00 00 00 00 00 00',
      ]) {
        while (sender.send(parseHex(hb), InternetAddress.loopbackIPv4, 47632) == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      expect(await _waitFor(tester, () => patients.uploads.isNotEmpty), isTrue, reason: 'button press should capture');
      expect(patients.uploads.single.patientId, 'patient-42');

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('without permission nothing is uploaded', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final patients = FakePatients();
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: patients, canModify: false, active: true, client: client, button: CameraButtonWatcher(port: 47633), temp: temp));
      expect(await _waitFor(tester, () => find.textContaining('camera_live').evaluate().isNotEmpty), isTrue);

      final captureButton = tester.widget<ButtonStyleButton>(find.ancestor(of: find.byIcon(Icons.camera_alt), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      expect(captureButton.onPressed, isNull, reason: 'capture button is disabled');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(patients.uploads, isEmpty);

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('an inactive tab never touches the camera, and starts when it becomes active', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final patients = FakePatients();
      final button = CameraButtonWatcher(port: 47634);
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: patients, canModify: true, active: false, client: client, button: button, temp: temp));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      expect(camera.startCommands, 0, reason: 'no start command while another tab is showing');
      expect(client.currentState, CameraState.idle);

      // Same widget, now the selected tab.
      await tester.pumpWidget(_app(patients: patients, canModify: true, active: true, client: client, button: button, temp: temp));
      expect(await _waitFor(tester, () => camera.startCommands > 0), isTrue, reason: 'becoming active starts the stream');

      // ...and leaving the tab releases the camera again.
      await tester.pumpWidget(_app(patients: patients, canModify: true, active: false, client: client, button: button, temp: temp));
      await tester.pump();
      expect(client.currentState, CameraState.idle);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
