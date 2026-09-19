import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'hex.dart';
import 'wire.dart';

enum CameraEventKind { heartbeatChange, datagram, tcpConnected, tcpData, tcpClosed, note }

class CameraEvent {
  CameraEvent(this.kind, this.source, this.data, [this.text = '']) : at = DateTime.now();

  final DateTime at;
  final CameraEventKind kind;
  final String source;
  final Uint8List data;
  final String text;

  @override
  String toString() {
    final t = at.toIso8601String().substring(11, 23);
    final body = data.isEmpty ? text : '${data.length}B ${toHex(data, max: 48)}';
    return '$t ${kind.name} $source $body'.trim();
  }
}

/// Watches everything the camera pushes to us apart from video, so an unknown signal (for example
/// the physical button on the camera) can be identified from what changes when it is used:
///  * UDP :10007 heartbeats (about 1 per second) - only reported when their content changes,
///    ignoring the counter bytes;
///  * any other UDP datagram fed in through [addDatagram];
///  * TCP connections and data on the notify port (the camera dials back after command 0x0F).
class CameraEventMonitor {
  CameraEventMonitor({this.heartbeatPort = 10007, this.notifyPort = 6789, this.bindHeartbeatSocket = true});

  final int heartbeatPort;

  /// Set to false when another component already owns the heartbeat port and feeds this monitor
  /// through [handleDatagram]: two sockets on one UDP port would split the datagrams between them.
  final bool bindHeartbeatSocket;
  final int notifyPort;

  final _events = StreamController<CameraEvent>.broadcast();
  RawDatagramSocket? _udp;
  ServerSocket? _server;
  Uint8List? _lastHeartbeat;

  Stream<CameraEvent> get events => _events.stream;

  void _emit(CameraEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  /// Datagrams received elsewhere (for example [CameraClient.otherPackets]).
  void addDatagram(Uint8List data, {String source = 'video-socket'}) => _emit(CameraEvent(CameraEventKind.datagram, source, data));

  Future<void> start() async {
    if (_udp != null || _server != null) return;
    if (bindHeartbeatSocket) await _bindHeartbeatSocket();
    try {
      final server = await ServerSocket.bind(InternetAddress.anyIPv4, notifyPort, shared: true);
      _server = server;
      server.listen(_onTcp);
      _emit(CameraEvent(CameraEventKind.note, 'tcp:$notifyPort', Uint8List(0), 'listening'));
    } on SocketException catch (e) {
      _emit(CameraEvent(CameraEventKind.note, 'tcp:$notifyPort', Uint8List(0), 'cannot listen: ${e.message}'));
    }
  }

  Future<void> _bindHeartbeatSocket() async {
    try {
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, heartbeatPort, reuseAddress: true);
      _udp = udp;
      udp.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? dg;
        while ((dg = udp.receive()) != null) {
          handleDatagram(dg!);
        }
      });
      _emit(CameraEvent(CameraEventKind.note, 'udp:$heartbeatPort', Uint8List(0), 'listening'));
    } on SocketException catch (e) {
      _emit(CameraEvent(CameraEventKind.note, 'udp:$heartbeatPort', Uint8List(0), 'cannot listen: ${e.message}'));
    }
  }

  /// Classifies a datagram received on the heartbeat port (or fed from elsewhere).
  void handleDatagram(Datagram dg) {
    final data = Uint8List.fromList(dg.data);
    final header = ControlPacket.parse(data);
    final source = '${dg.address.address}:${dg.port}';
    if (header != null && header.cmd == 0x11) {
      // Compare everything except the running counter at [4..5].
      final key = Uint8List.fromList(data)..[4] = 0..[5] = 0;
      final last = _lastHeartbeat;
      _lastHeartbeat = key;
      if (last != null && _same(last, key)) return;
      _emit(CameraEvent(CameraEventKind.heartbeatChange, source, data, last == null ? 'first heartbeat' : 'CHANGED'));
      return;
    }
    _emit(CameraEvent(CameraEventKind.datagram, source, data));
  }

  void _onTcp(Socket client) {
    final peer = '${client.remoteAddress.address}:${client.remotePort}';
    _emit(CameraEvent(CameraEventKind.tcpConnected, peer, Uint8List(0), 'connected'));
    client.listen(
      (d) => _emit(CameraEvent(CameraEventKind.tcpData, peer, Uint8List.fromList(d))),
      onDone: () => _emit(CameraEvent(CameraEventKind.tcpClosed, peer, Uint8List(0), 'closed')),
      onError: (Object e) => _emit(CameraEvent(CameraEventKind.tcpClosed, peer, Uint8List(0), 'error $e')),
      cancelOnError: true,
    );
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> stop() async {
    _udp?.close();
    _udp = null;
    await _server?.close();
    _server = null;
    _lastHeartbeat = null;
  }

  Future<void> dispose() async {
    await stop();
    await _events.close();
  }
}
