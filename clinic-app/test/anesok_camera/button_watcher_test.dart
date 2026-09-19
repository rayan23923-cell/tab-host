import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/services/anesok_camera/button_watcher.dart';
import 'package:azo_clinic/services/anesok_camera/hex.dart';
import 'package:flutter_test/flutter_test.dart';

// Heartbeats captured from the real camera while its button was pressed 5 times (byte 17 = counter).
final _real = [
  'ee ff ee ff 46 0f 09 00 00 00 11 00 02 c9 01 00 00 01 00 e0 50 00 00 00 00 00 00 00 00',
  'ee ff ee ff 47 0f 09 00 00 00 11 00 02 c9 01 00 00 02 00 e0 50 00 00 00 00 00 00 00 00',
  'ee ff ee ff 49 0f 09 00 00 00 11 00 02 c9 01 00 00 03 00 e0 50 00 00 00 00 00 00 00 00',
  'ee ff ee ff 4a 0f 09 00 00 00 11 00 02 c9 01 00 00 04 00 e0 50 00 00 00 00 00 00 00 00',
  'ee ff ee ff 4e 0f 09 00 00 00 11 00 02 c9 01 00 00 05 00 e0 50 00 00 00 00 00 00 00 00',
].map(parseHex).toList();

void main() {
  group('counterOf', () {
    test('reads the press counter from real heartbeats', () {
      expect(_real.map(CameraButtonWatcher.counterOf), [1, 2, 3, 4, 5]);
    });

    test('ignores anything that is not a heartbeat', () {
      expect(CameraButtonWatcher.counterOf(Uint8List(5)), isNull);
      expect(CameraButtonWatcher.counterOf(parseHex('ee ff ee ff 01 00 04 00 01 00 00 00')), isNull);
      // A video packet
      expect(CameraButtonWatcher.counterOf(Uint8List(1416)..[0] = 1), isNull);
    });
  });

  group('pressesBetween', () {
    test('first reading is only a baseline', () => expect(CameraButtonWatcher.pressesBetween(null, 7), 0));
    test('no change means no press', () => expect(CameraButtonWatcher.pressesBetween(4, 4), 0));
    test('one step is one press', () => expect(CameraButtonWatcher.pressesBetween(4, 5), 1));
    test('two presses inside one heartbeat interval are counted', () => expect(CameraButtonWatcher.pressesBetween(4, 6), 2));
    test('8-bit wrap-around counts as a press', () => expect(CameraButtonWatcher.pressesBetween(255, 0), 1));
    test('a reset to zero after a camera restart is not presses', () => expect(CameraButtonWatcher.pressesBetween(5, 0), 0));
  });

  test('fires once per press over UDP and ignores the first heartbeat', () async {
    final watcher = CameraButtonWatcher(port: 47611);
    final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await watcher.dispose();
      sender.close();
    });
    await watcher.start();

    final got = <int>[];
    watcher.presses.listen(got.add);
    for (final hb in [
      parseHex('ee ff ee ff 40 0f 09 00 00 00 11 00 02 c9 01 00 00 00 00 e0 50 00 00 00 00 00 00 00 00'), // baseline 0
      _real[0],
      _real[0], // repeat heartbeat, no new press
      _real[1],
    ]) {
      while (sender.send(hb, InternetAddress.loopbackIPv4, 47611) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(got, [1, 1]);
  });

  test('status is emitted on the first heartbeat and again only when it changes', () async {
    final watcher = CameraButtonWatcher(port: 47612);
    final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await watcher.dispose();
      sender.close();
    });
    await watcher.start();
    final got = <int>[];
    watcher.status.listen((st) => got.add(st.batteryPercent));

    Future<void> send(int raw) async {
      final hb = Uint8List.fromList(_real[0])
        ..[13] = raw & 0xFF
        ..[14] = raw >> 8;
      while (sender.send(hb, InternetAddress.loopbackIPv4, 47612) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    await send(0x01C9); // 100 %
    await send(0x01C9); // same again: no event
    await send(0x00A0); // 80 %
    expect(got, [100, 80]);
    expect(watcher.lastStatus!.batteryPercent, 80);
  });
}
