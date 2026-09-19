import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'stl_parser.dart';

/// A mesh ready for interactive display: shared vertices, unit-sized and centred, with face normals.
class PreparedMesh {
  PreparedMesh({
    required this.positions,
    required this.indices,
    required this.normals,
    required this.vertexNormals,
    required this.extent,
    required this.originalTriangleCount,
    this.simplified = false,
  });

  /// x,y,z per vertex, centred on the origin and scaled so the model fits a sphere of radius 1.
  final Float32List positions;

  /// 3 vertex indices per triangle.
  final Uint32List indices;

  /// One unit normal (x,y,z) per triangle, oriented outwards where that can be told.
  final Float32List normals;

  /// One unit normal per vertex (area-weighted average of the triangles around it) for smooth shading.
  final Float32List vertexNormals;

  /// Size of the ORIGINAL model along x, y, z in the file's units (millimetres for dental scans).
  final List<double> extent;

  /// Triangle count of the file before any simplification.
  final int originalTriangleCount;

  /// True only when detail was actually reduced to keep the view responsive. Welding and dropping
  /// zero-area triangles also lowers the count, but that loses no visible detail.
  final bool simplified;

  int get vertexCount => positions.length ~/ 3;
  int get triangleCount => indices.length ~/ 3;
  bool get isSimplified => simplified;
}

/// Most vertices one indexed draw call can address (indices are 16-bit).
const int kMaxIndexedVertices = 65000;

/// A model at two levels of detail: [preview] is cheap enough to redraw at full frame rate while the user
/// is rotating or zooming, [full] is what is shown once the hand stops. Identical for small models.
class PreparedModel {
  const PreparedModel({required this.preview, required this.full});

  /// A model with a single level of detail.
  PreparedModel.single(PreparedMesh mesh) : preview = mesh, full = mesh;

  final PreparedMesh preview;
  final PreparedMesh full;
}

/// Parses [bytes] and prepares both levels of detail, on a background isolate so a large scan does not
/// freeze the UI. Throws [StlFormatException] for unusable files.
Future<PreparedModel> prepareStlBytes(Uint8List bytes, {int maxTriangles = 130000, int previewTriangles = 25000}) {
  return Isolate.run(() => prepareModel(parseStl(bytes), maxTriangles: maxTriangles, previewTriangles: previewTriangles));
}

/// [prepareMesh] at full and preview detail (parsed and welded once, clustered twice).
PreparedModel prepareModel(StlMesh soup, {int maxTriangles = 130000, int previewTriangles = 25000}) {
  final full = prepareMesh(soup, maxTriangles: maxTriangles);
  if (full.triangleCount <= previewTriangles) return PreparedModel.single(full);
  return PreparedModel(preview: prepareMesh(soup, maxTriangles: previewTriangles), full: full);
}

