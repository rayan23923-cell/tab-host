import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../platform/camera_socket.dart';
import 'clinic_system_api_service.dart';

/// A camera the clinic server relays (clinic-system `/api/v1/cameras`).
class ServerCameraInfo {
  const ServerCameraInfo({
    required this.id,
    required this.name,
    required this.kind,
    required this.address,
    required this.port,
    this.path = '',
    this.username = '',
    this.hasPassword = false,
    this.maxFps = 15,
    this.enabled = true,
    this.order = 0,
  });

  static const kindAnesok = 'anesok';
  static const kindMjpeg = 'mjpeg';
  static const kindSnapshot = 'snapshot';

  final String id;
  final String name;
  final String kind;
  final String address;
  final int port;
  final String path;
  final String username;
  final bool hasPassword;
  final int maxFps;
  final bool enabled;

  /// 1-based place in the clinic's camera order.
  final int order;

  bool get isAnesok => kind == kindAnesok;

  factory ServerCameraInfo.fromJson(Map<String, dynamic> j) => ServerCameraInfo(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        kind: '${j['kind'] ?? kindAnesok}',
        address: '${j['address'] ?? ''}',
        port: (j['port'] as num?)?.toInt() ?? 0,
        path: '${j['path'] ?? ''}',
        username: '${j['username'] ?? ''}',
        hasPassword: j['hasPassword'] == true,
        maxFps: (j['maxFps'] as num?)?.toInt() ?? 15,
        enabled: j['enabled'] != false,
        order: (j['order'] as num?)?.toInt() ?? 0,
      );

  /// What the server's save/check routes take. An empty [password] keeps the saved one.
  Map<String, dynamic> toJson({String password = ''}) => {
        'id': id,
        'name': name,
        'kind': kind,
        'address': address,
        'port': port,
        'path': path,
        'username': username,
        'password': password,
        'maxFps': maxFps,
        'enabled': enabled,
      };
}

class ServerCameraList {
  const ServerCameraList({required this.cameras, this.serverAddresses = const []});
  final List<ServerCameraInfo> cameras;
  final List<String> serverAddresses;

  factory ServerCameraList.fromJson(Map<String, dynamic> j) {
    final cams = ((j['cameras'] as List?) ?? const []).map((e) => ServerCameraInfo.fromJson(Map<String, dynamic>.from(e as Map))).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return ServerCameraList(
      cameras: cams,
      serverAddresses: ((j['serverAddresses'] as List?) ?? const []).map((e) => '$e').toList(),
    );
  }
}

class CameraCheckStep {
  const CameraCheckStep({required this.key, required this.ok, required this.title, required this.detail});
  final String key;

  /// null = only informative.
  final bool? ok;
  final String title;
  final String detail;

  factory CameraCheckStep.fromJson(Map<String, dynamic> j, {required bool arabic}) => CameraCheckStep(
        key: '${j['key'] ?? ''}',
        ok: j['ok'] as bool?,
        title: '${(arabic ? j['titleAr'] : j['titleEn']) ?? ''}',
        detail: '${(arabic ? j['detailAr'] : j['detailEn']) ?? ''}',
      );
}

class CameraCheckReport {
  const CameraCheckReport({required this.ok, required this.steps, this.openPorts = const []});
  final bool ok;
  final List<CameraCheckStep> steps;
  final List<int> openPorts;

