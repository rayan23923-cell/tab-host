import 'dart:typed_data';

import 'package:azo_clinic/services/anesok_camera/hex.dart';
import 'package:azo_clinic/services/anesok_camera/wire.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List video(int counter, int frame, {required bool last, int inFrame = 0, int payloadLen = 4, int fill = 0}) {
  final d = Uint8List(16 + payloadLen)
    ..[0] = 1
    ..[1] = counter & 0xFF
    ..[2] = frame & 0xFF
    ..[3] = last ? 1 : 0
    ..[4] = inFrame & 0xFF
    ..[5] = inFrame >> 8
    ..setRange(6, 16, const [8, 0, 0, 0, 0xE0, 0x50, 0x80, 0x02, 0xE0, 0x01]);
  for (var i = 16; i < d.length; i++) {
    d[i] = fill;
  }
  return d;
}

void main() {
  commandPacketTests();
  cameraStatusTests();

  group('ControlPacket', () {
    // Real heartbeat captured from the camera (counter 0x07a2).
    final captured = parseHex('ee ff ee ff a2 07 09 00 00 00 11 00 02 c9 01 00 00 00 00 e0 50 00 00 00 00 00 00 00 00');

    test("build reproduces the camera's own heartbeat byte for byte", () {
      expect(ControlPacket.build(0x11, counter: 0x07A2), captured);
    });

    test('parse extracts cmd and little-endian counter', () {
      final h = ControlPacket.parse(captured)!;
      expect(h.cmd, 0x11);
      expect(h.counter, 0x07A2);
    });

    test('parse rejects non-control data', () {
      expect(ControlPacket.parse(Uint8List.fromList([1, 2, 3])), isNull);
      expect(ControlPacket.parse(Uint8List(29)), isNull);
    });
  });

  group('VideoPacket', () {
    test('parses the header of a real end-of-frame packet', () {
      // 01 68 79 01 18 00 08 00 00 00 e0 50 80 02 e0 01 …  (captured, 1285 bytes on the wire)
      final raw = Uint8List(1285)..setRange(0, 16, parseHex('01 68 79 01 18 00 08 00 00 00 e0 50 80 02 e0 01'));
      final p = VideoPacket.parse(raw)!;
      expect(p.packetCounter, 0x68);
      expect(p.frameNumber, 0x79);
      expect(p.isLast, isTrue);
      expect(p.packetsInFrame, 24);
      expect(p.payload.length, 1285 - 16);
    });

    test('rejects heartbeats and truncated datagrams', () {
      expect(VideoPacket.parse(ControlPacket.build(0x11)), isNull);
      expect(VideoPacket.parse(Uint8List(16)), isNull);
    });
  });

  group('FrameAssembler', () {
    List<Uint8List> frame(int firstCounter, int frameNo, int n, {int fill = 7}) => [
          for (var i = 0; i < n; i++)
            video(firstCounter + i, frameNo, last: i == n - 1, inFrame: i == n - 1 ? n : 0, fill: fill + i),
        ];

    Uint8List? feed(FrameAssembler a, List<Uint8List> pkts) {
      Uint8List? out;
      for (final d in pkts) {
        out = a.add(VideoPacket.parse(d)!) ?? out;
      }
      return out;
    }

    test('delivers a complete frame with payloads concatenated in order', () {
      final a = FrameAssembler();
      final out = feed(a, frame(10, 1, 3))!;
      expect(out.length, 12);
      expect(out.sublist(0, 4), [7, 7, 7, 7]);
      expect(out.sublist(8), [9, 9, 9, 9]);
      expect(a.delivered, 1);
    });

    test('drops a frame with a lost middle packet instead of delivering corruption', () {
      final a = FrameAssembler();
      final pkts = frame(10, 1, 4)..removeAt(1);
      expect(feed(a, pkts), isNull);
      expect(a.dropped, 1);
    });

    test('drops a frame whose last packet was lost, and recovers on the next frame', () {
      final a = FrameAssembler();
      feed(a, frame(10, 1, 3).sublist(0, 2)); // last packet never arrives
      final next = feed(a, frame(13, 2, 2))!;
      expect(next.length, 8);
      expect(a.dropped, 1);
      expect(a.delivered, 1);
    });

    test('handles the 8-bit packet counter wrapping inside a frame', () {
      final a = FrameAssembler();
      expect(feed(a, frame(254, 5, 4)), isNotNull);
    });
  });
}

void commandPacketTests() {
  group('CommandPacket', () {
    test('startVideo reproduces the exact bytes that started the real camera', () {
      // Sent to 192.168.1.1:10006 from tablet 192.168.1.10, video port 40000; camera answered
      // "ee ff ee ff 01 00 04 00 01 00 00 00" and began streaming to :40000.
      expect(
        CommandPacket.buildStartVideo(counter: 1, videoPort: 40000, ipv4: const [192, 168, 1, 10]),
        parseHex('ee ff ee ff 01 00 04 00 01 00 08 00 40 9c 00 00 c0 a8 01 0a'),
      );
    });

    test('parseReply reads counter and command from the real reply', () {
      final r = CommandPacket.parseReply(parseHex('ee ff ee ff 01 00 04 00 01 00 00 00'))!;
      expect(r.counter, 1);
      expect(r.cmd, 0x04);
    });

    test('parseReply rejects video packets and short data', () {
      expect(CommandPacket.parseReply(Uint8List(5)), isNull);
      expect(CommandPacket.parseReply(Uint8List(20)..[0] = 1), isNull);
    });
  });
}

void cameraStatusTests() {
  group('CameraStatus', () {
    // Real heartbeat from the camera: payload type 2, u16 0x01c9 at bytes 13-14.
    final real = parseHex('ee ff ee ff 7d 27 09 00 00 00 11 00 02 c9 01 00 00 0d 90 e0 50 00 00 00 00 00 00 00 00');

    test('reads 100 percent from the real heartbeat', () {
      final s = CameraStatus.fromHeartbeat(real)!;
      expect(s.batteryPercent, 100);
      expect(s.raw, 0x01C9);
      expect(s.flag0, isTrue);
      expect(s.flag8, isTrue);
    });

    test('battery is bits 1-7 of the field, independent of the flag bits', () {
      Uint8List hb(int raw) => Uint8List.fromList(real)
        ..[13] = raw & 0xFF
        ..[14] = raw >> 8;
      expect(CameraStatus.fromHeartbeat(hb(0x0028))!.batteryPercent, 20);
      expect(CameraStatus.fromHeartbeat(hb(0x0029))!.batteryPercent, 20, reason: 'bit 0 is a flag');
      expect(CameraStatus.fromHeartbeat(hb(0x0129))!.batteryPercent, 20, reason: 'bit 8 is a flag');
      expect(CameraStatus.fromHeartbeat(hb(0x0000))!.batteryPercent, 0);
    });

    test('a 7-bit value above 100 is clamped', () {
      final hb = Uint8List.fromList(real)..[13] = 0xFE;
      expect(CameraStatus.fromHeartbeat(hb)!.batteryPercent, 100);
    });

    test('other message types and non-heartbeats carry no status', () {
      expect(CameraStatus.fromHeartbeat(Uint8List.fromList(real)..[12] = 1), isNull);
      expect(CameraStatus.fromHeartbeat(Uint8List.fromList(real)..[12] = 3), isNull);
      expect(CameraStatus.fromHeartbeat(parseHex('ee ff ee ff 01 00 04 00 01 00 00 00')), isNull);
      expect(CameraStatus.fromHeartbeat(Uint8List(5)), isNull);
    });
  });
}
