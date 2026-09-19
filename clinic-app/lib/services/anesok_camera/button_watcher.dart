import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'wire.dart';

/// Listens to the camera's heartbeat (UDP 10007): presses of the physical button and the status
/// (battery percentage) it carries.
///
/// CONFIRMED on the ANESOK-401 (2026-09-19): the camera pushes a heartbeat to this device's UDP
/// port 10007 about once a second, and immediately after a button press. Byte 17 of that 29-byte
/// heartbeat is a running press counter (00, 01, 02 ... after each press). The first heartbeat
/// only sets the baseline, so pressing the button before the app started does not fire.
class CameraButtonWatcher {
  CameraButtonWatcher({this.port = 10007});

  /// Position of the press counter inside the heartbeat.
  static const counterOffset = 17;

  /// A jump larger than this between two heartbeats is a counter reset (camera restarted), not presses.
  static const maxPlausibleJump = 16;

  final int port;

  final _presses = StreamController<int>.broadcast();
  final _datagrams = StreamController<Datagram>.broadcast();
  final _status = StreamController<CameraStatus>.broadcast();
  CameraStatus? _lastStatus;
  RawDatagramSocket? _socket;
  int? _lastCount;

  /// Emits the number of presses since the previous heartbeat (normally 1).
  Stream<int> get presses => _presses.stream;

  /// Camera status (battery), emitted when it changes; the first heartbeat always emits.
  Stream<CameraStatus> get status => _status.stream;

  /// The latest status seen, or null before the first heartbeat.
  CameraStatus? get lastStatus => _lastStatus;

  /// Every datagram received on the port (heartbeats), for diagnostics screens that must not open
  /// a second socket on the same port (only one socket would receive the unicast datagrams).
  Stream<Datagram> get datagrams => _datagrams.stream;

  /// The press counter carried by [heartbeat], or null if it is not a heartbeat.
  static int? counterOf(Uint8List heartbeat) {
    final h = ControlPacket.parse(heartbeat);
    if (h == null || h.cmd != 0x11 || heartbeat.length <= counterOffset) return null;
    return heartbeat[counterOffset];
  }

  /// Presses between two counter readings (8-bit, wraps). Zero when [previous] is unknown, when nothing
  /// changed, or when the jump is implausibly large (counter was reset).
  static int pressesBetween(int? previous, int current) {
    if (previous == null) return 0;
    final delta = (current - previous) & 0xFF;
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
    final count = counterOf(data);
    if (count == null) return;
    final n = pressesBetween(_lastCount, count);
    _lastCount = count;
    if (n > 0 && !_presses.isClosed) _presses.add(n);
  }

  Future<void> stop() async {
    _socket?.close();
    _socket = null;
    _lastCount = null; // the next heartbeat is a fresh baseline
    _lastStatus = null;
  }

  Future<void> dispose() async {
    await stop();
    await _presses.close();
    await _datagrams.close();
    await _status.close();
  }
}
