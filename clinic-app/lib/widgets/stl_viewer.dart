import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../services/stl/prepared_mesh.dart';

/// Interactive 3D view of a [PreparedModel]: drag to rotate, pinch or scroll to zoom, two fingers to
/// move, double tap to reset.
///
/// Rendering is plain Flutter (`Canvas.drawVertices`), so it works on Android and desktop alike without
/// a GPU-specific plugin: triangles are depth-sorted on the CPU (bucket sort) and drawn far to near with
/// smooth shading from a light at the viewer, lit on both sides so a model with inverted winding still
/// looks right. While the user is touching the model the cheaper preview level of detail is drawn so the
/// frame rate stays high; a moment after the hand stops the full-detail mesh takes over.
class StlViewer extends StatefulWidget {
  const StlViewer({super.key, required this.model, this.baseColor = const Color(0xFFEFE6D2), this.background = const Color(0xFF15181D)});

  final PreparedModel model;
  final Color baseColor;
  final Color background;

  @override
  State<StlViewer> createState() => _StlViewerState();
}

class _StlViewerState extends State<StlViewer> {
  static const _initialYaw = 0.6, _initialPitch = -0.45;
  static const _settleDelay = Duration(milliseconds: 220);

  double _yaw = _initialYaw, _pitch = _initialPitch, _zoom = 1.0;
  Offset _pan = Offset.zero;
  double _startZoom = 1.0;
  bool _interacting = false;
  Timer? _settle;

  late MeshRenderScratch _fullScratch = MeshRenderScratch(widget.model.full);
  late MeshRenderScratch _previewScratch =
      identical(widget.model.preview, widget.model.full) ? _fullScratch : MeshRenderScratch(widget.model.preview);

