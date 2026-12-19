import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../services/pharmacy_scan_parser.dart';
import '../../widgets/scanner_support.dart';
import 'ph_strings.dart';

/// Camera scanning is available on phones, tablets and in the browser version; on the Windows
/// app a USB barcode reader types into the text field instead.
bool get phCameraAvailable => cameraScanAvailable;

/// Whether a screen may open the camera by itself (price check "scan on open"). In a PC browser
/// the cashier usually has a USB reader, so the camera opens only when asked.
bool phAutoOpenCamera(BuildContext context) =>
    phCameraAvailable && !(kIsWeb && MediaQuery.sizeOf(context).width >= 900);

/// Opens the scanner and returns the first code read, or null if closed.
Future<PharmacyScan?> scanOnce(BuildContext context) {
  return Navigator.of(context).push<PharmacyScan>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PharmacyScannerPage(onScan: (scan) async => false),
    ),
  );
}

/// Full-screen scanner. [onScan] returns true to keep scanning (continuous mode) or false to
/// close the page and hand back that scan.
class PharmacyScannerPage extends StatefulWidget {
  final Future<bool> Function(PharmacyScan scan) onScan;
  final String? title;
  /// Read on every rebuild, for a title that changes as scanning moves on (one item after another).
  final String Function()? titleOf;
  /// Shows a "skip" button; returns false when nothing is left, which closes the page.
  final bool Function()? onSkip;

  const PharmacyScannerPage({super.key, required this.onScan, this.title, this.titleOf, this.onSkip});

  @override
  State<PharmacyScannerPage> createState() => _PharmacyScannerPageState();
}

class _PharmacyScannerPageState extends State<PharmacyScannerPage> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.dataMatrix,
      BarcodeFormat.qrCode,
    ],
  );
  final TextEditingController _manual = TextEditingController();
  String? _lastCode;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;
  String? _flash;

  @override
  void dispose() {
    _controller.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _handle(String raw) async {
    final now = DateTime.now();
    // The camera reports the same code many times a second: ignore repeats for 2 seconds.
    if (_busy || (raw == _lastCode && now.difference(_lastAt).inMilliseconds < 2000)) return;
    _lastCode = raw;
    _lastAt = now;
    _busy = true;
    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);
    final scan = PharmacyScanParser.parse(raw);
    try {
      final keepGoing = await widget.onScan(scan);
      if (!mounted) return;
      if (keepGoing) {
        setState(() => _flash = scan.code);
      } else {
        Navigator.of(context).pop(scan);
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.titleOf?.call() ?? widget.title ?? ph(context, 'scan_box')),
        actions: [
          if (widget.onSkip != null)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.skip_next),
              label: Text(ph(context, 'scan_skip')),
              onPressed: () {
                if (widget.onSkip!()) {
                  setState(() => _flash = null);
                } else {
                  Navigator.of(context).pop();
                }
              },
            ),
          if (phCameraAvailable) TorchToggleButton(controller: _controller, color: Colors.white),
          if (phCameraAvailable)
            IconButton(icon: const Icon(Icons.cameraswitch), onPressed: () => _controller.switchCamera()),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: phCameraAvailable
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: _controller,
                        errorBuilder: (context, error) => ScannerErrorView(
                          error: error,
                          onRetry: () async {
                            await _controller.stop();
                            await _controller.start();
                          },
                        ),
                        onDetect: (capture) {
                          for (final b in capture.barcodes) {
                            final v = b.rawValue;
                            if (v != null && v.isNotEmpty) {
                              _handle(v);
                              break;
                            }
                          }
                        },
                      ),
                      // The aiming frame, hidden when the camera failed so it doesn't cover the reason.
                      ValueListenableBuilder<MobileScannerState>(
                        valueListenable: _controller,
                        builder: (context, state, _) => state.error != null
                            ? const SizedBox.shrink()
                            : Center(
                                child: IgnorePointer(
                                  child: Container(
                                    width: 260,
                                    height: 180,
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.greenAccent, width: 3),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      if (_flash != null)
                        Positioned(
                          top: 16,
                          left: 16,
                          right: 16,
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: Colors.green.shade700, borderRadius: BorderRadius.circular(10)),
                            child: Text('✓ $_flash', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ),
                        ),
                    ],
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(ph(context, 'scan_hint'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                    ),
                  ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: SafeArea(
              top: false,
              child: TextField(
                controller: _manual,
                // A PC browser usually has a USB reader that types here; a phone uses the camera.
                autofocus: !phCameraAvailable || (kIsWeb && MediaQuery.sizeOf(context).width >= 900),
                decoration: InputDecoration(
                  labelText: ph(context, 'barcode'),
                  prefixIcon: const Icon(Icons.keyboard),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.check),
                    onPressed: () {
                      final v = _manual.text.trim();
                      _manual.clear();
                      if (v.isNotEmpty) _handle(v);
                    },
                  ),
                ),
                onSubmitted: (v) {
                  _manual.clear();
                  if (v.trim().isNotEmpty) _handle(v.trim());
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
