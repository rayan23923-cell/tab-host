import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/services/anesok_camera/camera_client.dart';
import 'package:azo_clinic/services/anesok_camera/wire.dart';
import 'package:flutter_test/flutter_test.dart';

/// A camera on loopback: answers command 0x04 and then streams one JPEG frame (two datagrams)
/// to the port announced in the command, from the datagram's source address.
class FakeCamera {
  FakeCamera(this.socket, {this.ignoreFirst = 0}) {
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final cmd = CommandPacket.parseReply(dg.data);
      if (cmd == null || cmd.cmd != CommandPacket.startVideo) return;
      startCommands++;
      if (startCommands <= ignoreFirst) return;
      lastPayload = Uint8List.fromList(dg.data.sublist(CommandPacket.headerLength));
      final port = lastPayload![0] | (lastPayload![1] << 8);
      final reply = Uint8List.fromList(dg.data.sublist(0, 12))
        ..[10] = 0
        ..[11] = 0;
      final packets = [reply, ...frame()];
      final targets = [dg.port, port, port];
      // RawDatagramSocket.send returns 0 when the socket is not writable at that instant, so
      // datagrams are spaced out and retried until the socket accepts them.
      for (var i = 0; i < packets.length; i++) {
        Timer(Duration(milliseconds: 3 * i), () => _send(packets[i], dg.address, targets[i]));
      }
    });
  }

  void _send(Uint8List data, InternetAddress address, int port) {
    if (socket.send(data, address, port) == 0) {
      Timer(const Duration(milliseconds: 1), () => _send(data, address, port));
    }
  }

  final RawDatagramSocket socket;
  final int ignoreFirst;
  int startCommands = 0;
  Uint8List? lastPayload;

  static final jpeg = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 4, 5, 6, 0xFF, 0xD9]);

  List<Uint8List> frame() {
    Uint8List pkt(int counter, bool last, List<int> body) => Uint8List.fromList([
          1, counter, 7, last ? 1 : 0, last ? 2 : 0, 0, 8, 0, 0, 0, 0xE0, 0x50, 0x80, 0x02, 0xE0, 0x01, ...body,
        ]);
    return [pkt(10, false, jpeg.sublist(0, 6)), pkt(11, true, jpeg.sublist(6))];
  }

  static Future<FakeCamera> start({int ignoreFirst = 0}) async =>
      FakeCamera(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0), ignoreFirst: ignoreFirst);

  void close() => socket.close();
}

void main() {
  test('starts the stream and delivers the reassembled JPEG', () async {
    final camera = await FakeCamera.start();
    final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [192, 168, 1, 10]);
    addTearDown(() async {
      await client.dispose();
      camera.close();
    });

    final frame = client.frames.first;
    await client.start();
    expect(await frame.timeout(const Duration(seconds: 3)), FakeCamera.jpeg);
    expect(client.currentState, CameraState.streaming);
    // The command carried the client's real port and the announced IP.
    expect(camera.lastPayload!.sublist(4), [192, 168, 1, 10]);
  });

  test('re-sends the start command until the camera answers', () async {
    final camera = await FakeCamera.start(ignoreFirst: 2);
    final client = CameraClient(
      cameraIp: '127.0.0.1',
      commandPort: camera.socket.port,
      announceIpv4: const [0, 0, 0, 0],
      retryInterval: const Duration(milliseconds: 50),
      streamTimeout: const Duration(milliseconds: 40),
    );
    addTearDown(() async {
      await client.dispose();
      camera.close();
    });

    final frame = client.frames.first;
    await client.start();
    expect(await frame.timeout(const Duration(seconds: 3)), FakeCamera.jpeg);
    expect(camera.startCommands, greaterThanOrEqualTo(3));
  });

  test('moves to the camera Wi-Fi when it appears and makes the socket again there', () async {
    final camera = await FakeCamera.start(ignoreFirst: 2);
    var calls = 0;
    final client = CameraClient(
      cameraIp: '127.0.0.1',
      commandPort: camera.socket.port,
      announceIpv4: const [0, 0, 0, 0],
      retryInterval: const Duration(milliseconds: 50),
      streamTimeout: const Duration(milliseconds: 40),
      // No camera Wi-Fi at start (the doctor joins it after opening the tab), then it appears.
      useCameraNetwork: () async => ++calls == 2,
    );
    addTearDown(() async {
      await client.dispose();
      camera.close();
    });

    final frame = client.frames.first;
    await client.start();
    expect(await frame.timeout(const Duration(seconds: 3)), FakeCamera.jpeg);
    expect(calls, greaterThanOrEqualTo(2));
    expect(camera.startCommands, greaterThanOrEqualTo(3));
  });

  test('stop() releases the socket and goes idle', () async {
    final camera = await FakeCamera.start();
    final client = CameraClient(cameraIp: '127.0.0.1', commandPort: camera.socket.port, announceIpv4: const [0, 0, 0, 0]);
    addTearDown(() async {
      await client.dispose();
      camera.close();
    });
    await client.start();
    await client.stop();
    expect(client.currentState, CameraState.idle);
    await client.start(); // can be started again
    expect(client.currentState, CameraState.connecting);
  });
}
