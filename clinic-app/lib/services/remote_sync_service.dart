import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:network_info_plus/network_info_plus.dart';
import '../models/remote_command.dart';

class RemoteSyncService {
  // Singleton pattern
  static final RemoteSyncService _instance = RemoteSyncService._internal();
  factory RemoteSyncService() => _instance;
  RemoteSyncService._internal();

  HttpServer? _server;
  WebSocket? _clientSocket;
  RawDatagramSocket? _udpSocket;
  Timer? _discoveryTimer;
  final List<WebSocket> _connectedClients = [];
  final _commandController = StreamController<RemoteCommand>.broadcast();
  final int port = 8888;
  final int discoveryPort = 8889;
  
  Stream<RemoteCommand> get onCommandReceived => _commandController.stream;
  bool get isServerRunning => _server != null;
  bool get isConnectedToReceiver => _clientSocket != null;

  Future<String?> getLocalIp() async {
    return await NetworkInfo().getWifiIP();
  }

  // --- Receiver (Server) Side ---

  Future<void> startServer() async {
    if (_server != null) return;
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      debugPrint('Remote Sync Server started on port $port');
      
      _server!.listen((HttpRequest request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          WebSocket socket = await WebSocketTransformer.upgrade(request);
          _connectedClients.add(socket);
          debugPrint('Remote Client connected: ${request.connectionInfo?.remoteAddress.address}');
          
          socket.listen(
            (data) {
              try {
                final command = RemoteCommand.decode(data as String);
                _commandController.add(command);
              } catch (e) {
                debugPrint('Error decoding remote command: $e');
              }
            },
            onDone: () {
              _connectedClients.remove(socket);
              debugPrint('Remote Client disconnected');
            },
          );
        }
      });
    } catch (e) {
      debugPrint('Failed to start Remote Server: $e');
      _server = null;
      rethrow;
    }
  }

  Future<void> stopServer() async {
    for (var client in _connectedClients) {
      await client.close();
    }
    _connectedClients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  // --- Sender (Client) Side ---

  Future<void> connectToReceiver(String ip) async {
    if (_clientSocket != null) {
      await _clientSocket!.close();
    }
    try {
      _clientSocket = await WebSocket.connect('ws://$ip:$port').timeout(const Duration(seconds: 5));
      debugPrint('Connected to Remote Receiver at $ip');
      
      _clientSocket!.listen(
        (data) {
           // Clients (Senders) usually don't receive commands, but we handle it just in case
           try {
             final command = RemoteCommand.decode(data as String);
             _commandController.add(command);
           } catch (e) {}
        },
        onDone: () {
          _clientSocket = null;
          debugPrint('Disconnected from Remote Receiver');
        },
      );
    } catch (e) {
      _clientSocket = null;
      debugPrint('Failed to connect to receiver: $e');
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await _clientSocket?.close();
    _clientSocket = null;
  }

  // --- Discovery (UDP) ---

  Future<void> startDiscovery(String deviceName, bool isReceiver) async {
    await stopDiscovery();
    
    try {
      // Small delay to allow OS to release port
      await Future.delayed(const Duration(milliseconds: 500));
      
      debugPrint('RemoteSyncService: Starting UDP discovery (port $discoveryPort)...');
      
      // Windows-safe: Wrap in try-catch to prevent crashes
      try {
        _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort);
        _udpSocket!.broadcastEnabled = true;
        debugPrint('RemoteSyncService: UDP socket bound successfully');
      } catch (e) {
        debugPrint('RemoteSyncService: Failed to bind UDP socket: $e');
        if (Platform.isWindows) {
          debugPrint('RemoteSyncService: UDP discovery not available on Windows (known issue)');
          return; // Gracefully skip discovery on Windows
        }
        rethrow; // Re-throw on other platforms
      }
      
      _udpSocket!.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _udpSocket!.receive();
          if (datagram != null) {
            final message = utf8.decode(datagram.data);
            try {
              final data = jsonDecode(message);
              if (data['type'] == 'discovery') {
                _commandController.add(RemoteCommand(
                  type: RemoteCommandType.discovery,
                  data: {
                    'ip': data['ip'],
                    'name': data['name'],
                    'isReceiver': data['isReceiver'],
                  },
                ));
              }
            } catch (e) {
              debugPrint('Error parsing discovery message: $e');
            }
          }
        }
      });
      
      // Broadcast discovery message every 3 seconds
      _discoveryTimer?.cancel();
      _discoveryTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
        final ip = await getLocalIp();
        if (ip != null && _udpSocket != null) {
          final message = jsonEncode({
            'type': 'discovery',
            'ip': ip,
            'name': deviceName,
            'isReceiver': isReceiver,
          });
          
          _udpSocket!.send(
            utf8.encode(message),
            InternetAddress('255.255.255.255'),
            discoveryPort,
          );
        }
      });
      
      debugPrint('RemoteSyncService: Discovery started successfully');
    } catch (e) {
      debugPrint('RemoteSyncService: Discovery initialization failed: $e');
      // Don't crash the app, just log the error
    }
  }

  Future<void> stopDiscovery() async {
    _discoveryTimer?.cancel();
    _discoveryTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
  }

  void _broadcastPresence(String deviceName, bool isReceiver) async {
    if (_udpSocket == null) return;
    
    final command = RemoteCommand(
      type: RemoteCommandType.discovery,
      data: {
        'name': deviceName,
        'isReceiver': isReceiver,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      },
    );
    
    final data = utf8.encode(command.encode());
    try {
      // 1. Generic broadcast
      _udpSocket!.send(data, InternetAddress('255.255.255.255'), discoveryPort);
      
      // 2. Subnet specific broadcast (common on Android/WiFi)
      final ip = await getLocalIp();
      if (ip != null && ip.contains('.')) {
        final subnet = ip.substring(0, ip.lastIndexOf('.'));
        _udpSocket!.send(data, InternetAddress('$subnet.255'), discoveryPort);
      }
    } catch (e) {
      debugPrint('UDP Broadcast error: $e');
    }
  }

  void sendCommand(RemoteCommand command) {
    final encoded = command.encode();
    
    // If we are a sender, send to server
    if (_clientSocket != null && _clientSocket!.readyState == WebSocket.open) {
      _clientSocket!.add(encoded);
    }
    
    // If we are a receiver (server), broadcast to all connected clients
    for (var client in _connectedClients) {
      if (client.readyState == WebSocket.open) {
        client.add(encoded);
      }
    }
  }

  void dispose() {
    stopServer();
    disconnect();
    stopDiscovery();
    // In a singleton, we might not want to close the controller if we expect to reopen it
    // but typically dispose is called on app shutdown.
    // _commandController.close();
  }
}
