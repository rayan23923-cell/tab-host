import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'hex.dart';
import 'known_packets.dart';
import 'wire.dart';

enum ProbeEventKind { info, tx, rx, error }

class ProbeEvent {
  ProbeEvent(this.kind, this.message, {this.data, this.localPort, this.remotePort}) : at = DateTime.now();

  final DateTime at;
  final ProbeEventKind kind;
  final String message;

  /// Raw payload for [ProbeEventKind.rx] / [ProbeEventKind.tx]; null for info/error.
  final Uint8List? data;

  /// Our socket's port and the peer's port, for rx/tx events (used by the packet recorder).
  final int? localPort;
  final int? remotePort;

  @override
  String toString() =>
      '${at.toIso8601String().substring(11, 23)} ${kind.name.toUpperCase().padRight(5)} $message';
}

class ProbeConfig {
  ProbeConfig({
    this.cameraIp = CameraDefaults.cameraIp,
    Map<int, Uint8List>? udpProbes,
    this.udpListenPorts = CameraDefaults.udpListenPorts,
    this.tcpListenPorts = CameraDefaults.tcpListenPorts,
    this.tcpPorts = const [CameraDefaults.tcpControlPort, CameraDefaults.tcpHttpPort],
    this.probeInterval = const Duration(seconds: 2),
    this.tcpTimeout = const Duration(seconds: 3),
  }) : udpProbes = udpProbes ?? CameraDefaults.udpProbes;

  final String cameraIp;

  /// Packet to repeat per UDP port. Each port is bound locally AND used as the destination
  /// port (the vendor app uses src port == dst port).
  final Map<int, Uint8List> udpProbes;

  /// Ports we only listen on (no periodic probe). The vendor app holds sockets on these, so
  /// they are candidate destinations for the camera's video/status datagrams.
  final List<int> udpListenPorts;

  /// TCP server ports the vendor app listens on; the camera may connect back to them.
  final List<int> tcpListenPorts;
  final List<int> tcpPorts;
  final Duration probeInterval;
  final Duration tcpTimeout;
}

/// Sends the packets the vendor app was observed sending and records everything the camera
/// answers, so the protocol can be reverse-engineered from replies instead of guessed.
///
/// Pure dart:io — no Flutter imports — so it can be unit tested against a fake camera and
/// later lifted into another app unchanged.
class ProbeSession {
  ProbeSession(this.config);

  final ProbeConfig config;

  final _events = StreamController<ProbeEvent>.broadcast();
  final _udp = <int, RawDatagramSocket>{};
  final _tcp = <int, Socket>{};
  final _servers = <ServerSocket>[];
  Timer? _timer;
  bool _running = false;

  Stream<ProbeEvent> get events => _events.stream;
  bool get running => _running;

  /// When set, every camera heartbeat (cmd 0x11) received on any bound socket is answered from
  /// this local port with the same bytes and the response flag ([9] = 0x02) set, to the address
  /// the heartbeat came from. EXPERIMENT: tests whether the reply's source port is what tells the
  /// camera where to send video.
  int? heartbeatReplyFrom;

  void _emit(ProbeEventKind kind, String message, {Uint8List? data, int? localPort, int? remotePort}) {
    if (!_events.isClosed) {
      _events.add(ProbeEvent(kind, message, data: data, localPort: localPort, remotePort: remotePort));
    }
  }

  Future<void> start() async {
    if (_running) return;
    _running = true;
    _emit(ProbeEventKind.info, 'start camera=${config.cameraIp} udp=${config.udpProbes.keys.toList()}+listen${config.udpListenPorts} tcp=${config.tcpPorts}+listen${config.tcpListenPorts}');

    for (final port in {...config.udpProbes.keys, ...config.udpListenPorts}) {
      await bindUdp(port);
    }

    for (final port in config.tcpListenPorts) {
      await _listenTcp(port);
    }

    _sendProbes();
    _timer = Timer.periodic(config.probeInterval, (_) => _sendProbes());

    for (final port in config.tcpPorts) {
      unawaited(_connectTcp(port));
    }
  }

