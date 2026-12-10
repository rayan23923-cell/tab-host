import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'realtime_socket.dart';

Future<RealtimeSocket> connectRealtimeSocket(Uri uri, String token) {
  final withToken = uri.replace(queryParameters: {...uri.queryParameters, 'token': token});
  final ws = web.WebSocket(withToken.toString());
  final controller = StreamController<String>.broadcast();
  final opened = Completer<RealtimeSocket>();

  ws.onopen = ((web.Event _) {
    if (!opened.isCompleted) opened.complete(_WebRealtimeSocket(ws, controller));
  }).toJS;
  ws.onmessage = ((web.MessageEvent e) {
    final data = e.data;
    if (data.isA<JSString>()) controller.add((data as JSString).toDart);
  }).toJS;
  ws.onerror = ((web.Event _) {
    if (!opened.isCompleted) {
      opened.completeError(StateError('Realtime WebSocket failed to open'));
    } else if (!controller.isClosed) {
      controller.addError(StateError('Realtime WebSocket error'));
    }
  }).toJS;
  ws.onclose = ((web.CloseEvent _) {
    if (!opened.isCompleted) opened.completeError(StateError('Realtime WebSocket closed while opening'));
    if (!controller.isClosed) controller.close();
  }).toJS;

  return opened.future;
}

class _WebRealtimeSocket implements RealtimeSocket {
  _WebRealtimeSocket(this._ws, this._controller);
  final web.WebSocket _ws;
  final StreamController<String> _controller;

  @override
  Stream<String> get messages => _controller.stream;

  @override
  Future<void> close() async {
    _ws.close();
  }
}
