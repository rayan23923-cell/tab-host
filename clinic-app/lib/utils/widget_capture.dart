import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Turns the widget under a [RepaintBoundary] into PNG bytes (used for thermal printing and for
/// putting on-screen charts into PDFs).
///
/// Don't poll `RenderObject.debugNeedsPaint` to wait for the widget: it is a debug-only getter
/// that throws `LateInitializationError: Local 'result' has not been initialized` in release
/// builds, which is exactly how "Print & Save" broke on phones while it worked in debug. Waiting
/// for the next frames is the release-safe way to know the widget has been laid out and painted.
Future<Uint8List?> captureBoundaryPng(
  GlobalKey key, {
  double pixelRatio = 3.0,
  Duration settle = const Duration(milliseconds: 250),
}) async {
  // Give a freshly inserted widget time to build, and network/file images inside it time to load.
  if (settle > Duration.zero) await Future<void>.delayed(settle);
  for (var i = 0; i < 2; i++) {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }

  final renderObject = key.currentContext?.findRenderObject();
  if (renderObject is! RenderRepaintBoundary || !renderObject.attached) return null;

  final ui.Image image = await renderObject.toImage(pixelRatio: pixelRatio);
  try {
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
