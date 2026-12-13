import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'camera_socket.dart';

Future<CameraSocket> connectCameraSocket(Uri uri, String token) async {
  final socket = await WebSocket.connect(uri.toString(), headers: {'Authorization': 'Bearer $token'});
  return _IoCameraSocket(socket);
}

class _IoCameraSocket implements CameraSocket {
  _IoCameraSocket(this._socket);
  final WebSocket _socket;

  @override
  Stream<CameraSocketMessage> get messages => _socket.map((data) {
        if (data is String) return CameraSocketMessage.text(data);
        if (data is Uint8List) return CameraSocketMessage.picture(data);
        return CameraSocketMessage.picture(Uint8List.fromList((data as List).cast<int>()));
      });

  @override
  void send(String text) {
    if (_socket.readyState == WebSocket.open) _socket.add(text);
  }

  @override
  Future<void> close() async {
    await _socket.close();
  }
}