  /// Binds a UDP socket on [port] (0 = ephemeral) unless already bound; returns the bound port,
  /// or null if it could not be bound. All received datagrams are reported as rx events.
  Future<int?> bindUdp(int port, {bool quiet = false}) async {
    if (_udp.containsKey(port)) return port;
    try {
      // reuseAddress: a crashed previous run must not leave the port unusable.
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port, reuseAddress: true);
      final bound = socket.port;
      _udp[bound] = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        // Drain: one read event can cover several queued datagrams.
        Datagram? dg;
        while ((dg = socket.receive()) != null) {
          _emit(ProbeEventKind.rx, 'udp :$bound <- ${dg!.address.address}:${dg.port} (${dg.data.length}B) ${toHex(dg.data)}',
              data: dg.data, localPort: bound, remotePort: dg.port);
          _maybeAckHeartbeat(dg);
        }
      });
      if (!quiet) _emit(ProbeEventKind.info, 'bound udp :$bound');
      return bound;
    } on SocketException catch (e) {
      if (!quiet) _emit(ProbeEventKind.error, 'bind udp :$port failed: ${e.message} (${e.osError?.message})');
      return null;
    }
  }

  void _maybeAckHeartbeat(Datagram dg) {
    final from = heartbeatReplyFrom;
    if (from == null) return;
    final h = ControlPacket.parse(dg.data);
    if (h == null || h.cmd != 0x11) return;
    final socket = _udp[from];
    if (socket == null) return;
    final reply = Uint8List.fromList(dg.data)..[9] = 0x02;
    socket.send(reply, dg.address, dg.port);
    _emit(ProbeEventKind.tx, 'udp :$from -> ${dg.address.address}:${dg.port} heartbeat-ack counter=${h.counter}', data: reply);
  }

  Future<void> _listenTcp(int port) async {
    try {
      final server = await ServerSocket.bind(InternetAddress.anyIPv4, port, shared: true);
      _servers.add(server);
      _emit(ProbeEventKind.info, 'listening tcp :$port');
      server.listen((client) {
        final peer = '${client.remoteAddress.address}:${client.remotePort}';
        _emit(ProbeEventKind.info, 'tcp :$port accepted $peer');
        client.listen(
          (data) => _emit(ProbeEventKind.rx, 'tcp :$port <- $peer (${data.length}B) ${toHex(data)}', data: Uint8List.fromList(data)),
          onError: (Object e) => _emit(ProbeEventKind.error, 'tcp :$port $peer error: $e'),
          onDone: () => _emit(ProbeEventKind.info, 'tcp :$port $peer closed'),
          cancelOnError: true,
        );
      });
    } on SocketException catch (e) {
      _emit(ProbeEventKind.error, 'listen tcp :$port failed: ${e.message} (${e.osError?.message})');
    }
  }

  void _sendProbes() {
    config.udpProbes.forEach((port, packet) {
      if (_udp.containsKey(port)) sendUdp(packet, fromPort: port, toPort: port);
    });
  }

  /// Stops the periodic default probes (scripts that need full control of what is sent).
  void stopProbes() {
    _timer?.cancel();
    _timer = null;
  }

  /// Writes a marker line into the event stream (used by scripts to label experiments).
  void note(String message) => _emit(ProbeEventKind.info, 'NOTE $message');

  void sendUdp(Uint8List data, {required int fromPort, required int toPort}) {
    final socket = _udp[fromPort];
    if (socket == null) {
      _emit(ProbeEventKind.error, 'no udp socket bound on :$fromPort');
      return;
    }
    final sent = socket.send(data, InternetAddress(config.cameraIp), toPort);
    _emit(ProbeEventKind.tx, 'udp :$fromPort -> ${config.cameraIp}:$toPort (${data.length}B, sent=$sent) ${toHex(data)}',
        data: data);
  }

  Future<void> _connectTcp(int port) async {
    try {
      final socket = await Socket.connect(config.cameraIp, port, timeout: config.tcpTimeout);
      if (!_running) {
        socket.destroy();
        return;
      }
      _tcp[port] = socket;
      _emit(ProbeEventKind.info, 'tcp connected ${config.cameraIp}:$port (local :${socket.port})');
      socket.listen(
        (data) => _emit(ProbeEventKind.rx, 'tcp <- :$port (${data.length}B) ${toHex(data)}', data: Uint8List.fromList(data)),
        onError: (Object e) => _emit(ProbeEventKind.error, 'tcp :$port error: $e'),
        onDone: () {
          _tcp.remove(port);
          _emit(ProbeEventKind.info, 'tcp :$port closed by peer');
        },
        cancelOnError: true,
      );
      if (port == CameraDefaults.tcpHttpPort) {
        await sendTcp(port, Uint8List.fromList('GET / HTTP/1.0\r\nHost: ${config.cameraIp}\r\n\r\n'.codeUnits));
      }
    } on SocketException catch (e) {
      _emit(ProbeEventKind.error, 'tcp connect :$port failed: ${e.message}');
    } on TimeoutException {
      _emit(ProbeEventKind.error, 'tcp connect :$port timed out');
    }
  }

  Future<void> sendTcp(int port, Uint8List data) async {
    final socket = _tcp[port];
    if (socket == null) {
      _emit(ProbeEventKind.error, 'tcp :$port not connected');
      return;
    }
    socket.add(data);
    await socket.flush();
    _emit(ProbeEventKind.tx, 'tcp -> :$port (${data.length}B) ${toHex(data)}', data: data);
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    for (final s in _udp.values) {
      s.close();
    }
    _udp.clear();
    for (final s in _tcp.values) {
      s.destroy();
    }
    _tcp.clear();
    for (final s in _servers) {
      unawaited(s.close());
    }
    _servers.clear();
    _emit(ProbeEventKind.info, 'stopped');
  }

  Future<void> dispose() async {
    await stop();
    await _events.close();
  }
}
