import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'camera_socket.dart';

Future<CameraSocket> connectCameraSocket(Uri uri, String token) {
  final withToken = uri.replace(queryParameters: {...uri.queryParameters, 'token': token});
  final ws = web.WebSocket(withToken.toString());
  // Pictures arrive as ArrayBuffers, which turn into bytes without copying through a Blob.
  ws.binaryType = 'arraybuffer';
  final controller = StreamController<CameraSocketMessage>();
  final opened = Completer<CameraSocket>();

  ws.onopen = ((web.Event _) {
    if (!opened.isCompleted) opened.complete(_WebCameraSocket(ws, controller));
  }).toJS;
  ws.onmessage = ((web.MessageEvent e) {
    final data = e.data;
    if (controller.isClosed) return;
    if (data.isA<JSString>()) {
      controller.add(CameraSocketMessage.text((data as JSString).toDart));
    } else if (data.isA<JSArrayBuffer>()) {
      controller.add(CameraSocketMessage.picture((data as JSArrayBuffer).toDart.asUint8List()));
    }
  }).toJS;
  ws.onerror = ((web.Event _) {
    if (!opened.isCompleted) {
      opened.completeError(StateError('Camera WebSocket failed to open'));
    } else if (!controller.isClosed) {
      controller.addError(StateError('Camera WebSocket error'));
    }
  }).toJS;
  ws.onclose = ((web.CloseEvent e) {
    if (!opened.isCompleted) opened.completeError(StateError('Camera WebSocket closed while opening: ${e.reason}'));
    if (!controller.isClosed) controller.close();
  }).toJS;

  return opened.future;
}

class _WebCameraSocket implements CameraSocket {
  _WebCameraSocket(this._ws, this._controller);
  final web.WebSocket _ws;
  final StreamController<CameraSocketMessage> _controller;

  @override
  Stream<CameraSocketMessage> get messages => _controller.stream;

  @override
  void send(String text) {
    if (_ws.readyState == 1) _ws.send(text.toJS); // 1 = OPEN
  }

  @override
  Future<void> close() async {
    _ws.close();
  }
}
