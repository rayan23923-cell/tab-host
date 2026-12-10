import 'realtime_socket_io.dart' if (dart.library.js_interop) 'realtime_socket_web.dart' as impl;

/// One open realtime WebSocket to clinic-system, whatever the platform.
///
/// The app uses dart:io's `WebSocket` with an `Authorization` header. A browser can't put
/// headers on a WebSocket handshake (and dart:io's socket doesn't exist there), so the web build
/// opens the browser's own WebSocket and passes the access token as `?token=` instead — the
/// server's realtime route accepts either.
abstract class RealtimeSocket {
  /// Text frames from the server; closes when the socket does, errors on a socket error.
  Stream<String> get messages;
  Future<void> close();
}

Future<RealtimeSocket> connectRealtimeSocket(Uri uri, String token) => impl.connectRealtimeSocket(uri, token);
