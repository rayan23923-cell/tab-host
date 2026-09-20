import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'wire.dart';

/// The six hardware keys the camera reports, in the order the vendor library names them.
enum CameraKey { photo, video, zoomIn, zoomOut, freeze, mirror }

/// [count] presses of [key] seen between two heartbeats (normally 1).
class CameraKeyEvent {
  const CameraKeyEvent(this.key, this.count);
  final CameraKey key;
  final int count;

  @override
  bool operator ==(Object other) => other is CameraKeyEvent && other.key == key && other.count == count;
  @override
  int get hashCode => Object.hash(key, count);
  @override
  String toString() => 'CameraKeyEvent($key x$count)';
}

/// Listens to the camera's heartbeat (UDP 10007): presses of the physical button and the status
/// (battery percentage) it carries.
///
/// CONFIRMED on the ANESOK-401 (2026-09-19): the camera pushes a heartbeat to this device's UDP
/// port 10007 about once a second, and immediately after a button press. Bytes 17, 18 and 21 of that
/// 29-byte heartbeat hold six 4-bit press counters, one per key (order and meaning taken from the
/// vendor library's `cameraRecordStatusSync`, which logs them as picbutton, videobutton, zoomup,
/// zoomdown, frozen, mirror):
///   byte 17 low nibble = photo, high nibble = video
///   byte 18 high nibble = zoom in, low nibble = zoom out
///   byte 21 low nibble = freeze, high nibble = mirror
/// CONFIRMED on hardware: photo (5 presses -> 5 photos) and zoom in (3 presses moved byte 18 from 0x60
/// to 0x90). The others follow the same code path but are not yet verified by pressing them.
/// The first heartbeat only sets the baseline, so pressing a key before the app started does not fire.
class CameraButtonWatcher {
  CameraButtonWatcher({this.port = 10007});

  /// Position of the photo/video counter byte inside the heartbeat.
  static const counterOffset = 17;

  /// Where each key's 4-bit counter lives: byte offset and whether it is the high nibble.
  static const _keyNibbles = <CameraKey, ({int offset, bool high})>{
    CameraKey.photo: (offset: 17, high: false),
    CameraKey.video: (offset: 17, high: true),
    CameraKey.zoomIn: (offset: 18, high: true),
    CameraKey.zoomOut: (offset: 18, high: false),
    CameraKey.freeze: (offset: 21, high: false),
    CameraKey.mirror: (offset: 21, high: true),
  };

  /// A jump larger than this between two heartbeats is a counter reset (camera restarted), not presses.
  /// The vendor library uses the same limit for its 4-bit counters.
  static const maxPlausibleJump = 9;

  final int port;

  final _presses = StreamController<int>.broadcast();
  final _keys = StreamController<CameraKeyEvent>.broadcast();
  final _datagrams = StreamController<Datagram>.broadcast();
  final _status = StreamController<CameraStatus>.broadcast();
  CameraStatus? _lastStatus;
  RawDatagramSocket? _socket;
  Map<CameraKey, int>? _lastKeys;

  /// Emits the number of PHOTO presses since the previous heartbeat (normally 1).
  Stream<int> get presses => _presses.stream;

  /// Every key of the camera (photo, video, zoom in/out, freeze, mirror), one event per key per heartbeat
  /// in which its counter moved.
  Stream<CameraKeyEvent> get keyEvents => _keys.stream;

  /// Camera status (battery), emitted when it changes; the first heartbeat always emits.
  Stream<CameraStatus> get status => _status.stream;

  /// The latest status seen, or null before the first heartbeat.
  CameraStatus? get lastStatus => _lastStatus;

  /// Every datagram received on the port (heartbeats), for diagnostics screens that must not open
  /// a second socket on the same port (only one socket would receive the unicast datagrams).
  Stream<Datagram> get datagrams => _datagrams.stream;

  /// The photo press counter (0..15) carried by [heartbeat], or null if it is not a heartbeat.
  static int? counterOf(Uint8List heartbeat) => keyCounters(heartbeat)?[CameraKey.photo];

  /// All six 4-bit key counters of [heartbeat], or null if it is not a heartbeat.
  static Map<CameraKey, int>? keyCounters(Uint8List heartbeat) {
    final h = ControlPacket.parse(heartbeat);
    if (h == null || h.cmd != 0x11 || heartbeat.length <= 21) return null;
    return {
      for (final e in _keyNibbles.entries) e.key: e.value.high ? heartbeat[e.value.offset] >> 4 : heartbeat[e.value.offset] & 0xF,
    };
  }

  /// Presses between two counter readings (4-bit, wraps at 16). Zero when [previous] is unknown, when
  /// nothing changed, or when the jump is implausibly large (the camera restarted and counted from 0).
  static int pressesBetween(int? previous, int current) {
    if (previous == null) return 0;
    final delta = (current - previous) & 0xF;
    return delta >= 1 && delta <= maxPlausibleJump ? delta : 0;
  }

  Future<void> start() async {
    if (_socket != null) return;
    try {
      // reuseAddress: the vendor app may hold this port at other times.
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port, reuseAddress: true);
      _socket = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? dg;
        while ((dg = socket.receive()) != null) {
          _onDatagram(dg!);
        }
      });
    } on SocketException {
      // Port unavailable: buttons simply will not be detected; live view is unaffected.
    }
  }

  void _onDatagram(Datagram dg) {
    if (!_datagrams.isClosed) _datagrams.add(dg);
    final data = Uint8List.fromList(dg.data);
    final status = CameraStatus.fromHeartbeat(data);
    if (status != null && status != _lastStatus) {
      _lastStatus = status;
      if (!_status.isClosed) _status.add(status);
    }
    final counters = keyCounters(data);
    if (counters == null) return;
    final previous = _lastKeys;
    _lastKeys = counters;
    if (previous == null) return; // first heartbeat: baseline only
    for (final key in CameraKey.values) {
      final n = pressesBetween(previous[key], counters[key]!);
      if (n == 0) continue;
      if (key == CameraKey.photo && !_presses.isClosed) _presses.add(n);
      if (!_keys.isClosed) _keys.add(CameraKeyEvent(key, n));
    }
  }

  Future<void> stop() async {
    _socket?.close();
    _socket = null;
    // the next heartbeat is a fresh baseline
    _lastKeys = null;
    _lastStatus = null;
  }

  Future<void> dispose() async {
    await stop();
    await _presses.close();
    await _keys.close();
    await _datagrams.close();
    await _status.close();
  }
}
