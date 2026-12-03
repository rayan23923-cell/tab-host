import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

/// Platform-safe connectivity helper
/// 
/// On Windows, connectivity_plus causes native crashes, so we use
/// InternetAddress.lookup() as a fallback. On other platforms,
/// we use connectivity_plus normally.
class ConnectivityHelper {
  static final ConnectivityHelper _instance = ConnectivityHelper._internal();
  factory ConnectivityHelper() => _instance;
  ConnectivityHelper._internal();

  /// Check if device has internet connectivity
  /// 
  /// Returns true if connected, false otherwise.
  /// On Windows, performs a DNS lookup to google.com.
  /// On other platforms, uses connectivity_plus.
  Future<bool> isConnected() async {
    try {
      if (Platform.isWindows) {
        // Windows-specific: Use DNS lookup to avoid connectivity_plus crash
        debugPrint('ConnectivityHelper: Checking connectivity (Windows DNS lookup)');
        final result = await InternetAddress.lookup('google.com')
            .timeout(const Duration(seconds: 5));
        final connected = result.isNotEmpty && result[0].rawAddress.isNotEmpty;
        debugPrint('ConnectivityHelper: Windows connectivity = $connected');
        return connected;
      } else {
        // Other platforms: Use connectivity_plus
        debugPrint('ConnectivityHelper: Checking connectivity (connectivity_plus)');
        final List<ConnectivityResult> connectivity = await Connectivity().checkConnectivity();
        final connected = !connectivity.contains(ConnectivityResult.none);
        debugPrint('ConnectivityHelper: Connectivity = $connected');
        return connected;
      }
    } catch (e) {
      debugPrint('ConnectivityHelper: Error checking connectivity: $e. Assuming offline.');
      return false; // Assume offline on error
    }
  }

  /// Stream of connectivity changes
  /// 
  /// Note: On Windows, this returns a broadcast stream that never emits
  /// since we can't reliably detect connectivity changes without connectivity_plus.
  /// Use polling with isConnected() instead on Windows.
  Stream<bool> get onConnectivityChanged {
    if (Platform.isWindows) {
      // Windows: Return empty stream (connectivity_plus crashes)
      debugPrint('ConnectivityHelper: Connectivity stream not available on Windows');
      return Stream.empty();
    } else {
      // Other platforms: Use connectivity_plus stream
      return Connectivity().onConnectivityChanged.map((results) {
        return !results.contains(ConnectivityResult.none);
      });
    }
  }
}
