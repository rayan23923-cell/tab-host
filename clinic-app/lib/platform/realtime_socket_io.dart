import 'dart:async';
import 'dart:io';

import 'realtime_socket.dart';

Future<RealtimeSocket> connectRealtimeSocket(Uri uri, String token) async {
  final socket = await WebSocket.connect(
    uri.toString(),
    headers: {'Authorization': 'Bearer $token'},
  );
  return _IoRealtimeSocket(socket);
}

class _IoRealtimeSocket implements RealtimeSocket {
  _IoRealtimeSocket(this._socket);
  final WebSocket _socket;

  @override
  Stream<String> get messages => _socket.where((data) => data is String).cast<String>();

  @override
  Future<void> close() async {
    await _socket.close();
  }
}