/// Welds duplicate vertices, simplifies down to about [maxTriangles] if the mesh is larger, drops
/// degenerate triangles, normalises the size and computes the normals.
///
/// Simplification is vertex clustering: vertices falling in the same cell of a regular grid are merged
/// into their average and triangles that collapse are removed. It is fast and never fails, at the cost
/// of fine detail, which is fine for looking at a model and rotating it (the original file is kept
/// untouched for anything else).
PreparedMesh prepareMesh(StlMesh soup, {int maxTriangles = 150000}) {
  final tri = soup.triangles;
  final triCount = soup.triangleCount;

  // Bounding box.
  var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;
  for (var i = 0; i < tri.length; i += 3) {
    final x = tri[i], y = tri[i + 1], z = tri[i + 2];
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
    if (z < minZ) minZ = z;
    if (z > maxZ) maxZ = z;
  }
  final ex = maxX - minX, ey = maxY - minY, ez = maxZ - minZ;
  final maxExtent = math.max(ex, math.max(ey, ez));
  if (!(maxExtent > 0)) throw const StlFormatException('The model has no size (all points are identical)');

  // 1. Weld exact/near-duplicate vertices (quantised to a very fine grid).
  final weldCell = maxExtent / 1000000.0;
  final vertexOf = <int, int>{};
  final pos = <double>[]; // welded positions
  final idx = Uint32List(triCount * 3);
  int lookup(double x, double y, double z) {
    final key = _cellKey(((x - minX) / weldCell).floor(), ((y - minY) / weldCell).floor(), ((z - minZ) / weldCell).floor());
    final existing = vertexOf[key];
    if (existing != null) return existing;
    final id = pos.length ~/ 3;
    vertexOf[key] = id;
    pos
      ..add(x)
      ..add(y)
      ..add(z);
    return id;
  }

  for (var t = 0; t < triCount; t++) {
    final b = t * 9;
    idx[t * 3] = lookup(tri[b], tri[b + 1], tri[b + 2]);
    idx[t * 3 + 1] = lookup(tri[b + 3], tri[b + 4], tri[b + 5]);
    idx[t * 3 + 2] = lookup(tri[b + 6], tri[b + 7], tri[b + 8]);
  }
  var positions = Float64List.fromList(pos);
  var indices = _dropDegenerate(idx);

  // 2. Simplify big meshes by clustering vertices on a grid. A surface with T triangles has about T/2
  //    vertices, and roughly half the grid cells along a surface are occupied, so sqrt(T) cells per axis
  //    is a good first guess; if the result is still too big the grid is coarsened and clustering is
  //    redone from the ORIGINAL welded mesh (never from a previous result, so errors do not accumulate).
  var simplified = false;
  bool tooBig() => indices.length ~/ 3 > maxTriangles || positions.length ~/ 3 > kMaxIndexedVertices;
  if (tooBig()) {
    simplified = true;
    final basePositions = positions, baseIndices = indices;
    var cells = math.max(8.0, math.sqrt(maxTriangles.toDouble()) * 1.3);
    for (var attempt = 0; attempt < 60; attempt++) {
      final r = _cluster(basePositions, baseIndices, minX, minY, minZ, maxExtent / cells);
      positions = r.$1;
      indices = r.$2;
      if (!tooBig() || cells <= 3) break;
      cells = math.max(3.0, cells * 0.88);
    }
  }

  // 3. Centre, scale to a unit sphere, and compute normals.
  final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2, cz = (minZ + maxZ) / 2;
  final scale = 2.0 / maxExtent;
  final outPos = Float32List(positions.length);
  for (var i = 0; i < positions.length; i += 3) {
    outPos[i] = ((positions[i] - cx) * scale);
    outPos[i + 1] = ((positions[i + 1] - cy) * scale);
    outPos[i + 2] = ((positions[i + 2] - cz) * scale);
  }
  final (normals, vertexNormals) = _computeNormals(outPos, indices);

  return PreparedMesh(
    positions: outPos,
    indices: indices,
    normals: normals,
    vertexNormals: vertexNormals,
    extent: [ex, ey, ez],
    originalTriangleCount: triCount,
    simplified: simplified,
  );
}

/// 21 bits per axis packed into one int (fine grid up to 2M cells per axis).
int _cellKey(int x, int y, int z) => (x & 0x1FFFFF) | ((y & 0x1FFFFF) << 21) | ((z & 0x1FFFFF) << 42);

Uint32List _dropDegenerate(Uint32List idx) {
  final out = Uint32List(idx.length);
  var n = 0;
  for (var t = 0; t < idx.length; t += 3) {
    final a = idx[t], b = idx[t + 1], c = idx[t + 2];
    if (a == b || b == c || a == c) continue;
    out[n++] = a;
    out[n + 0] = b;
    out[n + 1] = c;
    n += 2;
  }
  return Uint32List.sublistView(out, 0, n);
}

