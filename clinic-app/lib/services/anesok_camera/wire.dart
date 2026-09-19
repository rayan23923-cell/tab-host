import 'dart:typed_data';

/// Wire formats OBSERVED from the camera (ANESOK-401, 192.168.1.1) on 2026-09-19 by binding
/// listener sockets on the tablet while the camera streamed. See [CameraDefaults] for ports.
///
/// Control datagram (camera -> tablet UDP :10007, 29 bytes, about 1 per second):
///   ee ff ee ff | counter u16 LE | 09 00 00 00 | cmd u8 | 00 | 02 c9 01 00 00 00 00 e0 50 | zero pad
/// Observed cmd: 0x11 (heartbeat) with an incrementing counter. The layout of client->camera
/// commands is NOT yet confirmed; [ControlPacket.build] mirrors the camera's own heartbeat.
class ControlPacket {
  static const magic = [0xEE, 0xFF, 0xEE, 0xFF];
  static const length = 29;

  static Uint8List build(int cmd, {int counter = 0}) {
    final b = Uint8List(length)
      ..setRange(0, 4, magic)
      ..[4] = counter & 0xFF
      ..[5] = (counter >> 8) & 0xFF
      ..setRange(6, 10, const [0x09, 0, 0, 0])
      ..[10] = cmd
      ..setRange(12, 21, const [0x02, 0xC9, 0x01, 0, 0, 0, 0, 0xE0, 0x50]);
    return b;
  }

  /// Returns null when [data] is not a control datagram.
  static ControlHeader? parse(Uint8List data) {
    if (data.length < 12) return null;
    for (var i = 0; i < 4; i++) {
      if (data[i] != magic[i]) return null;
    }
    return ControlHeader(cmd: data[10], counter: data[4] | (data[5] << 8));
  }
}

/// Client -> camera command (UDP to camera:10005 or :10006). CONFIRMED on hardware for cmd 0x04.
///   ee ff ee ff | counter u16 LE | cmd u16 LE | 01 00 | payload length u16 LE | payload
/// The camera answers with the same header; for 0x04 the reply is 12 bytes and the video starts
/// flowing immediately.
class CommandPacket {
  static const headerLength = 12;

  /// Command that makes the camera stream to us: payload = video port u16 LE, audio port u16 LE
  /// (0 = none) and the tablet's IPv4 address in network byte order. Sent to camera UDP 10006.
  static const startVideo = 0x04;

  /// Read-only "check online": the 140-byte reply carries model, firmware, SSID and MAC. (10005)
  static const deviceInfo = 0x01;

  /// LED / light channel. Read: payload [channel, 0, 0]. Write: [0x10 | channel, on, level].
  /// The reply carries [channel, on, level]; on this camera the light is channel 1, level 0-100. (10005)
  static const led = 0x0A;

  static Uint8List build(int cmd, {required int counter, List<int> payload = const []}) {
    final b = Uint8List(headerLength + payload.length)
      ..setRange(0, 4, ControlPacket.magic)
      ..[4] = counter & 0xFF
      ..[5] = (counter >> 8) & 0xFF
      ..[6] = cmd & 0xFF
      ..[7] = (cmd >> 8) & 0xFF
      ..[8] = 0x01
      ..[10] = payload.length & 0xFF
      ..[11] = (payload.length >> 8) & 0xFF;
    b.setRange(headerLength, b.length, payload);
    return b;
  }

  /// [ipv4] is 4 bytes in network order (e.g. 192.168.1.10 -> [192, 168, 1, 10]).
  static Uint8List buildStartVideo({
    required int counter,
    required int videoPort,
    int audioPort = 0,
    List<int> ipv4 = const [0, 0, 0, 0],
  }) {
    assert(ipv4.length == 4);
    return build(startVideo, counter: counter, payload: [
      videoPort & 0xFF, videoPort >> 8,
      audioPort & 0xFF, audioPort >> 8,
      ...ipv4,
    ]);
  }

  static Uint8List buildLedGet({required int counter, int channel = 1}) =>
      build(led, counter: counter, payload: [channel & 0x0F, 0, 0]);

  static Uint8List buildLedSet({required int counter, int channel = 1, required bool on, required int level}) =>
      build(led, counter: counter, payload: [0x10 | (channel & 0x0F), on ? 1 : 0, level.clamp(0, 100)]);

  /// Reply header if [data] is a command reply (magic ok), else null.
  static ({int counter, int cmd})? parseReply(Uint8List data) {
    if (data.length < headerLength) return null;
    for (var i = 0; i < 4; i++) {
      if (data[i] != ControlPacket.magic[i]) return null;
    }
    return (counter: data[4] | (data[5] << 8), cmd: data[6] | (data[7] << 8));
  }
}

