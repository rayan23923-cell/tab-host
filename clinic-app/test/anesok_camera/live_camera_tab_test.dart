import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/patient_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/services/anesok_camera/button_watcher.dart';
import 'package:azo_clinic/services/anesok_camera/camera_client.dart';
import 'package:azo_clinic/services/anesok_camera/camera_control.dart';
import 'package:azo_clinic/services/anesok_camera/camera_defaults.dart';
import 'package:azo_clinic/services/anesok_camera/hex.dart';
import 'package:azo_clinic/services/anesok_camera/wire.dart';
import 'package:azo_clinic/services/wifi_switch_service.dart';
import 'package:azo_clinic/widgets/anesok_live_camera_tab.dart';
import 'package:azo_clinic/widgets/anesok_live_frame_view.dart';
import 'package:azo_clinic/widgets/anesok_zoomable_frame.dart';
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

/// Records what the tab asked for instead of touching a real platform channel (there is none
/// under `flutter test`) — the fixed [joinResult]/[leaveResult] let a test choose which of the
/// three real outcomes ([WifiSwitchOutcome.applied]/`.openedPanel`/`.failed`) to simulate.
class FakeWifiSwitch implements WifiSwitchService {
  FakeWifiSwitch({this.joinResult = WifiSwitchOutcome.applied, this.leaveResult = WifiSwitchOutcome.applied});

  WifiSwitchOutcome joinResult;
  WifiSwitchOutcome leaveResult;
  final joinedSsids = <String>[];
  final leftSsids = <String>[];

  @override
  Future<WifiSwitchOutcome> joinOpenNetwork(String ssid) async {
    joinedSsids.add(ssid);
    return joinResult;
  }

  @override
  Future<WifiSwitchOutcome> leaveOpenNetwork(String ssid) async {
    leftSsids.add(ssid);
    return leaveResult;
  }

  @override
  bool get switchesSilently => true;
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

/// Fake camera on loopback for the general command port: answers LED get/set like the real
/// hardware ([CommandPacket.led]), with mutable state a test can also poke directly to simulate
/// something other than this tab changing the light — the camera's own physical button, or
/// another device/app on the same clinic Wi-Fi camera.
class LoopbackLed {
  LoopbackLed(this.socket) {
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final cmd = CommandPacket.parseReply(dg.data);
      if (cmd == null || cmd.cmd != CommandPacket.led || dg.data.length < 15) return;
      final channel = dg.data[12] & 0x0F;
      final isSet = dg.data[12] & 0x10 != 0;
      if (isSet) {
        on = dg.data[13] != 0;
        level = dg.data[14];
      }
      final reply = CommandPacket.build(CommandPacket.led, counter: cmd.counter, payload: [channel, on ? 1 : 0, level]);
      socket.send(reply, dg.address, dg.port);
    });
  }

  final RawDatagramSocket socket;
  bool on = true;
  int level = 50;

  static Future<LoopbackLed> start({bool on = true, int level = 50}) async {
    final camera = LoopbackLed(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));
    camera.on = on;
    camera.level = level;
    return camera;
  }
}

