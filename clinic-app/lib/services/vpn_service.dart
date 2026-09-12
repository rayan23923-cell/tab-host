import 'package:flutter/foundation.dart';

enum VpnStage {
  disconnected,
  connecting,
  connected,
  disconnecting,
  waiting,
  exiting,
  preparing,
  denied,
  noConnection,
}

class VpnService extends ChangeNotifier {
  String? _interfaceName;
  bool _isConnected = false;
  VpnStage _stage = VpnStage.disconnected;
  bool _isInitialized = false;

  bool get isConnected => _isConnected;
  VpnStage get stage => _stage;
  String? get interfaceName => _interfaceName;

  VpnService();

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> initialize(String interfaceName) async {
    _interfaceName = interfaceName;
    _isInitialized = true;
    notifyListeners();
  }

  Future<Map<String, String>> generateKeyPair() async {
    return {
      'privateKey': '',
      'publicKey': '',
    };
  }

  Future<void> connect({
    required String interfaceName,
    required String privateKey,
    required String peerPublicKey,
    required String endpoint,
    required String clientIp,
    String dns = '8.8.8.8',
  }) async {
    _stage = VpnStage.preparing;
    notifyListeners();
    // Logic removed as per user request
  }

  Future<void> disconnect() async {
    _stage = VpnStage.disconnected;
    notifyListeners();
  }
  
  Future<void> stop() async {
      await disconnect();
  }
}
