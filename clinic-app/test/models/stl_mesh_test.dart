import 'dart:convert';
import 'dart:typed_data';

import 'package:azo_clinic/models/stl_mesh.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds a minimal binary STL: an 80-byte header, a uint32 triangle count, then one 50-byte
/// facet record per triangle (normal + 3 vertices as float32, plus a 2-byte attribute count).
Uint8List _buildBinaryStl(List<List<double>> triangles, {List<double>? normal}) {
  final bytes = ByteData(80 + 4 + triangles.length * 50);
  bytes.setUint32(80, triangles.length, Endian.little);
  var offset = 84;
  for (final tri in triangles) {
    final n = normal ?? const [0.0, 0.0, 0.0];
    for (final v in n) {
      bytes.setFloat32(offset, v, Endian.little);
      offset += 4;
    }
    for (var i = 0; i < 9; i++) {
      bytes.setFloat32(offset, tri[i], Endian.little);
      offset += 4;
    }
    bytes.setUint16(offset, 0, Endian.little);
    offset += 2;
  }
  return bytes.buffer.asUint8List();
}

void main() {
  // A right triangle in the XY plane: (0,0,0), (1,0,0), (0,1,0) — its geometric normal (via
  // (b-a) x (c-a)) is +Z, used to check normal recomputation independent of what the file stores.
  const triangle = [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0];

  group('binary STL', () {
    test('parses vertices and a stored normal', () {
      final bytes = _buildBinaryStl([triangle], normal: [0, 0, 1]);
      final mesh = StlMesh.parse(bytes);

      expect(mesh.triangles, hasLength(1));
      final t = mesh.triangles.single;
      expect(t.a.x, 0);
      expect(t.b.x, 1);
      expect(t.c.y, 1);
      expect(t.normal.z, closeTo(1, 1e-6));
    });

    test('recomputes the normal when the file stores a degenerate one', () {
      final bytes = _buildBinaryStl([triangle], normal: [0, 0, 0]);
      final mesh = StlMesh.parse(bytes);

      final n = mesh.triangles.single.normal;
      expect(n.x, closeTo(0, 1e-6));
      expect(n.y, closeTo(0, 1e-6));
      expect(n.z, closeTo(1, 1e-6));
    });

    test('handles multiple triangles and an empty mesh', () {
      final bytes = _buildBinaryStl([triangle, triangle], normal: [0, 0, 1]);
      expect(StlMesh.parse(bytes).triangles, hasLength(2));

      final empty = StlMesh.parse(_buildBinaryStl([]));
      expect(empty.triangles, isEmpty);
      expect(empty.center.x, 0);
      expect(empty.boundingRadius, 1); // never zero, so a viewer's divide-by-radius stays finite
    });
  });

  group('ASCII STL', () {
    const asciiStl = '''
solid test
  facet normal 0 0 1
    outer loop
      vertex 0 0 0
      vertex 1 0 0
      vertex 0 1 0
    endloop
  endfacet
endsolid test
''';

    test('parses vertices and a stored normal', () {
      final mesh = StlMesh.parse(Uint8List.fromList(utf8.encode(asciiStl)));

      expect(mesh.triangles, hasLength(1));
      final t = mesh.triangles.single;
      expect(t.a.x, 0);
      expect(t.b.x, 1);
      expect(t.c.y, 1);
      expect(t.normal.z, closeTo(1, 1e-6));
    });

    test('recomputes the normal when facet normal is degenerate', () {
      const stl = '''
solid test
  facet normal 0 0 0
    outer loop
      vertex 0 0 0
      vertex 1 0 0
      vertex 0 1 0
    endloop
  endfacet
endsolid test
''';
      final mesh = StlMesh.parse(Uint8List.fromList(utf8.encode(stl)));
      expect(mesh.triangles.single.normal.z, closeTo(1, 1e-6));
    });

    test('throws on a file with no triangles', () {
      const stl = 'solid empty\nendsolid empty\n';
      expect(() => StlMesh.parse(Uint8List.fromList(utf8.encode(stl))), throwsFormatException);
    });
  });

  test('bounding box and center reflect the mesh extent', () {
    final bytes = _buildBinaryStl([
      [0, 0, 0, 2, 0, 0, 0, 2, 0],
    ], normal: [0, 0, 1]);
    final mesh = StlMesh.parse(bytes);

    expect(mesh.min.x, 0);
    expect(mesh.max.x, 2);
    expect(mesh.center.x, 1);
    expect(mesh.center.y, 1);
    expect(mesh.boundingRadius, greaterThan(0));
  });
}
