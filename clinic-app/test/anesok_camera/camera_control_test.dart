import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/services/anesok_camera/camera_control.dart';
import 'package:azo_clinic/services/anesok_camera/hex.dart';
import 'package:azo_clinic/services/anesok_camera/wire.dart';
import 'package:flutter_test/flutter_test.dart';

/// Real reply of the ANESOK-401 to command 0x01 (captured 2026-09-19).
final _deviceInfoReply = parseHex(
  'ee ff ee ff 01 00 01 00 01 00 80 00 01 59 50 43 00 5b 25 75 5d 75 73 65 72 5f 73 74 61 5f 61 64 '
  '64 3a 25 78 20 25 78 20 25 78 20 25 78 54 58 38 30 36 2d 58 52 48 2d 34 30 31 00 59 50 43 00 5b '
  '25 75 5d 75 73 65 72 5f 73 74 61 5f 61 56 32 34 00 54 58 38 30 36 2d 58 52 48 2d 34 30 41 4e 45 '
  '53 4f 4b 2d 34 30 31 2d 31 32 65 35 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 d8 83 32 '
  '95 e0 50 00 c9 01 00 00 67 6b 64 66',
);

/// A camera that keeps one light channel and answers like the real one: the reply to a light
/// command is the request with the current state in the payload.
class FakeControlCamera {
  FakeControlCamera(this.socket) {
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null || dropNext-- > 0) return;
      final d = Uint8List.fromList(dg.data);
      final cmd = d[6] | (d[7] << 8);
      if (cmd == CommandPacket.led) {
        final write = d[12] & 0x10 != 0;
        if (write) {
          on = d[13] != 0;
          level = d[14];
        }
        d[13] = on ? 1 : 0;
        d[14] = level;
        socket.send(d, dg.address, dg.port);
      } else if (cmd == CommandPacket.deviceInfo) {
        socket.send(Uint8List.fromList(_deviceInfoReply)..[4] = d[4]..[5] = d[5], dg.address, dg.port);
      }
    });
  }

  final RawDatagramSocket socket;
  bool on = true;
  int level = 100;
  int dropNext = 0;

  static Future<FakeControlCamera> start() async =>
      FakeControlCamera(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));
}

void main() {
  group('packets (bytes captured from the real camera)', () {
    test('LED get for channel 1', () {
      expect(CommandPacket.buildLedGet(counter: 1), parseHex('ee ff ee ff 01 00 0a 00 01 00 03 00 01 00 00'));
    });

    test('LED set on/30 is the packet the camera accepted and echoed', () {
      expect(CommandPacket.buildLedSet(counter: 2, on: true, level: 30), parseHex('ee ff ee ff 02 00 0a 00 01 00 03 00 11 01 1e'));
    });

    test('LED level is clamped to 0-100', () {
      expect(CommandPacket.buildLedSet(counter: 0, on: true, level: 250)[14], 100);
      expect(CommandPacket.buildLedSet(counter: 0, on: true, level: -5)[14], 0);
    });
  });

  group('DeviceInfo.parse', () {
    test('reads model, SSID, firmware and MAC from the real reply', () {
      final info = DeviceInfo.parse(_deviceInfoReply);
      expect(info.model, 'TX806-XRH-401');
      expect(info.ssid, 'ANESOK-401-12e5');
      expect(info.firmware, 'V24');
      expect(info.mac, 'd8:83:32:95:e0:50');
    });

    test('tolerates a short reply', () {
      final info = DeviceInfo.parse(Uint8List(20));
      expect(info.model, isNull);
      expect(info.mac, isNull);
    });
  });

  group('CameraControl against a fake camera', () {
    late FakeControlCamera camera;
    late CameraControl control;

    setUp(() async {
      camera = await FakeControlCamera.start();
      control = CameraControl(cameraIp: '127.0.0.1', port: camera.socket.port, timeout: const Duration(milliseconds: 200));
    });
    tearDown(() => camera.socket.close());

    test('readLed returns the camera state', () async {
      expect(await control.readLed(), const LedState(on: true, level: 100));
    });

    test('setLed changes the state and verifies by reading it back', () async {
      expect(await control.setLed(on: true, level: 30), const LedState(on: true, level: 30));
      expect(camera.level, 30);
      final off = await control.setLed(on: false, level: 30);
      expect(off.on, isFalse);
    });

    test('retries when a datagram is lost', () async {
      camera.dropNext = 1;
      expect(await control.readLed(), const LedState(on: true, level: 100));
    });

    test('times out with a clear error when the camera is silent', () async {
      camera.dropNext = 100;
      await expectLater(control.readLed(), throwsA(isA<CameraTimeout>()));
    });

    test('readDeviceInfo parses the reply', () async {
      expect((await control.readDeviceInfo()).model, 'TX806-XRH-401');
    });
  });
}
