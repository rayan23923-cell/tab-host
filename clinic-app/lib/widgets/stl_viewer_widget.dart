import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Vertices, VertexMode;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../models/stl_mesh.dart';
import '../providers/l10n_provider.dart';
import '../services/clinic_system_api_service.dart';

const _initialYaw = -0.6;
const _initialPitch = 0.3;
const _minZoom = 0.2;
const _maxZoom = 8.0;

/// Interactive rotate/pinch-zoom view of an already-parsed [StlMesh].
///
/// Pure `dart:ui` software rendering (`Canvas.drawVertices` with a painter's-algorithm depth
/// sort and simple Lambertian shading) rather than a WebView/OpenGL plugin, so it needs nothing
/// beyond what Flutter itself provides on every platform this app targets — consistent with how
/// `services/anesok_camera` avoided a vendor SDK for the dental camera. Fine for the tens-of-
/// thousands-of-triangles range typical of an intraoral/lab scanner export; a very dense scan may
/// feel sluggish while dragging since every triangle is re-projected and re-sorted each frame.
class StlViewer3D extends StatefulWidget {
  const StlViewer3D({super.key, required this.mesh});
  final StlMesh mesh;

  @override
  State<StlViewer3D> createState() => _StlViewer3DState();
}

class _StlViewer3DState extends State<StlViewer3D> {
  double _yaw = _initialYaw;
  double _pitch = _initialPitch;
  double _zoom = 1.0;
  double _zoomAtGestureStart = 1.0;

  void _resetView() {
    setState(() {
      _yaw = _initialYaw;
      _pitch = _initialPitch;
      _zoom = 1.0;
    });
  }

