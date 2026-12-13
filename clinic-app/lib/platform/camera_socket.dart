import 'dart:typed_data';

import 'camera_socket_io.dart' if (dart.library.js_interop) 'camera_socket_web.dart' as impl;

/// One message from the server's live camera WebSocket: a JPEG picture or a JSON status line.
class CameraSocketMessage {
  const CameraSocketMessage.picture(Uint8List this.picture) : text = null;
  const CameraSocketMessage.text(String this.text) : picture = null;
  final Uint8List? picture;
  final String? text;
}

/// The live camera WebSocket (`/api/v1/cameras/{id}/live`), whatever the platform: dart:io's socket
/// with an Authorization header in the app, the browser's own WebSocket with `?token=` on the web.
abstract class CameraSocket {
  Stream<CameraSocketMessage> get messages;

  /// Sends a short text message to the server (the live view's "ack" for each picture).
  void send(String text);
  Future<void> close();
}

Future<CameraSocket> connectCameraSocket(Uri uri, String token) => impl.connectCameraSocket(uri, token);
