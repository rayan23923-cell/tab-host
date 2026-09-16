import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/photo_template.dart';
import '../providers/l10n_provider.dart';

/// One photo captured during a [GuidedCaptureCameraScreen] session, tagged with the template
/// shot type it was taken for.
class GuidedCaptureResult {
  final File file;
  final String templateLabel;
  const GuidedCaptureResult(this.file, this.templateLabel);
}

/// Walks the clinician through [templates] one at a time — live camera preview with a guide
/// overlay for the current shot, Skip to move on without saving, and End to stop early — and
/// pops with every photo captured so far as a `List<GuidedCaptureResult>` (empty if none).
class GuidedCaptureCameraScreen extends StatefulWidget {
  final List<PhotoTemplate> templates;

  const GuidedCaptureCameraScreen({super.key, required this.templates});

  @override
  State<GuidedCaptureCameraScreen> createState() => _GuidedCaptureCameraScreenState();
}

class _GuidedCaptureCameraScreenState extends State<GuidedCaptureCameraScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _cameraIndex = 0;
  bool _isFlashOn = false;
  bool _showGrid = false;
  List<double> _zoomPresets = const [1.0, 1.0, 1.0];
  int _zoomPresetIndex = 0;
  int _currentIndex = 0;
  bool _isCapturing = false;
  final List<GuidedCaptureResult> _captured = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      controller.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) return;
      final controller = CameraController(_cameras[_cameraIndex], ResolutionPreset.high, enableAudio: false);
      _controller = controller;
      await controller.initialize();
      final minZoom = await controller.getMinZoomLevel();
      final maxZoom = await controller.getMaxZoomLevel();
      _zoomPresets = _buildZoomPresets(minZoom, maxZoom);
      _zoomPresetIndex = 0;
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('GuidedCaptureCameraScreen: camera init error: $e');
    }
  }

  // Three evenly-spread presets between the lens' own min/max zoom, rather than fixed
  // multipliers — a device's actual zoom range varies, and a preset past its real max would
  // just get silently clamped by setZoomLevel.
  List<double> _buildZoomPresets(double min, double max) {
    if (max <= min) return [min, min, min];
    return [min, min + (max - min) * 0.35, min + (max - min) * 0.75];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  PhotoTemplate get _currentTemplate => widget.templates[_currentIndex];
  bool get _isLastShot => _currentIndex >= widget.templates.length - 1;

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.setFlashMode(_isFlashOn ? FlashMode.off : FlashMode.torch);
      setState(() => _isFlashOn = !_isFlashOn);
    } catch (e) {
      debugPrint('GuidedCaptureCameraScreen: flash toggle error: $e');
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    final old = _controller;
    _controller = null;
    if (mounted) setState(() {});
    await old?.dispose();
    await _initCamera();
  }

  Future<void> _applyZoomPreset(int index) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() => _zoomPresetIndex = index);
    try {
      await controller.setZoomLevel(_zoomPresets[index]);
    } catch (e) {
      debugPrint('GuidedCaptureCameraScreen: zoom error: $e');
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      HapticFeedback.mediumImpact();
      final XFile file = await controller.takePicture();
      _captured.add(GuidedCaptureResult(File(file.path), _currentTemplate.label));
      _advance();
    } catch (e) {
      debugPrint('GuidedCaptureCameraScreen: capture error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Capture failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  void _skip() {
    if (_isCapturing) return;
    _advance();
  }

  void _advance() {
    if (_isLastShot) {
      _finish();
    } else {
      setState(() => _currentIndex++);
    }
  }

  void _finish() => Navigator.of(context).pop(_captured);

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope(
      // The system back gesture/button should behave like End (return whatever was captured
      // so far) instead of just discarding this screen's result.
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _finish();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      margin: const EdgeInsets.all(4),
                      decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2)),
                      child: (controller != null && controller.value.isInitialized)
                          ? ClipRect(child: CameraPreview(controller))
                          : const Center(child: CircularProgressIndicator(color: Colors.white)),
                    ),
                    if (_showGrid) const IgnorePointer(child: CustomPaint(painter: _GridPainter(), size: Size.infinite)),
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _GuideOverlayPainter(_currentTemplate.guide),
                        size: Size.infinite,
                      ),
                    ),
                    Positioned(
                      bottom: 12,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                          child: Text(_currentTemplate.label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 12,
                      child: Text(
                        '${_currentIndex + 1} / ${widget.templates.length}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              _buildToolsRow(),
              _buildBottomNav(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolsRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const SizedBox(width: 12),
          Row(
            children: List.generate(_zoomPresets.length, (i) {
              final selected = i == _zoomPresetIndex;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _pillButton(
                  label: '${_zoomPresets[i].toStringAsFixed(1)}x',
                  selected: selected,
                  onTap: () => _applyZoomPreset(i),
                ),
              );
            }),
          ),
          Row(
            children: [
              _iconTool(
                icon: _isFlashOn ? Icons.flash_on : Icons.flash_off,
                onTap: _toggleFlash,
              ),
              const SizedBox(width: 8),
              _iconTool(
                icon: Icons.grid_3x3,
                selected: _showGrid,
                onTap: () => setState(() => _showGrid = !_showGrid),
              ),
              const SizedBox(width: 8),
              _iconTool(icon: Icons.cameraswitch_outlined, onTap: _switchCamera),
            ],
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }

  Widget _pillButton({required String label, required bool selected, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white24,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label, style: TextStyle(color: selected ? Colors.black : Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _iconTool({required IconData icon, required VoidCallback onTap, bool selected = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white24,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: selected ? Colors.black : Colors.white, size: 20),
      ),
    );
  }

  Widget _buildBottomNav() {
    final l10n = context.read<L10nProvider>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16, top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _textPill(l10n.translate('guided_capture_end'), onTap: _finish),
          GestureDetector(
            onTap: _isCapturing ? null : _capture,
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                border: Border.all(color: Colors.white70, width: 4),
              ),
              child: _isCapturing ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 2)) : null,
            ),
          ),
          _textPill(l10n.translate('guided_capture_skip'), onTap: _skip),
        ],
      ),
    );
  }

  Widget _textPill(String label, {required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// A rule-of-thirds framing grid, purely a shooting aid — toggled by the grid icon.
class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.35)
      ..strokeWidth = 1;
    for (final f in [1 / 3, 2 / 3]) {
      canvas.drawLine(Offset(size.width * f, 0), Offset(size.width * f, size.height), paint);
      canvas.drawLine(Offset(0, size.height * f), Offset(size.width, size.height * f), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => false;
}

/// Generic positioning guide for the current shot — an oval for face/portrait poses, a
/// rounded frame for intraoral/occlusal poses, nothing for Freestyle. Deliberately simple
/// rather than exact per-pose artwork (13 real illustrations would be a separate asset effort).
class _GuideOverlayPainter extends CustomPainter {
  final PhotoTemplateGuide guide;
  const _GuideOverlayPainter(this.guide);

  @override
  void paint(Canvas canvas, Size size) {
    if (guide == PhotoTemplateGuide.none) return;
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    if (guide == PhotoTemplateGuide.face) {
      final center = Offset(size.width / 2, size.height * 0.4);
      final ovalRect = Rect.fromCenter(center: center, width: size.width * 0.55, height: size.height * 0.4);
      canvas.drawOval(ovalRect, paint);
      final path = Path()
        ..moveTo(center.dx - ovalRect.width * 0.5, size.height * 0.78)
        ..quadraticBezierTo(center.dx, size.height * 0.62, center.dx + ovalRect.width * 0.5, size.height * 0.78);
      canvas.drawPath(path, paint);
    } else if (guide == PhotoTemplateGuide.teeth) {
      final rect = Rect.fromCenter(center: Offset(size.width / 2, size.height * 0.45), width: size.width * 0.72, height: size.height * 0.2);
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(28));
      canvas.drawRRect(rrect, paint);
      canvas.drawLine(
        Offset(rect.center.dx, rect.top + 6),
        Offset(rect.center.dx, rect.bottom - 6),
        paint..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GuideOverlayPainter oldDelegate) => oldDelegate.guide != guide;
}