/// Camera status carried by the heartbeat (camera -> tablet UDP 10007, ~1/s, payload type 2).
///
/// The 16-bit little-endian value at packet bytes [13..14] holds bit fields decoded from the vendor's
/// libWifiCamera (`type-2 handler`): bits 1-7 are the **battery percentage** (the real camera sends
/// 0x01C9 -> 100, matching the full battery icon of the vendor app). Bits 0 and 8 are further flags;
/// which of them means "charging" is NOT yet confirmed, so they are exposed raw ([flag0], [flag8]).
class CameraStatus {
  const CameraStatus({required this.batteryPercent, required this.raw});

  final int batteryPercent;

  /// The unmodified 16-bit field.
  final int raw;

  bool get flag0 => raw & 0x0001 != 0;
  bool get flag8 => raw & 0x0100 != 0;

  static const _typeStatus = 2;

  /// Null unless [heartbeat] is a type-2 heartbeat long enough to carry the field.
  static CameraStatus? fromHeartbeat(Uint8List heartbeat) {
    final h = ControlPacket.parse(heartbeat);
    if (h == null || h.cmd != 0x11 || heartbeat.length < 15 || heartbeat[12] != _typeStatus) return null;
    final raw = heartbeat[13] | (heartbeat[14] << 8);
    return CameraStatus(batteryPercent: ((raw >> 1) & 0x7F).clamp(0, 100), raw: raw);
  }

  @override
  bool operator ==(Object other) => other is CameraStatus && other.raw == raw;
  @override
  int get hashCode => raw.hashCode;
  @override
  String toString() => 'CameraStatus(battery: $batteryPercent%, raw: 0x${raw.toRadixString(16).padLeft(4, '0')})';
}

class ControlHeader {
  const ControlHeader({required this.cmd, required this.counter});
  final int cmd;
  final int counter;
}

/// One video datagram (camera :10006 -> tablet, 1416 bytes max):
///   [0]    0x01            packet type (video)
///   [1]    u8              packet counter, wraps at 256
///   [2]    u8              frame number, +1 per frame
///   [3]    0x01 on the LAST packet of a frame, else 0
///   [4..5] u16 LE          packets in this frame, set only on the last packet
///   [6..9] 08 00 00 00     sub-header length
///   [10..15] e0 50 80 02 e0 01   (meaning unconfirmed; NOT the image size, the JPEG says 1280x720)
///   [16..] up to 1400 bytes of a complete baseline JPEG (FFD8 … FFD9) with DRI and an AVI1 marker.
class VideoPacket {
  static const headerLength = 16;
  static const typeVideo = 0x01;

  VideoPacket._(this.packetCounter, this.frameNumber, this.isLast, this.packetsInFrame, this.payload);

  final int packetCounter;
  final int frameNumber;
  final bool isLast;
  final int packetsInFrame;
  final Uint8List payload;

  static VideoPacket? parse(Uint8List d) {
    if (d.length <= headerLength || d[0] != typeVideo) return null;
    return VideoPacket._(d[1], d[2], d[3] == 1, d[4] | (d[5] << 8), Uint8List.sublistView(d, headerLength));
  }
}

/// Collects video packets into whole JPEG frames. A frame is delivered only if every packet of
/// it arrived (UDP loses about 7 percent of datagrams here); partial frames are dropped rather
/// than shown corrupted, which also keeps latency low because we never wait for a resend.
class FrameAssembler {
  final _parts = <VideoPacket>[];
  int? _frame;

  /// Frames dropped because of a missing packet, and frames delivered.
  int dropped = 0;
  int delivered = 0;

  Uint8List? add(VideoPacket p) {
    if (_frame != p.frameNumber) {
      if (_parts.isNotEmpty) dropped++; // previous frame never saw its last packet
      _parts.clear();
      _frame = p.frameNumber;
    }
    _parts.add(p);
    if (!p.isLast) return null;

    final complete = _parts.length == p.packetsInFrame && _inSequence();
    Uint8List? out;
    if (complete) {
      final b = BytesBuilder(copy: false);
      for (final part in _parts) {
        b.add(part.payload);
      }
      out = b.takeBytes();
      delivered++;
    } else {
      dropped++;
    }
    _parts.clear();
    _frame = null;
    return out;
  }

  /// Packet counters must be consecutive (mod 256); a gap means a lost or reordered datagram.
  bool _inSequence() {
    for (var i = 1; i < _parts.length; i++) {
      if (_parts[i].packetCounter != (_parts[i - 1].packetCounter + 1) & 0xFF) return false;
    }
    return true;
  }
}
