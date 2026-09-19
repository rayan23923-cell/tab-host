import 'dart:io';
import 'dart:typed_data';

import 'package:anesok_cam/protocol/known_packets.dart';
import 'package:anesok_cam/protocol/probe_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('probe packets match the bytes captured from the vendor app', () {
    expect(CameraDefaults.probeA, [0x23, 0x36, 0, 0, 0, 0, 0x36, 0x99]);
    expect(CameraDefaults.probeB, [0x66, 0, 1, 0, 0, 0, 1, 0x99]);
    expect(CameraDefaults.udpProbes.keys, [6080, 6090]);
  });

  test('sends its probe from the fixed port and records the reply sent back to that fixed port', () async {
    // Fake camera: replies to the *fixed* port, not the datagram's source port (the hypothesis
    // for the real camera), so this fails if the session sends from an ephemeral port.
    final camera = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    const localPort = 47601; // arbitrary high port standing in for 6080
    final reply = Uint8List.fromList([0xAA, 0xBB, 0xCC]);
    camera.listen((e) {
      if (e != RawSocketEvent.read) return;
      final dg = camera.receive();
      if (dg == null) return;
      camera.send(reply, InternetAddress.loopbackIPv4, localPort);
    });

    final session = ProbeSession(ProbeConfig(
      cameraIp: '127.0.0.1',
      udpProbes: {localPort: CameraDefaults.probeA},
      tcpPorts: const [],
      probeInterval: const Duration(milliseconds: 50),
    ));
    addTearDown(() async {
      await session.dispose();
      camera.close();
    });

    // On loopback the session's periodic probe (sent to 127.0.0.1:localPort) also loops back to
    // its own socket, so wait for the fake camera's reply specifically.
    final gotReply = session.events.firstWhere((e) => e.kind == ProbeEventKind.rx && e.data!.length == reply.length);
    await session.start();
    // sendUdp targets the camera at `toPort == localPort`, so aim the fake at its real port.
    session.sendUdp(CameraDefaults.probeA, fromPort: localPort, toPort: camera.port);

    final e = await gotReply.timeout(const Duration(seconds: 3));
    expect(e.data, reply);
  });
}