Widget _app({
  required FakePatients patients,
  required bool canModify,
  required bool active,
  required CameraClient client,
  required CameraButtonWatcher button,
  required Directory temp,
  CameraZoomController? zoom,
  CameraControl? control,
  WifiSwitchService? wifiSwitch,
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
          control: control ?? CameraControl(cameraIp: '127.0.0.1', port: 1, attempts: 1, timeout: const Duration(milliseconds: 30)),
          button: button,
          zoom: zoom,
          tempDirectory: () async => temp,
          wifiSwitch: wifiSwitch,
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

/// Waits until the tab shows "live" AND the first complete frame has reached it (the state flips on the first
/// datagram, a few ms before the frame is assembled; capturing in that gap has nothing to save).
Future<void> _waitForLive(WidgetTester tester) async {
  expect(await _waitFor(tester, () => find.textContaining('camera_live').evaluate().isNotEmpty), isTrue, reason: 'stream should start');
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await tester.pump();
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
      await _waitForLive(tester);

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
      await _waitForLive(tester);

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
      await _waitForLive(tester);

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

  Future<void> sendHeartbeats(int port, List<({int b17, int b18})> beats) async {
    final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    try {
      for (final b in beats) {
        final hb = parseHex('ee ff ee ff 40 0f 09 00 00 00 11 00 02 c9 01 00 00 00 00 e0 50 00 00 00 00 00 00 00 00')
          ..[17] = b.b17
          ..[18] = b.b18;
        while (sender.send(hb, InternetAddress.loopbackIPv4, port) == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    } finally {
      sender.close();
    }
  }

  testWidgets("the camera's single zoom key steps through the levels and returns to 1x after the biggest", (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final zoom = CameraZoomController();
      final button = CameraButtonWatcher(port: 47635);
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: FakePatients(), canModify: true, active: true, client: client, button: button, temp: temp, zoom: zoom));
      await _waitForLive(tester);
      expect(zoom.zoom, 1.0);

      // Baseline (counter already at 6), then three presses: 1.5x, 2x, 2.5x.
      await sendHeartbeats(47635, [(b17: 0, b18: 0x60), (b17: 0, b18: 0x90)]);
      expect(await _waitFor(tester, () => zoom.zoom > 1.0), isTrue);
      expect(zoom.zoom, 2.5);

      // Two more: 3x, 4x. Then 5x, and the press after the biggest level goes back to no zoom.
      await sendHeartbeats(47635, [(b17: 0, b18: 0xB0)]);
      expect(await _waitFor(tester, () => zoom.zoom > 2.9), isTrue);
      expect(zoom.zoom, 4.0);
      await sendHeartbeats(47635, [(b17: 0, b18: 0xC0)]);
      expect(await _waitFor(tester, () => zoom.zoom > 4.5), isTrue);
      expect(zoom.zoom, 5.0);
      await sendHeartbeats(47635, [(b17: 0, b18: 0xD0)]);
      expect(await _waitFor(tester, () => zoom.zoom == 1.0), isTrue, reason: 'wraps back to no zoom');

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('zoom keys do nothing while the tab is not the visible one', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final zoom = CameraZoomController();
      final button = CameraButtonWatcher(port: 47636);
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: FakePatients(), canModify: true, active: false, client: client, button: button, temp: temp, zoom: zoom));
      // Inactive: the watcher is not even listening, so nothing can zoom.
      await sendHeartbeats(47636, [(b17: 0, b18: 0x00), (b17: 0, b18: 0x30)]);
      await tester.pump();
      expect(zoom.zoom, 1.0);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('on-screen zoom buttons change the zoom, respect the limits and reset', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final zoom = CameraZoomController();
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: FakePatients(), canModify: true, active: true, client: client, button: CameraButtonWatcher(port: 47637), temp: temp, zoom: zoom));
      await _waitForLive(tester);

      IconButton zoomButton(IconData icon) => tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));
      expect(zoomButton(Icons.zoom_out).onPressed, isNull, reason: 'already at 1x');

      await tester.tap(find.byIcon(Icons.zoom_in));
      await tester.pump();
      expect(zoom.zoom, 1.25);
      expect(find.text('1.3\u00d7'), findsOneWidget);
      expect(zoomButton(Icons.zoom_out).onPressed, isNotNull);

      for (var i = 0; i < 12; i++) {
        zoom.zoomIn();
      }
      await tester.pump();
      expect(zoom.zoom, CameraZoomController.maxZoom);
      expect(zoomButton(Icons.zoom_in).onPressed, isNull, reason: 'capped at 5x');

      await tester.tap(find.text('5.0\u00d7'));
      await tester.pump();
      expect(zoom.zoom, 1.0);

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('full screen: opens a page with the picture, capture and zoom, and exits back to the tab', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final patients = FakePatients();
      final zoom = CameraZoomController();
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: patients, canModify: true, active: true, client: client, button: CameraButtonWatcher(port: 47638), temp: temp, zoom: zoom));
      await _waitForLive(tester);
      expect(find.byType(FloatingActionButton), findsNothing);

      await tester.tap(find.byIcon(Icons.fullscreen));
      expect(await _waitFor(tester, () => find.byIcon(Icons.fullscreen_exit).evaluate().isNotEmpty), isTrue, reason: 'full-screen page opens');
      expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget, reason: 'large capture button only in full screen');
      expect(find.byType(LiveFrameView), findsOneWidget, reason: 'only one picture is decoded at a time');

      // Zoom from the full-screen page, then capture from it.
      await tester.tap(find.byIcon(Icons.zoom_in));
      await tester.pump();
      expect(zoom.zoom, 1.25);
      await tester.tap(find.byType(FloatingActionButton));
      expect(await _waitFor(tester, () => patients.uploads.isNotEmpty), isTrue, reason: 'capture works from full screen');
      expect(patients.uploads.single.patientId, 'patient-42');

      await tester.tap(find.byIcon(Icons.fullscreen_exit));
      expect(await _waitFor(tester, () => find.byIcon(Icons.fullscreen).evaluate().isNotEmpty), isTrue, reason: 'back on the tab');
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);
      expect(find.byType(LiveFrameView), findsOneWidget);
      expect(zoom.zoom, 1.25, reason: 'zoom survives leaving full screen');

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the rotate button turns the picture 90 degrees at a time, all the way round', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      addTearDown(camera.socket.close);

      await tester.pumpWidget(_app(patients: FakePatients(), canModify: true, active: true, client: client, button: CameraButtonWatcher(port: 47639), temp: temp));
      await _waitForLive(tester);

      int turns() => tester.widget<RotatedBox>(find.descendant(of: find.byType(ZoomableFrame), matching: find.byType(RotatedBox))).quarterTurns;
      final seen = <int>[turns()];
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byIcon(Icons.rotate_90_degrees_cw));
        await tester.pump();
        seen.add(turns());
      }
      expect(seen, [0, 1, 2, 3, 0]);

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the light slider follows a change made outside this tab', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final led = await LoopbackLed.start(on: true, level: 50);
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final control = CameraControl(cameraIp: '127.0.0.1', port: led.socket.port, attempts: 1, timeout: const Duration(milliseconds: 200));
      addTearDown(camera.socket.close);
      addTearDown(led.socket.close);

      await tester.pumpWidget(_app(
        patients: FakePatients(),
        canModify: true,
        active: true,
        client: client,
        button: CameraButtonWatcher(port: 47640),
        temp: temp,
        control: control,
      ));
      await _waitForLive(tester);

      expect(await _waitFor(tester, () => tester.widget<Slider>(find.byType(Slider)).value == 50),
          isTrue, reason: 'reads the real level on connect');

      // Something other than this tab changes the light — the camera's own physical button, or
      // another device/app pointed at the same clinic Wi-Fi camera — without this tab's slider
      // or light button ever being touched.
      led.on = true;
      led.level = 80;

      expect(
        await _waitFor(tester, () => tester.widget<Slider>(find.byType(Slider)).value == 80, timeout: const Duration(seconds: 8)),
        isTrue,
        reason: 'the periodic poll should pick up the externally-changed level',
      );
      expect(find.text('80%'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the poll never overwrites a drag in progress', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final led = await LoopbackLed.start(on: true, level: 50);
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      final control = CameraControl(cameraIp: '127.0.0.1', port: led.socket.port, attempts: 1, timeout: const Duration(milliseconds: 200));
      addTearDown(camera.socket.close);
      addTearDown(led.socket.close);

      await tester.pumpWidget(_app(
        patients: FakePatients(),
        canModify: true,
        active: true,
        client: client,
        button: CameraButtonWatcher(port: 47641),
        temp: temp,
        control: control,
      ));
      await _waitForLive(tester);
      expect(await _waitFor(tester, () => tester.widget<Slider>(find.byType(Slider)).value == 50), isTrue);

      // The camera reporting a different level mid-drag must not yank the thumb out from under
      // the doctor's finger.
      led.level = 10;
      await tester.drag(find.byType(Slider), const Offset(40, 0));
      await tester.pump();
      final duringDrag = tester.widget<Slider>(find.byType(Slider)).value;
      await Future<void>.delayed(const Duration(seconds: 4));
      await tester.pump();
      // closeTo, not equals: dragging to an exact pixel offset is itself subject to floating-point
      // noise, unrelated to the poll-vs-drag guard this test is actually checking.
      expect(tester.widget<Slider>(find.byType(Slider)).value, closeTo(duringDrag, 0.01), reason: 'poll must not fire while dragging');

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the Wi-Fi buttons ask for the camera SSID prefix and show what actually happened', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      addTearDown(camera.socket.close);

      // iOS-shaped result: the switch actually applied, no picker involved.
      final wifi = FakeWifiSwitch(joinResult: WifiSwitchOutcome.applied, leaveResult: WifiSwitchOutcome.applied);
      await tester.pumpWidget(_app(
        patients: FakePatients(),
        canModify: true,
        active: true,
        client: client,
        button: CameraButtonWatcher(port: 47642),
        temp: temp,
        wifiSwitch: wifi,
      ));
      await _waitForLive(tester);

      await tester.tap(find.text('camera_join_wifi'));
      await tester.pump();
      expect(wifi.joinedSsids, [CameraDefaults.ssidPrefix]);
      expect(find.text('camera_wifi_joined'), findsOneWidget);

      await tester.tap(find.text('camera_leave_wifi'));
      await tester.pump();
      expect(wifi.leftSsids, [CameraDefaults.ssidPrefix]);
      expect(find.text('camera_wifi_left'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('Android-shaped outcome: the button says a panel was opened, not that it switched', (tester) async {
    await tester.runAsync(() async {
      final camera = await LoopbackCamera.start();
      final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
      addTearDown(camera.socket.close);

      final wifi = FakeWifiSwitch(joinResult: WifiSwitchOutcome.openedPanel);
      await tester.pumpWidget(_app(
        patients: FakePatients(),
        canModify: true,
        active: true,
        client: client,
        button: CameraButtonWatcher(port: 47643),
        temp: temp,
        wifiSwitch: wifi,
      ));
      await _waitForLive(tester);

      await tester.tap(find.text('camera_join_wifi'));
      await tester.pump();
      // Never claims the switch happened when all it actually did was open the system panel.
      expect(find.text('camera_wifi_joined'), findsNothing);
      expect(find.text('camera_wifi_panel_opened'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
