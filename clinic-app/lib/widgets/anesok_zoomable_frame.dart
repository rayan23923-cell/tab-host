import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Digital zoom of the live picture, shared by everything that can change it: the camera's own zoom keys,
/// the on-screen buttons and a pinch on the picture (the camera has no optical zoom; the vendor app also
/// just enlarges the frame).
class CameraZoomController extends ChangeNotifier {
  static const minZoom = 1.0;
  static const maxZoom = 5.0;

  /// Each press of a zoom key (or button) multiplies/divides the zoom by this.
  static const step = 1.25;

  /// The levels the camera's single zoom key steps through. It has no zoom-out key: like the vendor app,
  /// the press after the biggest level returns to no zoom.
  static const cycleLevels = [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0];

  double _zoom = minZoom;
  double get zoom => _zoom;
  bool get canZoomIn => _zoom < maxZoom - 1e-6;
  bool get canZoomOut => _zoom > minZoom + 1e-6;

  void zoomIn([int presses = 1]) => _set(_zoom * math.pow(step, presses));
  void zoomOut([int presses = 1]) => _set(_zoom / math.pow(step, presses));
  void reset() => _set(minZoom);

  /// One or more presses of the camera's zoom key: next level up, and back to 1x after the last one.
  /// From a zoom set by pinching, it goes to the next level above the current zoom.
  void cycle([int presses = 1]) {
    for (var i = 0; i < presses; i++) {
      final next = cycleLevels.firstWhere((l) => l > _zoom + 1e-6, orElse: () => minZoom);
      _set(next);
    }
  }

  /// Reports a zoom that came from a pinch gesture. The view is already there, so it is not asked to move.
  void reportGesture(double zoom) => _set(zoom);

  void _set(double value) {
    final z = value.clamp(minZoom, maxZoom).toDouble();
    if ((z - _zoom).abs() < 1e-9) return;
    _zoom = z;
    notifyListeners();
  }
}

/// Shows [child] with pinch/drag zoom that follows a [CameraZoomController] both ways: pinching updates the
/// controller, and changing the controller (a key press on the camera) zooms the picture about its centre.
/// Double tap returns to 1x.
class ZoomableFrame extends StatefulWidget {
  const ZoomableFrame({super.key, required this.controller, required this.child});

  final CameraZoomController controller;
  final Widget child;

  @override
  State<ZoomableFrame> createState() => _ZoomableFrameState();
}

class _ZoomableFrameState extends State<ZoomableFrame> {
  final _transform = TransformationController();
  final _viewerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_apply);
    _apply();
  }

  @override
  void didUpdateWidget(covariant ZoomableFrame old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_apply);
      widget.controller.addListener(_apply);
      _apply();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_apply);
    _transform.dispose();
    super.dispose();
  }

  double get _scale => _transform.value.getMaxScaleOnAxis();

  void _apply() {
    final target = widget.controller.zoom;
    final current = _scale;
    if ((current - target).abs() < 1e-3) return;
    if (target <= CameraZoomController.minZoom + 1e-6) {
      _transform.value = Matrix4.identity();
      return;
    }
    final size = (_viewerKey.currentContext?.findRenderObject() as RenderBox?)?.size;
    if (size == null || size.isEmpty) {
      // Not laid out yet: start from the centre-zoomed matrix once it is.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _apply();
      });
      return;
    }
    final c = size.center(Offset.zero);
    final f = target / current;
    final about = Matrix4.translationValues(c.dx, c.dy, 0) * Matrix4.diagonal3Values(f, f, 1) * Matrix4.translationValues(-c.dx, -c.dy, 0);
    final m = about * _transform.value;
    // Keep the picture covering the view (zooming out while panned could otherwise expose an edge).
    final s = m.getMaxScaleOnAxis();
    m.storage[12] = m.storage[12].clamp(size.width * (1 - s), 0.0);
    m.storage[13] = m.storage[13].clamp(size.height * (1 - s), 0.0);
    _transform.value = m;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onDoubleTap: widget.controller.reset,
        child: InteractiveViewer(
          key: _viewerKey,
          transformationController: _transform,
          minScale: CameraZoomController.minZoom,
          maxScale: CameraZoomController.maxZoom,
          onInteractionUpdate: (_) => widget.controller.reportGesture(_scale),
          onInteractionEnd: (_) => widget.controller.reportGesture(_scale),
          child: widget.child,
        ),
      );
}
