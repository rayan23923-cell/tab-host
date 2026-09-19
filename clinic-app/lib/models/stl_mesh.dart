import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Minimal 3D vector — this file avoids `package:vector_math` on purpose (it isn't a direct
/// dependency of this app; see the pre-existing `depend_on_referenced_packages` lint on
/// `dicom_viewer_widget.dart`'s own use of it) and only needs a handful of operations anyway.
class Vec3 {
  const Vec3(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;

  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) => Vec3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );

  double get length => math.sqrt(x * x + y * y + z * z);

  Vec3 get normalized {
    final l = length;
    return l < 1e-12 ? this : Vec3(x / l, y / l, z / l);
  }
}

class StlTriangle {
  const StlTriangle(this.a, this.b, this.c, this.normal);
  final Vec3 a;
  final Vec3 b;
  final Vec3 c;
  final Vec3 normal;
}

/// A parsed STL mesh (binary or ASCII) plus its bounding box, so a viewer can center and scale it
/// to fit without needing its own separate pass over every vertex.
class StlMesh {
  StlMesh(this.triangles) {
    if (triangles.isEmpty) {
      min = const Vec3(0, 0, 0);
      max = const Vec3(0, 0, 0);
      return;
    }
    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;
    for (final t in triangles) {
      for (final v in [t.a, t.b, t.c]) {
        if (v.x < minX) minX = v.x;
        if (v.y < minY) minY = v.y;
        if (v.z < minZ) minZ = v.z;
        if (v.x > maxX) maxX = v.x;
        if (v.y > maxY) maxY = v.y;
        if (v.z > maxZ) maxZ = v.z;
      }
    }
    min = Vec3(minX, minY, minZ);
    max = Vec3(maxX, maxY, maxZ);
  }

  final List<StlTriangle> triangles;
  late final Vec3 min;
  late final Vec3 max;

  Vec3 get center => (min + max) * 0.5;

  /// Half the bounding box's diagonal — a scale-independent "radius" a viewer can divide by to
  /// fit this mesh, whatever units or size it was exported at, into a unit sphere.
  double get boundingRadius {
    final size = max - min;
    final r = size.length / 2;
    return r < 1e-12 ? 1 : r;
  }

  /// Parses either STL flavor. Binary is detected by its length matching exactly what its own
  /// declared triangle count implies (the standard heuristic — an ASCII file's arbitrary
  /// formatting/whitespace never lines up with that by chance), falling back to ASCII otherwise;
  /// a binary file's 80-byte header is free-form text and can itself start with "solid", so
  /// checking for that prefix first (as some parsers do) misidentifies real binary STL files.
  static StlMesh parse(Uint8List bytes) {
    if (_looksBinary(bytes)) return _parseBinary(bytes);
    return _parseAscii(bytes);
  }

  static bool _looksBinary(Uint8List bytes) {
    if (bytes.length < 84) return false;
    final triCount = ByteData.sublistView(bytes, 80, 84).getUint32(0, Endian.little);
    return bytes.length == 84 + triCount * 50;
  }

  static StlMesh _parseBinary(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final triCount = data.getUint32(80, Endian.little);
    final triangles = <StlTriangle>[];
    var offset = 84;
    for (var i = 0; i < triCount; i++) {
      Vec3 readVec3(int base) => Vec3(
            data.getFloat32(base, Endian.little),
            data.getFloat32(base + 4, Endian.little),
            data.getFloat32(base + 8, Endian.little),
          );
      final fileNormal = readVec3(offset);
      final a = readVec3(offset + 12);
      final b = readVec3(offset + 24);
      final c = readVec3(offset + 36);
      triangles.add(StlTriangle(a, b, c, _resolveNormal(fileNormal, a, b, c)));
      offset += 50;
    }
    return StlMesh(triangles);
  }

  static StlMesh _parseAscii(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final tokens = text.split(RegExp(r'\s+'));
    final triangles = <StlTriangle>[];
    final verts = <Vec3>[];
    Vec3? fileNormal;

    double parseNum(String s) => double.tryParse(s) ?? 0;

    for (var i = 0; i < tokens.length; i++) {
      final tok = tokens[i];
      if (tok == 'normal' && i + 3 < tokens.length) {
        fileNormal = Vec3(parseNum(tokens[i + 1]), parseNum(tokens[i + 2]), parseNum(tokens[i + 3]));
      } else if (tok == 'vertex' && i + 3 < tokens.length) {
        verts.add(Vec3(parseNum(tokens[i + 1]), parseNum(tokens[i + 2]), parseNum(tokens[i + 3])));
        if (verts.length == 3) {
          final a = verts[0], b = verts[1], c = verts[2];
          triangles.add(StlTriangle(a, b, c, _resolveNormal(fileNormal ?? const Vec3(0, 0, 0), a, b, c)));
          verts.clear();
          fileNormal = null;
        }
      }
    }
    if (triangles.isEmpty) {
      throw const FormatException('No triangles found — not a valid STL file');
    }
    return StlMesh(triangles);
  }

  /// Some exporters write a zero (or otherwise degenerate) facet normal and expect the reader to
  /// derive it from vertex winding instead — recompute whenever the stored one is unusable.
  static Vec3 _resolveNormal(Vec3 fileNormal, Vec3 a, Vec3 b, Vec3 c) {
    if (fileNormal.length > 1e-6) return fileNormal.normalized;
    return (b - a).cross(c - a).normalized;
  }
}
