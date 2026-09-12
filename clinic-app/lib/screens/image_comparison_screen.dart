import 'dart:io';
import 'package:flutter/material.dart';
import '../services/clinic_system_api_service.dart';

/// Renders [path] whether it's still only on local device storage or has been uploaded to
/// clinic-system — same reasoning as `patient_details_screen.dart`'s `_patientFileImage`.
Widget _comparisonImage(String path, {BoxFit? fit}) {
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return Image.network(api.absoluteFileUrl(path), fit: fit, headers: api.fileAuthHeaders);
  }
  return Image.file(File(path), fit: fit);
}

class ImageComparisonScreen extends StatefulWidget {
  final String beforeImagePath;
  final String afterImagePath;

  const ImageComparisonScreen({
    super.key,
    required this.beforeImagePath,
    required this.afterImagePath,
  });

  @override
  State<ImageComparisonScreen> createState() => _ImageComparisonScreenState();
}

class _ImageComparisonScreenState extends State<ImageComparisonScreen> {
  double _splitValue = 0.5; // 0.0 to 1.0

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Before vs After'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      backgroundColor: Colors.black,
      body: InteractiveViewer(
        minScale: 0.5,
        maxScale: 4.0,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;

            return Stack(
              children: [
                // Bottom Layer (After Image) - Full Width
                Positioned.fill(
                  child: _comparisonImage(widget.afterImagePath, fit: BoxFit.contain),
                ),
                
                // Top Layer (Before Image) - Clipped
                Positioned.fill(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: _splitValue,
                      child: SizedBox(
                        width: width,
                        height: height,
                        child: _comparisonImage(widget.beforeImagePath, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),

                // The Divider Line and Handle
                Positioned(
                  left: (width * _splitValue) - 2.0, // Center the line
                  top: 0,
                  bottom: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragUpdate: (details) {
                      setState(() {
                        _splitValue += details.delta.dx / width;
                        _splitValue = _splitValue.clamp(0.0, 1.0);
                      });
                    },
                    child: SizedBox(
                      width: 40, // Touch target width
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // The visual line
                           Container(
                            width: 4,
                            color: Colors.white,
                          ),
                          // The Handle Circle
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.5),
                                  blurRadius: 4,
                                  spreadRadius: 1,
                                )
                              ],
                            ),
                            child: const Icon(Icons.compare_arrows, size: 20, color: Colors.black),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Labels
                Positioned(
                  left: 16,
                  bottom: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: const Text('BEFORE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: const Text('AFTER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
