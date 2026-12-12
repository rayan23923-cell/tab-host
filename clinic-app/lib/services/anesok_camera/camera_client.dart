import 'dart:async';
import 'dart:io' hide Platform;
import '../../platform/platform.dart';
import 'dart:typed_data';

import 'camera_defaults.dart';
import 'wire.dart';

enum CameraState { idle, connecting, streaming }

/// Live video from the ANESOK-401 camera.
///
/// Binds one UDP socket, tells the camera (command 0x04 to :10006) to send video to that socket's
/// port, and turns the datagram stream into complete JPEG frames. If the stream stops for
/// [streamTimeout] (camera rebooted, another app took the stream, Wi-Fi blip) the start command is
/// simply sent again; [retryInterval] paces the retries. Pure dart:io so it is testable against a
/// fake camera on loopback.
class CameraClient {
  CameraClient({
    this.cameraIp = CameraDefaults.cameraIp,
    this.commandPort = CameraDefaults.videoCommandPort,
    List<int>? announceIpv4,
    this.retryInterval = const Duration(seconds: 1),
    this.streamTimeout = const Duration(seconds: 3),
    this.useCameraNetwork,
  }) : _announceIpv4 = announceIpv4;

  /// Puts the app on the camera's Wi-Fi when the phone also has another network (see
  /// CameraNetworkBinder); returns true when that just changed, so the socket is made again on it.
  final Future<bool> Function()? useCameraNetwork;

  final String cameraIp;
  final int commandPort;
  final Duration retryInterval;
  final Duration streamTimeout;
  final List<int>? _announceIpv4;

  final _frames = StreamController<Uint8List>.broadcast();
  final _state = StreamController<CameraState>.broadcast();
  final _other = StreamController<Uint8List>.broadcast();
  final _assembler = FrameAssembler();

  RawDatagramSocket? _socket;
  Timer? _watchdog;
  int _counter = 0;
  DateTime? _lastVideo;
  CameraState _current = CameraState.idle;

  /// Complete JPEG frames (broadcast). Frames with a lost datagram are dropped, never shown corrupted.
  Stream<Uint8List> get frames => _frames.stream;
  Stream<CameraState> get state => _state.stream;

  /// Datagrams from the camera that are not video (command replies, status pushes).
  Stream<Uint8List> get otherPackets => _other.stream;
  CameraState get currentState => _current;
  int get framesDelivered => _assembler.delivered;
  int get framesDropped => _assembler.dropped;

  void _setState(CameraState s) {
    if (_current == s) return;
    _current = s;
    if (!_state.isClosed) _state.add(s);
  }

  bool _starting = false;
  bool _ticking = false;

  Future<void> start() async {
    if (_socket != null || _starting) return;
    _starting = true;
    try {
      await useCameraNetwork?.call();
      if (_announceIpv4 == null) await _resolveLocalIp();
      if (_socket != null) return;
      await _openSocket();
      _setState(CameraState.connecting);
      _sendStart();
      _watchdog = Timer.periodic(retryInterval, (_) => unawaited(_tick()));
    } finally {
      _starting = false;
    }
  }

  Future<void> _openSocket() async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _enlargeReceiveBuffer(socket);
    _socket = socket;
    socket.listen(_onEvent);
  }

  /// A frame is 24+ datagrams arriving back to back at ~30 frames/s. The default socket buffer (~208 KB,
  /// about six frames) overflows whenever this isolate is busy for a moment (UI jank, GC), and the kernel
  /// then drops datagrams, which shows as stutter. Ask for 4 MB (Android allows up to rmem_max, 16 MB
  /// on the test tablet); best effort, other platforms use different constants and simply keep the default.
  static void _enlargeReceiveBuffer(RawDatagramSocket socket) {
    if (!Platform.isAndroid && !Platform.isLinux) return;
    try {
      const solSocket = 1, soRcvbuf = 8;
      socket.setRawOption(RawSocketOption.fromInt(solSocket, soRcvbuf, 4 * 1024 * 1024));
    } catch (_) {
      // Not fatal: streaming works with the default buffer.
    }
  }

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _socket;
    if (socket == null) return;
    Datagram? dg;
    while ((dg = socket.receive()) != null) {
      final video = VideoPacket.parse(dg!.data);
      if (video == null) {
        if (!_other.isClosed) _other.add(Uint8List.fromList(dg.data));
        continue;
      }
      _lastVideo = DateTime.now();
      _setState(CameraState.streaming);
      final frame = _assembler.add(video);
      if (frame != null && !_frames.isClosed) _frames.add(frame);
    }
  }

  Future<void> _tick() async {
    final last = _lastVideo;
    final stale = last == null || DateTime.now().difference(last) > streamTimeout;
    if (!stale || _ticking) return;
    _ticking = true;
    try {
      _setState(CameraState.connecting);
      // The doctor often opens this tab first and joins the camera's Wi-Fi after, so look again for
      // the phone's address on the camera network and for that network itself on every retry.
      if (_announceIpv4 == null) await _resolveLocalIp();
      final moved = await useCameraNetwork?.call() ?? false;
      if (_socket == null) return; // stopped meanwhile
      if (moved) {
        _socket?.close();
        _socket = null;
        await _openSocket();
      }
      _sendStart();
    } finally {
      _ticking = false;
    }
  }

  void _sendStart() {
    final socket = _socket;
    if (socket == null) return;
    final packet = CommandPacket.buildStartVideo(
      counter: _counter++ & 0xFFFF,
      videoPort: socket.port,
      ipv4: _announceIpv4 ?? _resolvedIp ?? const [0, 0, 0, 0],
    );
    try {
      socket.send(packet, InternetAddress(cameraIp), commandPort);
    } on SocketException {
      // Wi-Fi is down right now; the watchdog will try again.
    }
  }

  List<int>? _resolvedIp;

  /// The tablet's IPv4 on the same /24 as the camera (needed by the start command); zeros if the
  /// camera address is not IPv4 or no interface matches. Only the real address has been tested
  /// against the camera (the zeros fallback is untested), and the vendor app sends the real one.
  Future<void> _resolveLocalIp() async {
    final cam = InternetAddress.tryParse(cameraIp)?.rawAddress;
    if (cam == null || cam.length != 4) return;
    _resolvedIp = null;
    for (final iface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in iface.addresses) {
        final r = a.rawAddress;
        if (r[0] == cam[0] && r[1] == cam[1] && r[2] == cam[2]) {
          _resolvedIp = r;
          return;
        }
      }
    }
  }

  Future<void> stop() async {
    _watchdog?.cancel();
    _watchdog = null;
    _socket?.close();
    _socket = null;
    _lastVideo = null;
    _setState(CameraState.idle);
  }

  Future<void> dispose() async {
    await stop();
    await _frames.close();
    await _state.close();
    await _other.close();
  }
}