(Float64List, Uint32List) _cluster(Float64List pos, Uint32List indices, double minX, double minY, double minZ, double cell) {
  final vertexCount = pos.length ~/ 3;
  final clusterOf = <int, int>{};
  final remap = Int32List(vertexCount);
  final sums = <double>[];
  final counts = <int>[];
  for (var v = 0; v < vertexCount; v++) {
    final x = pos[v * 3], y = pos[v * 3 + 1], z = pos[v * 3 + 2];
    final key = _cellKey(((x - minX) / cell).floor(), ((y - minY) / cell).floor(), ((z - minZ) / cell).floor());
    var c = clusterOf[key];
    if (c == null) {
      c = counts.length;
      clusterOf[key] = c;
      counts.add(0);
      sums
        ..add(0)
        ..add(0)
        ..add(0);
    }
    remap[v] = c;
    counts[c]++;
    sums[c * 3] += x;
    sums[c * 3 + 1] += y;
    sums[c * 3 + 2] += z;
  }
  final newPos = Float64List(counts.length * 3);
  for (var c = 0; c < counts.length; c++) {
    newPos[c * 3] = sums[c * 3] / counts[c];
    newPos[c * 3 + 1] = sums[c * 3 + 1] / counts[c];
    newPos[c * 3 + 2] = sums[c * 3 + 2] / counts[c];
  }
  final mapped = Uint32List(indices.length);
  for (var i = 0; i < indices.length; i++) {
    mapped[i] = remap[indices[i]];
  }
  return (newPos, _dropDegenerate(mapped));
}

/// Unit normals per triangle and per vertex, all flipped together when the winding turns out to point
/// inwards (measured by whether normals mostly point away from the centre of the model). Vertex normals
/// are the area-weighted average of the triangles that share the vertex.
(Float32List, Float32List) _computeNormals(Float32List pos, Uint32List indices) {
  final triCount = indices.length ~/ 3;
  final normals = Float32List(triCount * 3);
  final vertexNormals = Float32List(pos.length);
  var outward = 0.0;
  for (var t = 0; t < triCount; t++) {
    final ia = indices[t * 3], ib = indices[t * 3 + 1], ic = indices[t * 3 + 2];
    final a = ia * 3, b = ib * 3, c = ic * 3;
    final ux = pos[b] - pos[a], uy = pos[b + 1] - pos[a + 1], uz = pos[b + 2] - pos[a + 2];
    final vx = pos[c] - pos[a], vy = pos[c + 1] - pos[a + 1], vz = pos[c + 2] - pos[a + 2];
    var nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx; // length = 2 * area
    final len = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (len == 0) continue;
    for (final v in [a, b, c]) {
      vertexNormals[v] += nx;
      vertexNormals[v + 1] += ny;
      vertexNormals[v + 2] += nz;
    }
    final area = len / 2;
    nx /= len;
    ny /= len;
    nz /= len;
    normals[t * 3] = nx;
    normals[t * 3 + 1] = ny;
    normals[t * 3 + 2] = nz;
    final mx = (pos[a] + pos[b] + pos[c]) / 3, my = (pos[a + 1] + pos[b + 1] + pos[c + 1]) / 3, mz = (pos[a + 2] + pos[b + 2] + pos[c + 2]) / 3;
    outward += area * (nx * mx + ny * my + nz * mz);
  }
  final flip = outward < 0 ? -1.0 : 1.0;
  if (flip < 0) {
    for (var i = 0; i < normals.length; i++) {
      normals[i] = -normals[i];
    }
  }
  for (var v = 0; v < vertexNormals.length; v += 3) {
    final x = vertexNormals[v], y = vertexNormals[v + 1], z = vertexNormals[v + 2];
    final len = math.sqrt(x * x + y * y + z * z);
    if (len == 0) continue;
    vertexNormals[v] = flip * x / len;
    vertexNormals[v + 1] = flip * y / len;
    vertexNormals[v + 2] = flip * z / len;
  }
  return (normals, vertexNormals);
}
