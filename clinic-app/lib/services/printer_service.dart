import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../platform/thermal_printer.dart';
import 'package:flutter_thermal_printer/utils/printer.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart' as esc_pos;
import 'package:image/image.dart' as img;
import '../providers/printer_provider.dart' show PrintSpeed;

enum PrinterType { bluetooth, usb }

class PrinterService {
  final _printerPlugin = FlutterThermalPrinter.instance;
  Printer? _connectedPrinter;
  bool _isConnected = false;
  
  bool get isConnected => _isConnected;

  // Search for printers
  Future<List<Printer>> searchPrinters(PrinterType type) async {
    try {
        debugPrint('Available ConnectionTypes: ${ConnectionType.values}');
        
        final connectionType = type == PrinterType.usb 
            ? ConnectionType.values.firstWhere((e) => e.toString().toLowerCase().contains('usb'), orElse: () => ConnectionType.values.first)
            : ConnectionType.values.firstWhere((e) => e.toString().toLowerCase().contains('bluetooth'), orElse: () => ConnectionType.values.first);
        
        List<Printer> discoveredPrinters = [];
        
        // Listen to device stream
        final subscription = _printerPlugin.devicesStream.listen((printers) {
          discoveredPrinters = printers;
          debugPrint('Stream Discovered: ${printers.length} printers');
        });
        
        // Start discovery
        debugPrint('Starting discovery for $connectionType...');
        await _printerPlugin.getPrinters(
          connectionTypes: [connectionType],
        );
        
        // Wait longer for discovery
        await Future.delayed(const Duration(seconds: 5));
        
        await subscription.cancel();
        debugPrint('Discovery ended. Total found: ${discoveredPrinters.length}');
        return discoveredPrinters;
    } catch (e) {
      debugPrint('Error searching printers: $e');
      return [];
    }
  }

  Future<void> connect(Printer printer) async {
    try {
      debugPrint('Service: Connecting to ${printer.name}...');
      final bool? result = await _printerPlugin.connect(printer);
      if (result == true) {
        _connectedPrinter = printer;
        _isConnected = true;
        debugPrint('Service: Connected successfully');
      } else {
        throw Exception('Connection failed');
      }
    } catch (e) {
      debugPrint('Error connecting: $e');
      _isConnected = false;
      rethrow;
    }
  }

  Future<void> disconnect() async {
    if (_connectedPrinter != null) {
      await _printerPlugin.disconnect(_connectedPrinter!);
      _connectedPrinter = null;
      _isConnected = false;
    }
  }

  Future<bool> printReceiptImage(Uint8List imageBytes, esc_pos.PaperSize paperSize, PrintSpeed speed, bool isSinglePacket) async {
    if (_connectedPrinter == null || !isConnected) return false;

    try {
      final profile = await esc_pos.CapabilityProfile.load();
      final generator = esc_pos.Generator(paperSize, profile);
      List<int> bytes = [];

      final img.Image? image = img.decodeImage(imageBytes);
      if (image == null) return false;

      int targetWidth = paperSize == esc_pos.PaperSize.mm58 ? 370 : 570;
      img.Image resizedImage = image;
      if (image.width > targetWidth) {
        resizedImage = img.copyResize(image, width: targetWidth);
      }

      bytes += generator.reset();
      bytes += generator.image(resizedImage);
      bytes += generator.feed(1);
      bytes += generator.cut();

      if (isSinglePacket) {
        debugPrint('Service: Starting strip printing (Continuous Mode)');
        
        await _printerPlugin.printData(_connectedPrinter!, generator.reset(), longData: true);

        const int stripHeight = 200;
        for (int y = 0; y < resizedImage.height; y += stripHeight) {
          int h = (y + stripHeight > resizedImage.height) 
              ? resizedImage.height - y 
              : stripHeight;
          
          final img.Image strip = img.copyCrop(
            resizedImage, 
            x: 0, 
            y: y, 
            width: resizedImage.width, 
            height: h
          );

          await _printerPlugin.printData(
            _connectedPrinter!,
            generator.image(strip),
            longData: true,
          );
        }

        await _printerPlugin.printData(
          _connectedPrinter!,
          generator.feed(1) + generator.cut(),
          longData: true,
        );
        return true;
      }

      // Get chunk size and delay based on speed setting
      int chunkSize;
      int delayMs;
      
      switch (speed) {
        case PrintSpeed.fast:
          chunkSize = 4096;
          delayMs = 5;
          break;
        case PrintSpeed.normal:
          chunkSize = 2048;
          delayMs = 10;
          break;
        case PrintSpeed.slow:
          chunkSize = 1024;
          delayMs = 20;
          break;
      }

      // Send data in chunks
      for (int i = 0; i < bytes.length; i += chunkSize) {
        final end = (i + chunkSize < bytes.length) ? i + chunkSize : bytes.length;
        final chunk = bytes.sublist(i, end);
        
        await _printerPlugin.printData(
          _connectedPrinter!,
          chunk,
          longData: false,
        );
        
        // Delay between chunks
        if (end < bytes.length) {
          await Future.delayed(Duration(milliseconds: delayMs));
        }
      }
      
      return true;
    } catch (e) {
      debugPrint('Print error: $e');
      return false;
    }
  }

