import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One clinic-host server found on the local network.
class DiscoveredServer {
  final String name;
  final String ip;
  final int port;

  DiscoveredServer({required this.name, required this.ip, required this.port});

  String get baseUrl => 'http://$ip:$port';
}

/// Finds a clinic-host server on the same Wi-Fi network without the user typing an IP address —
/// the same broadcast request/response approach Mikrotik's Winbox uses to list nearby routers.
/// Broadcasts a UDP packet clinic-host listens for (see `DiscoveryResponder` in the clinic-host
/// Android app) and collects whichever servers answer within [timeout].
class ServerDiscoveryService {
  static const int _discoveryPort = 47811;
  static const String _requestMagic = 'CLINIC_HOST_DISCOVER_V1';

  Future<List<DiscoveredServer>> discover({Duration timeout = const Duration(seconds: 3)}) async {
    final found = <String, DiscoveredServer>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final requestBytes = utf8.encode(_requestMagic);
      socket.send(requestBytes, InternetAddress('255.255.255.255'), _discoveryPort);

      final completer = Completer<void>();
      final subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket!.receive();
        if (packet == null) return;
        try {
          final json = jsonDecode(utf8.decode(packet.data)) as Map<String, dynamic>;
          if (json['service'] != 'clinic-host') return;
          // The address the reply came from is the one that reaches the server from here. The one
          // it names is its first interface, which can be mobile data or a VPN.
          final ip = packet.address.address;
          found[ip] = DiscoveredServer(
            name: (json['name'] as String?) ?? ip,
            ip: ip,
            port: (json['port'] as num).toInt(),
          );
        } catch (_) {
          // Not a clinic-host reply (stray traffic on the same port) — ignore it.
        }
      });

      await Future.any([
        Future.delayed(timeout),
        completer.future,
      ]);
      await subscription.cancel();
    } catch (_) {
      // No network, or the platform refused the broadcast socket — return whatever was found
      // before the failure (usually nothing), never throw: this is a convenience, not a
      // required step, and the caller always has manual entry and QR scanning as fallbacks.
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }
}