  void _onScroll(PointerScrollEvent event) {
    setState(() {
      final factor = math.exp(-event.scrollDelta.dy * 0.001);
      _zoom = (_zoom * factor).clamp(_minZoom, _maxZoom);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) _onScroll(event);
      },
      child: GestureDetector(
        onScaleStart: (_) => _zoomAtGestureStart = _zoom,
        onScaleUpdate: (details) {
          setState(() {
            if (details.pointerCount >= 2) {
              _zoom = (_zoomAtGestureStart * details.scale).clamp(_minZoom, _maxZoom);
            } else {
              _yaw += details.focalPointDelta.dx * 0.01;
              _pitch = (_pitch + details.focalPointDelta.dy * 0.01).clamp(-1.5, 1.5);
            }
          });
        },
        onDoubleTap: _resetView,
        child: ColoredBox(
          color: Colors.black,
          child: CustomPaint(
            painter: _StlPainter(mesh: widget.mesh, yaw: _yaw, pitch: _pitch, zoom: _zoom),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _StlPainter extends CustomPainter {
  _StlPainter({required this.mesh, required this.yaw, required this.pitch, required this.zoom});

  final StlMesh mesh;
  final double yaw;
  final double pitch;
  final double zoom;

  static final _light = const Vec3(0.4, 0.6, 0.7).normalized;

  @override
  void paint(Canvas canvas, Size size) {
    final triangles = mesh.triangles;
    final n = triangles.length;
    if (n == 0) return;

    final center = mesh.center;
    final invRadius = 1 / mesh.boundingRadius;
    final cosYaw = math.cos(yaw), sinYaw = math.sin(yaw);
    final cosPitch = math.cos(pitch), sinPitch = math.sin(pitch);

    // Rotates a direction (no translation/scale) — used for both points, once already recentered
    // and normalized by the mesh's own bounding radius, and for face normals.
    Vec3 rotate(Vec3 v) {
      final x1 = v.x * cosYaw - v.z * sinYaw;
      final z1 = v.x * sinYaw + v.z * cosYaw;
      final y2 = v.y * cosPitch - z1 * sinPitch;
      final z2 = v.y * sinPitch + z1 * cosPitch;
      return Vec3(x1, y2, z2);
    }

    final rotatedA = List<Vec3>.filled(n, const Vec3(0, 0, 0));
    final rotatedB = List<Vec3>.filled(n, const Vec3(0, 0, 0));
    final rotatedC = List<Vec3>.filled(n, const Vec3(0, 0, 0));
    final shade = Float32List(n);
    final depth = Float32List(n);

    for (var i = 0; i < n; i++) {
      final t = triangles[i];
      final a = rotate((t.a - center) * invRadius);
      final b = rotate((t.b - center) * invRadius);
      final c = rotate((t.c - center) * invRadius);
      rotatedA[i] = a;
      rotatedB[i] = b;
      rotatedC[i] = c;
      depth[i] = (a.z + b.z + c.z) / 3;
      shade[i] = rotate(t.normal).dot(_light).clamp(0.0, 1.0);
    }

    final order = List<int>.generate(n, (i) => i)..sort((i, j) => depth[i].compareTo(depth[j]));

    final scale = size.shortestSide * 0.4 * zoom;
    final cx = size.width / 2, cy = size.height / 2;
    final positions = Float32List(n * 6);
    final colors = Int32List(n * 3);

    for (var vi = 0; vi < n; vi++) {
      final i = order[vi];
      final a = rotatedA[i], b = rotatedB[i], c = rotatedC[i];
      positions[vi * 6 + 0] = cx + a.x * scale;
      positions[vi * 6 + 1] = cy - a.y * scale;
      positions[vi * 6 + 2] = cx + b.x * scale;
      positions[vi * 6 + 3] = cy - b.y * scale;
      positions[vi * 6 + 4] = cx + c.x * scale;
      positions[vi * 6 + 5] = cy - c.y * scale;

      // A neutral off-white surface (dental scans carry no color of their own) lit by [_light],
      // with a floor so the unlit side of the model is dim rather than pure black.
      final grey = (40 + shade[i] * 200).round().clamp(0, 255);
      final packed = Color.fromARGB(255, grey, grey, grey).toARGB32();
      colors[vi * 3] = packed;
      colors[vi * 3 + 1] = packed;
      colors[vi * 3 + 2] = packed;
    }

    final vertices = Vertices.raw(VertexMode.triangles, positions, colors: colors);
    canvas.drawVertices(vertices, BlendMode.srcOver, Paint());
  }

  @override
  bool shouldRepaint(covariant _StlPainter oldDelegate) =>
      oldDelegate.mesh != mesh || oldDelegate.yaw != yaw || oldDelegate.pitch != pitch || oldDelegate.zoom != zoom;
}

/// Loads an STL file (local path or a synced clinic-system file reference — same
/// `ClinicSystemApiService.isRemoteFileRef` split every other patient file viewer in this app
/// uses), parses it off the UI thread, and shows [StlViewer3D] once ready.
class StlViewerScreen extends StatefulWidget {
  const StlViewerScreen({super.key, required this.path, required this.title});
  final String path;
  final String title;

  @override
  State<StlViewerScreen> createState() => _StlViewerScreenState();
}

class _StlViewerScreenState extends State<StlViewerScreen> {
  StlMesh? _mesh;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final Uint8List bytes;
      if (ClinicSystemApiService.isRemoteFileRef(widget.path)) {
        final api = ClinicSystemApiService();
        final response = await http.get(Uri.parse(api.absoluteFileUrl(widget.path)), headers: api.fileAuthHeaders);
        bytes = response.bodyBytes;
      } else {
        bytes = await File(widget.path).readAsBytes();
      }
      final mesh = await compute(StlMesh.parse, bytes);
      if (mounted) setState(() => _mesh = mesh);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title)),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '${l10n.translate('stl_load_failed')}\n$_error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            )
          : _mesh == null
              ? const Center(child: CircularProgressIndicator())
              : Stack(
                  children: [
                    StlViewer3D(mesh: _mesh!),
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: Text(
                        l10n.translate('stl_viewer_hint'),
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ),
                  ],
                ),
    );
  }
}
