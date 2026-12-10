import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'scanner_support.dart';

class QRScannerDialog extends StatefulWidget {
  const QRScannerDialog({super.key});

  @override
  State<QRScannerDialog> createState() => _QRScannerDialogState();
}

class _QRScannerDialogState extends State<QRScannerDialog> {
  final MobileScannerController controller = MobileScannerController();
  bool _isTorchOn = false;
  bool _done = false;

  final TextEditingController _manual = TextEditingController();

  void _submitManual(String v) {
    final code = v.trim();
    if (code.isEmpty || _done) return;
    _done = true;
    Navigator.pop(context, code);
  }

  @override
  void dispose() {
    _manual.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        height: 500,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'امسح الرمز · Scan code',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!kIsWeb)
                  IconButton(
                    icon: Icon(
                      _isTorchOn ? Icons.flash_on : Icons.flash_off,
                      color: _isTorchOn ? Colors.amber : Colors.grey,
                    ),
                    onPressed: () {
                      controller.toggleTorch();
                      setState(() {
                        _isTorchOn = !_isTorchOn;
                      });
                    },
                    tooltip: 'Toggle Flash',
                  ),
                IconButton(
                  icon: const Icon(Icons.cameraswitch),
                  onPressed: () => controller.switchCamera(),
                  tooltip: 'Switch Camera',
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  children: [
                    MobileScanner(
                      controller: controller,
                      errorBuilder: (context, error) => ScannerErrorView(
                        error: error,
                        onRetry: () async {
                          await controller.stop();
                          await controller.start();
                        },
                      ),
                      onDetect: (BarcodeCapture capture) {
                        final List<Barcode> barcodes = capture.barcodes;
                        if (barcodes.isNotEmpty && !_done) {
                          final String? code = barcodes.first.rawValue;
                          if (code != null && code.isNotEmpty) {
                            // The camera reports a code several times a second: close only once.
                            _done = true;
                            Navigator.pop(context, code);
                          }
                        }
                      },
                    ),
                    // Visual Guide Overlay (Green Corners), hidden when the camera failed.
                    ValueListenableBuilder<MobileScannerState>(
                      valueListenable: controller,
                      builder: (context, state, child) =>
                          state.error != null ? const SizedBox.shrink() : IgnorePointer(child: child),
                      child: Center(
                        child: Container(
                          width: 200,
                          height: 200,
                          child: Stack(
                            children: [
                              // Top Left
                              Positioned(
                                top: 0,
                                left: 0,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: const BoxDecoration(
                                    border: Border(
                                      top: BorderSide(color: Colors.greenAccent, width: 4),
                                      left: BorderSide(color: Colors.greenAccent, width: 4),
                                    ),
                                  ),
                                ),
                              ),
                              // Top Right
                              Positioned(
                                top: 0,
                                right: 0,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: const BoxDecoration(
                                    border: Border(
                                      top: BorderSide(color: Colors.greenAccent, width: 4),
                                      right: BorderSide(color: Colors.greenAccent, width: 4),
                                    ),
                                  ),
                                ),
                              ),
                              // Bottom Left
                              Positioned(
                                bottom: 0,
                                left: 0,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: const BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: Colors.greenAccent, width: 4),
                                      left: BorderSide(color: Colors.greenAccent, width: 4),
                                    ),
                                  ),
                                ),
                              ),
                              // Bottom Right
                              Positioned(
                                bottom: 0,
                                right: 0,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: const BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: Colors.greenAccent, width: 4),
                                      right: BorderSide(color: Colors.greenAccent, width: 4),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Scanning Animation or scanning text
                    Positioned(
                      bottom: 20,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                          child: const Text(
                            'ضع الرمز داخل المربع · Align the code in the square',
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Typing, or a USB barcode reader on a PC (it types the code and presses Enter).
            TextField(
              controller: _manual,
              autofocus: kIsWeb && MediaQuery.sizeOf(context).width >= 900,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'اكتب الرمز أو امسحه بقارئ USB · Type or USB-scan the code',
                prefixIcon: const Icon(Icons.keyboard),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                suffixIcon: IconButton(icon: const Icon(Icons.check), onPressed: () => _submitManual(_manual.text)),
              ),
              onSubmitted: _submitManual,
            ),
          ],
        ),
      ),
    );
  }
}
