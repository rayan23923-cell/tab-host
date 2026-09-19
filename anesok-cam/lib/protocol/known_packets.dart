import 'dart:typed_data';

/// Facts about the ANESOK-401 WiFi camera that were OBSERVED on the wire, not guessed.
///
/// Source: PCAPdroid capture of the vendor app (com.i4season.ypc_endscop 1.0.112) on an Honor
/// ELN-L09, joined to the camera's own AP ("ANESOK-401-xxxx", open, camera = 192.168.1.1,
/// tablet = 192.168.1.10), 2026-09-19. Anything marked HYPOTHESIS has not been confirmed.
class CameraDefaults {
  static const cameraIp = '192.168.1.1';

  /// The vendor app sends from a FIXED local port equal to the destination port
  /// (6080 -> 6080, 6090 -> 6090). HYPOTHESIS: the camera answers to that fixed port rather
  /// than to the datagram's source port, which is why a VPN/proxy based capture (ephemeral
  /// source port) receives no replies and the stream dies.
  static const udpPortA = 6080;
  static const udpPortB = 6090;

  /// TCP ports the vendor app dials. CORRECTION: the SYN-ACKs seen in the PCAPdroid capture came
  /// from PCAPdroid's own local TCP stack, not the camera; a direct connect from the tablet gets
  /// "Connection refused" on both, so the camera does not serve these ports. Kept only so the lab
  /// can re-test them.
  /// UDP command ports on the camera (CONFIRMED): 10005 general, 10006 stream control + video source.
  static const generalCommandPort = 10005;
  static const videoCommandPort = 10006;
  static const tcpControlPort = 10005;
  static const tcpHttpPort = 80;

  /// Sockets the vendor app was observed holding (from /proc/net/{udp,tcp} while streaming, uid of
  /// com.i4season.ypc_endscop): UDP 6080, 6090, 10007, 2225 (+ random high ports), TCP 6789
  /// (listening). The ~1 MB/s video arrives on wlan0 while these are open; which socket receives
  /// it is what the lab is trying to establish.
  static const udpControlPort = 10007;
  static const udpAltPort = 2225;
  static const udpListenPorts = [udpControlPort, udpAltPort];
  static const tcpListenPorts = [6789];

  /// Repeated by the vendor app about every 2-3 s while searching for the camera.
  static final probeA = Uint8List.fromList(const [0x23, 0x36, 0x00, 0x00, 0x00, 0x00, 0x36, 0x99]);
  static final probeB = Uint8List.fromList(const [0x66, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x99]);

  /// Vendor-app behaviour: probe A from/to 6080, probe B from/to 6090.
  static final udpProbes = <int, Uint8List>{udpPortA: probeA, udpPortB: probeB};
}
