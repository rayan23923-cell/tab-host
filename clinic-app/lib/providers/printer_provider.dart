import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' as esc_pos;
import 'package:flutter_thermal_printer/utils/printer.dart' show Printer;
import '../services/printer_service.dart';
import '../services/server_print_service.dart';
import '../services/clinic_system_api_service.dart' show ClinicSystemApiException;
import 'package:permission_handler/permission_handler.dart';
import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'dart:typed_data'; 
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' show PaperSize;

enum PrintSpeed {
  fast,    // 4096 bytes, 5ms delay
  normal,  // 2048 bytes, 10ms delay
  slow,    // 1024 bytes, 20ms delay
}

class PrinterProvider with ChangeNotifier {
  final PrinterService _service = PrinterService();
  
  List<Printer> _devices = [];
  bool _isLoading = false;
  Printer? _connectedDevice;
  PaperSize _paperSize = PaperSize.mm58;
  String _connectionStatus = 'Disconnected';
  bool _isBluetoothOff = false;
  PrintSpeed _printSpeed = PrintSpeed.normal;
  bool _shouldAutoScan = false;
  String? _lastAttemptedAddress;
  String? _lastPrinterName;
  String? _lastPrinterAddress;
  bool _isSinglePacket = false;

  List<Printer> get devices => _devices;
  bool get isLoading => _isLoading;
  Printer? get connectedDevice => _connectedDevice;
  /// Receipts are sent to the clinic server's printer instead of one connected to this device
  /// (always the case in the browser once the server has a receipt printer).
  bool get viaServer => ServerPrintService.instance.handlesReceipts;
  PaperSize get paperSize => viaServer ? ServerPrintService.instance.receiptPrinter!.paperSize : _paperSize;
  String get connectionStatus => viaServer ? 'Server: ${ServerPrintService.instance.receiptPrinter!.name}' : _connectionStatus;
  bool get isBluetoothOff => _isBluetoothOff;
  bool get isConnected => viaServer || _service.isConnected;

  /// Why the last print through the server failed (the server's own words), for the caller to show.
  String? lastServerError;
  PrinterType _connectionType = PrinterType.bluetooth;
  PrinterType get connectionType => _connectionType;
  PrintSpeed get printSpeed => _printSpeed;
  bool get shouldAutoScan => _shouldAutoScan;
  String? get lastPrinterName => _lastPrinterName;
  String? get lastPrinterAddress => _lastPrinterAddress;
  bool get isSinglePacket => _isSinglePacket;

  PrinterProvider() {
    _loadSettings();
    final server = ServerPrintService.instance;
    server.addListener(notifyListeners);
    server.load().then((_) {
      if (server.enabled) server.refresh();
    });
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedName = prefs.getString('printer_name');
    final savedSize = prefs.getInt('paper_size');
    final savedSpeed = prefs.getInt('print_speed');
    _isSinglePacket = prefs.getBool('is_single_packet') ?? false;
    
    if (savedSize != null) {
      _paperSize = savedSize == 1 ? PaperSize.mm80 : PaperSize.mm58;
    }
    
    if (savedSpeed != null && savedSpeed < PrintSpeed.values.length) {
      _printSpeed = PrintSpeed.values[savedSpeed];
    }
    
    if (savedName != null) {
       _lastPrinterName = savedName;
       _lastPrinterAddress = prefs.getString('printer_address');
       _connectionStatus = 'Previous: $_lastPrinterName';
       _lastAttemptedAddress = _lastPrinterAddress;
       notifyListeners();
    }
  }

  void setShouldAutoScan(bool value) {
    _shouldAutoScan = value;
    notifyListeners();
  }