  Future<bool> printText(List<String> lines, esc_pos.PaperSize paperSize) async {
    if (_connectedPrinter == null || !isConnected) return false;

    try {
      await _printerPlugin.printData(_connectedPrinter!, await textBytes(lines, paperSize), longData: true);
      return true;
    } catch (e) {
      debugPrint('Print error: $e');
      return false;
    }
  }

  Future<bool> printDrugLabel(String name, double price, String? barcodeData, esc_pos.PaperSize paperSize) async {
    if (_connectedPrinter == null || !isConnected) return false;

    try {
      await _printerPlugin.printData(_connectedPrinter!, await drugLabelBytes(name, price, barcodeData, paperSize), longData: true);
      return true;
    } catch (e) {
      debugPrint('Print label error: $e');
      return false;
    }
  }

  // The ESC/POS bytes for each kind of print, shared with printing through the clinic server
  // (ServerPrintService), which sends the same bytes to a printer attached to the server machine.

  /// A receipt picture (PNG) scaled to the paper and followed by a cut. Null if the PNG can't be read.
  /// Built for printing through the clinic server. Uses raster mode (GS v 0) in strips rather
  /// than column "bit image" mode: the latter relies on the printer honouring a zero line
  /// spacing between 24-dot bands, and many printers don't, which prints white gaps through
  /// the text. The width stays inside the printable area most 80 mm printers really have
  /// (512 dots; 384 on 58 mm), so nothing is cut off at the edge.
  static Future<List<int>?> receiptImageBytes(Uint8List png, esc_pos.PaperSize paperSize, {int feedLines = 2}) async {
    final profile = await esc_pos.CapabilityProfile.load();
    final generator = esc_pos.Generator(paperSize, profile);
    final img.Image? decoded = img.decodeImage(png);
    if (decoded == null) return null;
    final targetWidth = paperSize == esc_pos.PaperSize.mm58 ? 384 : 512;
    final scaled = decoded.width != targetWidth
        ? img.copyResize(decoded, width: targetWidth, interpolation: img.Interpolation.average)
        : decoded;
    // Transparent pixels would print black: put the picture on white paper first.
    final image = img.Image(width: scaled.width, height: scaled.height, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(image, scaled);

    final bytes = <int>[...generator.reset()];
    const stripHeight = 128;
    for (var y = 0; y < image.height; y += stripHeight) {
      final h = (y + stripHeight > image.height) ? image.height - y : stripHeight;
      final strip = img.copyCrop(image, x: 0, y: y, width: image.width, height: h);
      bytes.addAll(generator.imageRaster(strip, align: esc_pos.PosAlign.center));
    }
    if (feedLines > 0) bytes.addAll(generator.feed(feedLines));
    bytes.addAll(generator.cut());
    return bytes;
  }

  static Future<List<int>> textBytes(List<String> lines, esc_pos.PaperSize paperSize, {int feedLines = 2}) async {
    final profile = await esc_pos.CapabilityProfile.load();
    final generator = esc_pos.Generator(paperSize, profile);
    final bytes = <int>[...generator.reset()];
    for (final line in lines) {
      bytes.addAll(generator.text(line, styles: const esc_pos.PosStyles(align: esc_pos.PosAlign.left)));
    }
    if (feedLines > 0) bytes.addAll(generator.feed(feedLines));
    bytes.addAll(generator.cut());
    return bytes;
  }

  static Future<List<int>> drugLabelBytes(String name, double price, String? barcodeData, esc_pos.PaperSize paperSize, {int feedLines = 2}) async {
    final profile = await esc_pos.CapabilityProfile.load();
    final generator = esc_pos.Generator(paperSize, profile);
    final bytes = <int>[...generator.reset()];
    bytes.addAll(generator.text(name, styles: const esc_pos.PosStyles(align: esc_pos.PosAlign.center, height: esc_pos.PosTextSize.size2, width: esc_pos.PosTextSize.size2, bold: true)));
    bytes.addAll(generator.feed(1));
    bytes.addAll(generator.text('Price: $price', styles: const esc_pos.PosStyles(align: esc_pos.PosAlign.center, bold: true)));
    bytes.addAll(generator.feed(1));
    if (barcodeData != null && barcodeData.isNotEmpty) {
      // Code128 is versatile
      bytes.addAll(generator.barcode(esc_pos.Barcode.code128([barcodeData.length > 12 ? barcodeData.substring(0, 12) : barcodeData]), width: 2, height: 50));
    }
    if (feedLines > 0) bytes.addAll(generator.feed(feedLines));
    bytes.addAll(generator.cut());
    return bytes;
  }
}
