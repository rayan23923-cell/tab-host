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
    test('the 4-bit counter wraps from 15 to 0 as a press', () => expect(CameraButtonWatcher.pressesBetween(15, 0), 1));
    test('a reset to zero after a camera restart is not presses', () => expect(CameraButtonWatcher.pressesBetween(5, 0), 0));
    test('the vendor limit: up to 9 presses in one interval count, 10 does not', () {
      expect(CameraButtonWatcher.pressesBetween(0, 9), 9);
      expect(CameraButtonWatcher.pressesBetween(0, 10), 0);
    });
  });

  group('keyCounters (one 4-bit counter per key)', () {
    // Real heartbeats from the lab app: the zoom-in counter (byte 18, high nibble) was 6, then 9 after three presses.
    final before = parseHex('ee ff ee ff da dd 09 00 00 00 11 00 02 c9 01 00 00 00 60 e0 50 00 00 00 00 00 00 00 00');
    final after = parseHex('ee ff ee ff 18 de 09 00 00 00 11 00 02 c9 01 00 00 00 90 e0 50 00 00 00 00 00 00 00 00');

    test('reads the zoom-in counter from real heartbeats and leaves the others at zero', () {
      expect(CameraButtonWatcher.keyCounters(before), {
        CameraKey.photo: 0,
        CameraKey.video: 0,
        CameraKey.zoomIn: 6,
        CameraKey.zoomOut: 0,
        CameraKey.freeze: 0,
        CameraKey.mirror: 0,
      });
      expect(CameraButtonWatcher.keyCounters(after)![CameraKey.zoomIn], 9);
      expect(CameraButtonWatcher.pressesBetween(6, 9), 3);
    });

    test('every nibble maps to its own key', () {
      final hb = Uint8List.fromList(before)
        ..[17] = 0x21 // video 2, photo 1
        ..[18] = 0x43 // zoom in 4, zoom out 3
        ..[21] = 0x65; // mirror 6, freeze 5
      expect(CameraButtonWatcher.keyCounters(hb), {
        CameraKey.photo: 1,
        CameraKey.video: 2,
        CameraKey.zoomIn: 4,
        CameraKey.zoomOut: 3,
        CameraKey.freeze: 5,
        CameraKey.mirror: 6,
      });
    });

    test('a video press (byte 17 +0x10) is not mistaken for a photo press', () {
      final hb = Uint8List.fromList(before)..[17] = 0x10;
      expect(CameraButtonWatcher.counterOf(hb), 0);
    });

    test('ignores anything that is not a heartbeat', () {
      expect(CameraButtonWatcher.keyCounters(Uint8List(5)), isNull);
      expect(CameraButtonWatcher.keyCounters(Uint8List(1416)..[0] = 1), isNull);
    });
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

  test('zoom and other keys are reported per key, photo presses still go to `presses`', () async {
    final watcher = CameraButtonWatcher(port: 47613);
    final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await watcher.dispose();
      sender.close();
    });
    await watcher.start();
    final keys = <CameraKeyEvent>[];
    final photos = <int>[];
    watcher.keyEvents.listen(keys.add);
    watcher.presses.listen(photos.add);

    Future<void> send({int b17 = 0, int b18 = 0}) async {
      final hb = Uint8List.fromList(_real[0])
        ..[17] = b17
        ..[18] = b18;
      while (sender.send(hb, InternetAddress.loopbackIPv4, 47613) == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    await send(b18: 0x60); // baseline: zoom-in counter already at 6 when the app started
    await send(b18: 0x90); // three zoom-in presses
    await send(b18: 0x91); // one zoom-out press
    await send(b17: 0x01, b18: 0x91); // one photo press
    await send(b17: 0x11, b18: 0x91); // one video press
    expect(keys, [
      const CameraKeyEvent(CameraKey.zoomIn, 3),
      const CameraKeyEvent(CameraKey.zoomOut, 1),
      const CameraKeyEvent(CameraKey.photo, 1),
      const CameraKeyEvent(CameraKey.video, 1),
    ]);
    expect(photos, [1], reason: 'only the photo key fires `presses`');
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