  Future<void> autoConnect() async {
    if (isConnected || _isLoading) return;
    
    final prefs = await SharedPreferences.getInstance();
    final String? address = prefs.getString('printer_address');
    final int? typeIndex = prefs.getInt('printer_connection_type');

    if (address == null) return;
    
    if (typeIndex != null) {
      _connectionType = PrinterType.values[typeIndex];
    }

    _isLoading = true;
    _connectionStatus = 'Auto-connecting...';
    notifyListeners();

    try {
      final List<Printer> foundDevices = await _service.searchPrinters(_connectionType);
      
      Printer? lastPrinter;
      try {
        lastPrinter = foundDevices.firstWhere(
          (d) => d.address == address,
        );
      } catch (_) {
        try {
          final String? savedName = prefs.getString('printer_name');
          lastPrinter = foundDevices.firstWhere((d) => d.name == savedName);
        } catch (_) {}
      }

      if (lastPrinter != null) {
        await _service.connect(lastPrinter);
        _connectedDevice = lastPrinter;
        _connectionStatus = 'Connected';
      } else {
        throw Exception('Printer not found');
      }
    } catch (e) {
      debugPrint('Auto-connect failed: $e');
      _connectionStatus = 'Last printer not found';
      _shouldAutoScan = true; 
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> setPaperSize(PaperSize size) async {
    _paperSize = size;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('paper_size', size == PaperSize.mm80 ? 1 : 0);
    notifyListeners();
  }

  Future<void> setPrintSpeed(PrintSpeed speed) async {
    _printSpeed = speed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('print_speed', speed.index);
    notifyListeners();
  }

  Future<void> setSinglePacket(bool value) async {
    _isSinglePacket = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_single_packet', value);
    notifyListeners();
  }

  Future<void> setConnectionType(PrinterType type) async {
    _connectionType = type;
    _devices = [];
    _connectionStatus = 'Mode: ${type == PrinterType.usb ? "USB" : "Bluetooth"}';
    notifyListeners();
  }

  Future<void> searchDevices() async {
    if (_isLoading) return;
    
    _isLoading = true;
    _devices = [];
    _connectionStatus = 'Checking permissions...';
    notifyListeners();
    
    try {
      if (Platform.isAndroid && _connectionType == PrinterType.bluetooth) {
        // Check if Bluetooth is actually turned on
        final serviceStatus = await Permission.bluetooth.serviceStatus;
        if (!serviceStatus.isEnabled) {
           _connectionStatus = 'Bluetooth is turned OFF';
           _isBluetoothOff = true;
           _isLoading = false;
           notifyListeners();
           return;
        }
        _isBluetoothOff = false;

        // Request permissions
        _connectionStatus = 'Checking permissions...';
        notifyListeners();
        
        final Map<Permission, PermissionStatus> statuses = await [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.location,
        ].request();
        
        debugPrint('Permissions: $statuses');

        if (statuses[Permission.location]?.isPermanentlyDenied ?? false) {
          _connectionStatus = 'Location permission permanently denied';
          _isLoading = false;
          notifyListeners();
          return;
        }
      }
      
      _connectionStatus = 'Scanning... (Wait 5s)';
      notifyListeners();
      
      _devices = await _service.searchPrinters(_connectionType);
      
      _connectionStatus = _devices.isEmpty ? 'No devices found' : 'Scan complete (${_devices.length})';
    } catch (e) {
      debugPrint('Search error: $e');
      _connectionStatus = 'Error: ${e.toString().split("\n").first}';
      if (e.toString().contains('Bluetooth is turned OFF')) {
        _isBluetoothOff = true;
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> connect(Printer device) async {
    _isLoading = true;
    _connectionStatus = 'Connecting to ${device.name}...';
    notifyListeners();

    try {
      await _service.connect(device);
      _connectedDevice = device;
      _connectionStatus = 'Connected';
      _lastPrinterName = device.name;
      _lastPrinterAddress = device.address;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('printer_name', device.name ?? 'Unknown');
      await prefs.setString('printer_address', device.address ?? '');
      await prefs.setInt('printer_connection_type', _connectionType.index);
    } catch (e) {
      debugPrint('Provider connect error: $e');
      _connectedDevice = null;
      _connectionStatus = 'Connection failed';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _isLoading = true;
    notifyListeners();
    await _service.disconnect();
    _connectedDevice = null;
    _connectionStatus = 'Disconnected';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('printer_name');
    await prefs.remove('printer_address');
    _isLoading = false;
    notifyListeners();
  }

  /// Prints [bytes] (a PNG). Returns false when no printer is connected or sending failed, so
  /// callers can tell the user instead of claiming the page went out.
  Future<bool> printReceiptImage(Uint8List bytes) async {
    if (viaServer) {
      return _viaServer(() => ServerPrintService.instance.printReceiptPng(bytes, title: 'Receipt'));
    }
    if (!_service.isConnected) {
      _connectionStatus = 'Not connected';
      notifyListeners();
      return false;
    }
    return _service.printReceiptImage(bytes, _paperSize, _printSpeed, _isSinglePacket);
  }

  /// Connects to the saved printer if it isn't connected yet. Returns whether one is connected.
  Future<bool> ensureConnected() async {
    final server = ServerPrintService.instance;
    await server.load();
    if (server.enabled) await server.refresh();
    if (isConnected) return true;
    if (_lastPrinterAddress == null && _lastPrinterName == null) return false;
    await autoConnect();
    return isConnected;
  }

  Future<void> printText(List<String> lines) async {
    if (viaServer) {
      await _viaServer(() async => ServerPrintService.instance.sendEscPos(await PrinterService.textBytes(lines, paperSize, feedLines: ServerPrintService.instance.receiptPrinter?.feedLines ?? 2), title: 'Text'));
      return;
    }
    if (!isConnected) {
      _connectionStatus = 'Not connected';
      notifyListeners();
      return;
    }
    await _service.printText(lines, _paperSize);
  }

  Future<void> printDrugLabel(String name, double price, String? barcodeData) async {
    if (viaServer) {
      await _viaServer(() async => ServerPrintService.instance.sendEscPos(await PrinterService.drugLabelBytes(name, price, barcodeData, paperSize, feedLines: ServerPrintService.instance.receiptPrinter?.feedLines ?? 2), title: 'Label'));
      return;
    }
    if (!isConnected) {
      _connectionStatus = 'Not connected';
      notifyListeners();
      return;
    }
    await _service.printDrugLabel(name, price, barcodeData, _paperSize);
  }

  Future<bool> _viaServer(Future<void> Function() send) async {
    try {
      await send();
      lastServerError = null;
      return true;
    } catch (e) {
      lastServerError = e is ClinicSystemApiException ? e.message : '$e';
      debugPrint('Printing through the server failed: $e');
      return false;
    }
  }
}
