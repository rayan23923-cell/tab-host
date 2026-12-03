import 'package:flutter_thermal_printer/utils/printer.dart';

/// Browser stand-in for the plugin's [FlutterThermalPrinter]: a browser can't reach a
/// Bluetooth/USB receipt printer the way the plugin does, so discovery finds nothing and every
/// print call reports failure through the same exceptions callers already handle.
class FlutterThermalPrinter {
  FlutterThermalPrinter._();
  static final FlutterThermalPrinter instance = FlutterThermalPrinter._();

  Stream<List<Printer>> get devicesStream => const Stream.empty();

  Future<bool> connect(Printer device) async => false;

  Future<void> disconnect(Printer device) async {}

  Future<void> printData(Printer device, List<int> bytes, {bool longData = false, int? chunkSize}) async {
    throw UnsupportedError('Thermal printing is not available in the web version');
  }

  Future<void> getPrinters({
    Duration refreshDuration = const Duration(seconds: 2),
    List<ConnectionType> connectionTypes = const [ConnectionType.USB, ConnectionType.BLE],
    bool androidUsesFineLocation = false,
  }) async {}

  Future<void> stopScan() async {}
}