  @override
  void didUpdateWidget(covariant StlViewer old) {
    super.didUpdateWidget(old);
    if (old.model != widget.model) {
      _fullScratch = MeshRenderScratch(widget.model.full);
      _previewScratch = identical(widget.model.preview, widget.model.full) ? _fullScratch : MeshRenderScratch(widget.model.preview);
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  /// Call inside setState whenever the view changes because of the user.
  void _touched() {
    _interacting = true;
    _settle?.cancel();
    _settle = Timer(_settleDelay, () {
      if (mounted) setState(() => _interacting = false);
    });
  }

  void _reset() => setState(() {
        _yaw = _initialYaw;
        _pitch = _initialPitch;
        _zoom = 1.0;
        _pan = Offset.zero;
      });

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final full = model.full;
    final drawn = _interacting ? model.preview : model.full;
    final scratch = _interacting ? _previewScratch : _fullScratch;
    final dims = full.extent.map((e) => e >= 100 ? e.toStringAsFixed(0) : e.toStringAsFixed(1)).join(' × ');
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          setState(() {
            _zoom = (_zoom * math.exp(-event.scrollDelta.dy / 400)).clamp(0.2, 12.0);
            _touched();
          });
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: _reset,
        onScaleStart: (_) => _startZoom = _zoom,
        onScaleUpdate: (d) {
          setState(() {
            if (d.pointerCount >= 2) {
              _zoom = (_startZoom * d.scale).clamp(0.2, 12.0);
              _pan += d.focalPointDelta;
            } else {
              _yaw += d.focalPointDelta.dx * 0.01;
              _pitch = (_pitch - d.focalPointDelta.dy * 0.01).clamp(-math.pi / 2, math.pi / 2);
            }
            _touched();
          });
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: widget.background,
              child: CustomPaint(
                painter: MeshPainter(mesh: drawn, scratch: scratch, yaw: _yaw, pitch: _pitch, zoom: _zoom, pan: _pan, baseColor: widget.baseColor),
                child: const SizedBox.expand(),
              ),
            ),
            PositionedDirectional(
              start: 12,
              bottom: 10,
              child: Text(
                '${full.triangleCount} triangles${full.isSimplified ? ' (simplified from ${full.originalTriangleCount})' : ''} · $dims',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable buffers for [MeshPainter], so drawing a frame does not allocate: every array has the exact
/// size the mesh needs and is refilled each frame.
class MeshRenderScratch {
  MeshRenderScratch(PreparedMesh mesh)
      : screen = Float32List(mesh.vertexCount * 2),
        depth = Float32List(mesh.vertexCount),
        colors = Int32List(mesh.vertexCount),
        sortedIndices = Uint16List(mesh.triangleCount * 3),
        order = Int32List(mesh.triangleCount),
        bucketOf = Int16List(mesh.triangleCount);

  final Float32List screen; // x,y per vertex
  final Float32List depth; // z per vertex after rotation
  final Int32List colors; // ARGB per vertex
  final Uint16List sortedIndices; // triangle vertex indices, far triangles first
  final Int32List order;
  final Int16List bucketOf;
  final Int32List counts = Int32List(buckets + 1);
  final Int32List shadeLut = Int32List(256);
  int _lutColor = 0;

  static const buckets = 2048;

  /// Colour for each of 256 brightness steps of [base] (built once per base colour).
  Int32List lutFor(Color base) {
    final key = base.toARGB32();
    if (key != _lutColor) {
      final br = base.r * 255, bg = base.g * 255, bb = base.b * 255;
      for (var i = 0; i < 256; i++) {
        final shade = 0.28 + 0.72 * (i / 255);
        shadeLut[i] = 0xFF000000 |
            ((br * shade).round().clamp(0, 255) << 16) |
            ((bg * shade).round().clamp(0, 255) << 8) |
            (bb * shade).round().clamp(0, 255);
      }
      _lutColor = key;
    }
    return shadeLut;
  }
}

/// Draws a [PreparedMesh] with the given orientation. Public so tests can render it off-screen.
class MeshPainter extends CustomPainter {
  MeshPainter({
    required this.mesh,
    required this.scratch,
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.pan,
    required this.baseColor,
  });

  final PreparedMesh mesh;
  final MeshRenderScratch scratch;
  final double yaw, pitch, zoom;
  final Offset pan;
  final Color baseColor;

  // Light direction (towards the viewer, slightly from above-left), unit length.
  static const _lx = -0.30, _ly = 0.42, _lz = 0.856;

  @override
  void paint(Canvas canvas, Size size) {
    final vertexCount = mesh.vertexCount, triCount = mesh.triangleCount;
    if (triCount == 0 || size.isEmpty) return;

    final cyaw = math.cos(yaw), syaw = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);
    // Rotation: first about the vertical axis by yaw, then about the horizontal axis by pitch.
    final r00 = cyaw, r02 = syaw;
    final r10 = sp * syaw, r11 = cp, r12 = -sp * cyaw;
    final r20 = -cp * syaw, r21 = sp, r22 = cp * cyaw;

    // Screen mapping (orthographic): model radius 1 fills 45% of the shorter side at zoom 1.
    final scale = math.min(size.width, size.height) * 0.45 * zoom;
    final cx = size.width / 2 + pan.dx, cy = size.height / 2 + pan.dy;

    final lut = scratch.lutFor(baseColor);
    final pos = mesh.positions, nrm = mesh.vertexNormals;
    final screen = scratch.screen, depth = scratch.depth, colors = scratch.colors;

    // One pass over the vertices: position, depth and smooth two-sided shading.
    for (var v = 0, i = 0; v < vertexCount; v++, i += 3) {
      final x = pos[i], y = pos[i + 1], z = pos[i + 2];
      screen[v * 2] = cx + (r00 * x + r02 * z) * scale;
      screen[v * 2 + 1] = cy - (r10 * x + r11 * y + r12 * z) * scale;
      depth[v] = r20 * x + r21 * y + r22 * z;

      final nx = nrm[i], ny = nrm[i + 1], nz = nrm[i + 2];
      var lambert = (r00 * nx + r02 * nz) * _lx + (r10 * nx + r11 * ny + r12 * nz) * _ly + (r20 * nx + r21 * ny + r22 * nz) * _lz;
      if (lambert < 0) lambert = -lambert; // two-sided
      var step = (lambert * 255).toInt();
      if (step > 255) step = 255;
      colors[v] = lut[step];
    }

    // Depth of each triangle (sum of its vertex depths) -> bucket, then a counting sort: O(n).
    const buckets = MeshRenderScratch.buckets;
    const zRange = 3.6; // model radius is 1 so mean depth lies well inside [-1.8, 1.8]
    const bucketScale = buckets / (zRange * 3);
    final idx = mesh.indices;
    final bucketOf = scratch.bucketOf;
    final counts = scratch.counts..fillRange(0, buckets + 1, 0);
    for (var t = 0, i = 0; t < triCount; t++, i += 3) {
      final z = depth[idx[i]] + depth[idx[i + 1]] + depth[idx[i + 2]];
      var k = ((z + zRange * 1.5) * bucketScale).toInt();
      if (k < 0) k = 0;
      if (k >= buckets) k = buckets - 1;
      bucketOf[t] = k;
      counts[k + 1]++;
    }
    for (var k = 0; k < buckets; k++) {
      counts[k + 1] += counts[k];
    }
    final order = scratch.order;
    for (var t = 0; t < triCount; t++) {
      order[counts[bucketOf[t]]++] = t;
    }
    final sorted = scratch.sortedIndices;
    for (var o = 0, w = 0; o < triCount; o++, w += 3) {
      final s = order[o] * 3;
      sorted[w] = idx[s];
      sorted[w + 1] = idx[s + 1];
      sorted[w + 2] = idx[s + 2];
    }

    final vertices = ui.Vertices.raw(ui.VertexMode.triangles, screen, colors: colors, indices: sorted);
    canvas.drawVertices(vertices, BlendMode.srcOver, Paint());
    vertices.dispose();
  }

  @override
  bool shouldRepaint(covariant MeshPainter old) =>
      old.mesh != mesh || old.yaw != yaw || old.pitch != pitch || old.zoom != zoom || old.pan != pan || old.baseColor != baseColor;
}