  factory CameraCheckReport.fromJson(Map<String, dynamic> j, {required bool arabic}) => CameraCheckReport(
        ok: j['ok'] == true,
        steps: ((j['steps'] as List?) ?? const []).map((e) => CameraCheckStep.fromJson(Map<String, dynamic>.from(e as Map), arabic: arabic)).toList(),
        openPorts: ((j['openPorts'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
      );
}

class DiscoveredServerCamera {
  const DiscoveredServerCamera({required this.kind, required this.address, required this.port, required this.detail});
  final String kind;
  final String address;
  final int port;
  final String detail;
}

/// REST side of the server's cameras. Thin, so screens can take a fake in tests.
class ServerCameraService {
  ServerCameraService({ClinicSystemApiService? api}) : _api = api ?? ClinicSystemApiService();
  final ClinicSystemApiService _api;

  Future<ServerCameraList> list() async => ServerCameraList.fromJson(await _api.getServerCameras());

  Future<ServerCameraList> save(ServerCameraInfo camera, {String password = ''}) async =>
      ServerCameraList.fromJson(await _api.saveServerCamera(camera.toJson(password: password)));

  Future<ServerCameraList> delete(String id) async => ServerCameraList.fromJson(await _api.deleteServerCamera(id));

  Future<ServerCameraList> order(List<String> ids) async => ServerCameraList.fromJson(await _api.orderServerCameras(ids));

  Future<CameraCheckReport> check({String? id, ServerCameraInfo? camera, String password = '', required bool arabic}) async =>
      CameraCheckReport.fromJson(await _api.checkServerCamera(id: id, camera: camera?.toJson(password: password)), arabic: arabic);

  Future<List<DiscoveredServerCamera>> discover({required bool arabic}) async => (await _api.discoverServerCameras())
      .map((j) => DiscoveredServerCamera(
            kind: '${j['kind'] ?? ServerCameraInfo.kindMjpeg}',
            address: '${j['address'] ?? ''}',
            port: (j['port'] as num?)?.toInt() ?? 0,
            detail: '${(arabic ? j['detailAr'] : j['detailEn']) ?? ''}',
          ))
      .toList();
}

enum ServerCameraState { connecting, live, error }

/// Status line the server sends with the pictures.
class ServerCameraStatus {
  const ServerCameraStatus({
    this.state = ServerCameraState.connecting,
    this.code,
    this.messageAr,
    this.messageEn,
    this.fps = 0,
    this.photoPresses = 0,
    this.battery,
  });

  final ServerCameraState state;
  final String? code;
  final String? messageAr;
  final String? messageEn;
  final int fps;
  final int photoPresses;
  final int? battery;

  String? message({required bool arabic}) => arabic ? messageAr : messageEn;

  static ServerCameraStatus? tryParse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['type'] != 'status') return null;
      return ServerCameraStatus(
        state: switch (j['state']) {
          'live' => ServerCameraState.live,
          'error' => ServerCameraState.error,
          _ => ServerCameraState.connecting,
        },
        code: j['code'] as String?,
        messageAr: j['messageAr'] as String?,
        messageEn: j['messageEn'] as String?,
        fps: (j['fps'] as num?)?.toInt() ?? 0,
        photoPresses: (j['photoPresses'] as num?)?.toInt() ?? 0,
        battery: (j['battery'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}

typedef CameraSocketConnector = Future<CameraSocket> Function(Uri uri, String token);

/// Watches one server camera: keeps its WebSocket open (reconnecting after a drop), hands out the
/// pictures and the status, and reports each press of the camera's own photo button.
class ServerCameraLive {
  ServerCameraLive({
    required this.cameraId,
    this.fps,
    CameraSocketConnector? connector,
    Future<String?> Function()? token,
    String? baseUrl,
    this.reconnectDelay = const Duration(seconds: 3),
  })  : _connector = connector ?? connectCameraSocket,
        _token = token ?? ClinicSystemApiService().currentAccessToken,
        _baseUrl = baseUrl;

  final String cameraId;

  /// Lower frame rate for slow links; null = the camera's own setting.
  final int? fps;
  final Duration reconnectDelay;
  final CameraSocketConnector _connector;
  final Future<String?> Function() _token;
  final String? _baseUrl;

  final _frames = StreamController<Uint8List>.broadcast();
  final _status = StreamController<ServerCameraStatus>.broadcast();
  final _presses = StreamController<int>.broadcast();

  CameraSocket? _socket;
  StreamSubscription<CameraSocketMessage>? _sub;
  Timer? _retry;
  bool _running = false;
  int? _lastPresses;
  Uint8List? _latest;
  ServerCameraStatus _current = const ServerCameraStatus();

  Stream<Uint8List> get frames => _frames.stream;
  Stream<ServerCameraStatus> get status => _status.stream;

  /// Number of photo-button presses on the camera, each time it was pressed.
  Stream<int> get buttonPresses => _presses.stream;
  Uint8List? get latestFrame => _latest;
  ServerCameraStatus get currentStatus => _current;
  bool get isRunning => _running;

  @visibleForTesting
  Uri liveUri() {
    final base = Uri.parse(_baseUrl ?? ApiConfig.baseUrl);
    return Uri(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '/api/v1/cameras/${Uri.encodeComponent(cameraId)}/live',
      // ack=1: this viewer acks each picture, so the server never has more than a few on the way and
      // pictures can't pile up in the network and then arrive in a burst.
      queryParameters: {'ack': '1', if (fps != null) 'fps': '$fps'},
    );
  }

  void start() {
    if (_running) return;
    _running = true;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (!_running || _socket != null) return;
    _setStatus(const ServerCameraStatus());
    try {
      final token = await _token();
      if (token == null) throw StateError('Not signed in');
      final socket = await _connector(liveUri(), token).timeout(const Duration(seconds: 10));
      if (!_running) {
        await socket.close();
        return;
      }
      _socket = socket;
      _sub = socket.messages.listen(
        _onMessage,
        onDone: _dropped,
        onError: (Object _) => _dropped(),
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('ServerCameraLive: connect failed: $e');
      _setStatus(const ServerCameraStatus(
        state: ServerCameraState.error,
        code: 'SERVER_UNREACHABLE',
        messageAr: 'تعذر فتح البث من السيرفر. تتم المحاولة مرة أخرى…',
        messageEn: 'Could not open the stream from the server. Trying again…',
      ));
      _scheduleRetry();
    }
  }

  void _onMessage(CameraSocketMessage m) {
    final picture = m.picture;
    if (picture != null) {
      try {
        _socket?.send('ack');
      } catch (_) {
        // The socket is closing; the drop handler reconnects.
      }
      _latest = picture;
      if (!_frames.isClosed) _frames.add(picture);
      return;
    }
    final status = ServerCameraStatus.tryParse(m.text ?? '');
    if (status == null) return;
    final last = _lastPresses;
    _lastPresses = status.photoPresses;
    if (last != null && status.photoPresses > last && !_presses.isClosed) _presses.add(status.photoPresses - last);
    _setStatus(status);
  }

  void _dropped() {
    _sub = null;
    _socket = null;
    if (!_running) return;
    _setStatus(ServerCameraStatus(
      state: ServerCameraState.connecting,
      code: 'RECONNECTING',
      messageAr: 'انقطع الاتصال بالسيرفر، تتم إعادة الاتصال…',
      messageEn: 'Lost the server connection, reconnecting…',
      photoPresses: _current.photoPresses,
    ));
    _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (!_running) return;
    _retry = Timer(reconnectDelay, () => unawaited(_connect()));
  }

  void _setStatus(ServerCameraStatus s) {
    _current = s;
    if (!_status.isClosed) _status.add(s);
  }

  Future<void> stop() async {
    _running = false;
    _retry?.cancel();
    _retry = null;
    // A fresh start sets a new baseline for the camera's button counter.
    _lastPresses = null;
    final sub = _sub;
    final socket = _socket;
    _sub = null;
    _socket = null;
    // Start closing the socket before waiting on anything, so the server sees the viewer leave at once.
    final closing = socket?.close();
    await sub?.cancel();
    await closing;
  }

  Future<void> dispose() async {
    await stop();
    await _frames.close();
    await _status.close();
    await _presses.close();
  }
}
