import 'dart:io';
import 'dart:typed_data';

import 'package:azo_clinic/services/stl/prepared_mesh.dart';
import 'package:azo_clinic/services/stl/stl_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stl_test_helpers.dart';

void main() {
  group('parseStl', () {
    test('reads a binary STL (normals are ignored)', () {
      final mesh = parseStl(binaryStl(cubeTriangles()));
      expect(mesh.triangleCount, 12);
      expect(mesh.triangles.length, 108);
      // First triangle of the bottom face: (0,0,0) (0,1,0) (1,1,0)
      expect(mesh.triangles.sublist(0, 9), [0, 0, 0, 0, 1, 0, 1, 1, 0]);
    });

    test('a binary file whose header starts with "solid" is still binary', () {
      final mesh = parseStl(binaryStl(cubeTriangles(), header: 'solid exported by some CAD tool'));
      expect(mesh.triangleCount, 12);
    });

    test('reads an ASCII STL', () {
      final mesh = parseStl(asciiStl(cubeTriangles()));
      expect(mesh.triangleCount, 12);
      expect(mesh.triangles.sublist(0, 9), [0, 0, 0, 0, 1, 0, 1, 1, 0]);
    });

    test('ASCII and binary versions of the same model give the same triangles', () {
      final a = parseStl(asciiStl(cubeTriangles(size: 2.5)));
      final b = parseStl(binaryStl(cubeTriangles(size: 2.5)));
      expect(a.triangles, b.triangles);
    });

    test('triangles with NaN or infinite coordinates are dropped, the rest kept', () {
      final tris = cubeTriangles();
      tris[3][4] = double.nan;
      tris[7][0] = double.infinity;
      final mesh = parseStl(binaryStl(tris));
      expect(mesh.triangleCount, 10);
    });

    test('rejects garbage, empty and truncated files with a clear error', () {
      expect(() => parseStl(Uint8List(0)), throwsA(isA<StlFormatException>()));
      expect(() => parseStl(Uint8List.fromList(List.filled(200, 7))), throwsA(isA<StlFormatException>()));
      final good = binaryStl(cubeTriangles());
      // Cut in the middle of the triangle data: the declared count no longer fits.
      expect(() => parseStl(Uint8List.sublistView(good, 0, 84 + 50 * 5 + 10)), throwsA(isA<StlFormatException>()));
    });

    test('an ASCII file with a wrong vertex count is rejected', () {
      final text = String.fromCharCodes(asciiStl(cubeTriangles())).replaceFirst(RegExp(r'vertex [^\n]*\n'), '');
      expect(() => parseStl(Uint8List.fromList(text.codeUnits)), throwsA(isA<StlFormatException>()));
    });

    test('the bundled sample tooth (synthetic, 3456 triangles) parses', () {
      final bytes = File('test/fixtures/sample_tooth.stl').readAsBytesSync();
      final mesh = parseStl(bytes);
      expect(mesh.triangleCount, 3456);
    });
  });

  group('prepareMesh', () {
    test('welds the cube to 8 shared vertices and normalises it to fit a radius-1 box', () {
      final m = prepareMesh(parseStl(binaryStl(cubeTriangles(size: 10))));
      expect(m.vertexCount, 8);
      expect(m.triangleCount, 12);
      expect(m.extent, [10, 10, 10]);
      for (final v in m.positions) {
        expect(v.abs(), lessThanOrEqualTo(1.0001));
      }
    });

    test('normals point outwards, also when the file winds the triangles the other way', () {
      for (final inverted in [false, true]) {
        final m = prepareMesh(parseStl(binaryStl(cubeTriangles(inverted: inverted))));
        for (var t = 0; t < m.triangleCount; t++) {
          final a = m.indices[t * 3] * 3, b = m.indices[t * 3 + 1] * 3, c = m.indices[t * 3 + 2] * 3;
          final mx = (m.positions[a] + m.positions[b] + m.positions[c]) / 3;
          final my = (m.positions[a + 1] + m.positions[b + 1] + m.positions[c + 1]) / 3;
          final mz = (m.positions[a + 2] + m.positions[b + 2] + m.positions[c + 2]) / 3;
          final dot = m.normals[t * 3] * mx + m.normals[t * 3 + 1] * my + m.normals[t * 3 + 2] * mz;
          expect(dot, greaterThan(0), reason: 'inverted=$inverted triangle $t');
        }
      }
    });

    test('degenerate (zero-area) triangles are removed', () {
      final tris = cubeTriangles();
      tris.add([0, 0, 0, 0, 0, 0, 1, 1, 1]); // two identical corners
      final m = prepareMesh(parseStl(binaryStl(tris)));
      expect(m.triangleCount, 12);
    });

    test('a model with no size is rejected', () {
      expect(() => prepareMesh(parseStl(binaryStl([List.filled(9, 3.0)]))), throwsA(isA<StlFormatException>()));
    });

    test('a large mesh is simplified to roughly the requested size and keeps its overall shape', () {
      final bytes = File('test/fixtures/sample_tooth.stl').readAsBytesSync();
      final full = prepareMesh(parseStl(bytes), maxTriangles: 1000000);
      final small = prepareMesh(parseStl(bytes), maxTriangles: 800);
      expect(full.isSimplified, isFalse);
      expect(small.isSimplified, isTrue);
      expect(small.triangleCount, lessThanOrEqualTo(800));
      expect(small.triangleCount, greaterThan(100), reason: 'simplification must not wipe the model out');
      expect(small.originalTriangleCount, 3456);
      // Overall size is preserved (the extent reports the ORIGINAL file, so compare the normalised span).
      double span(PreparedMesh m, int axis) {
        var lo = double.infinity, hi = -double.infinity;
        for (var i = axis; i < m.positions.length; i += 3) {
          lo = lo < m.positions[i] ? lo : m.positions[i];
          hi = hi > m.positions[i] ? hi : m.positions[i];
        }
        return hi - lo;
      }

      final biggestFull = [0, 1, 2].map((a) => span(full, a)).reduce((a, b) => a > b ? a : b);
      final biggestSmall = [0, 1, 2].map((a) => span(small, a)).reduce((a, b) => a > b ? a : b);
      expect(biggestSmall, closeTo(biggestFull, 0.15));
    });

    test('prepareStlBytes does the same work on a background isolate', () async {
      final model = await prepareStlBytes(binaryStl(cubeTriangles(size: 4)));
      expect(model.full.triangleCount, 12);
      expect(model.full.extent, [4, 4, 4]);
      expect(identical(model.preview, model.full), isTrue, reason: 'a small model has a single level of detail');
    });

    test('vertex normals are unit length and point outwards, for either winding', () {
      for (final inverted in [false, true]) {
        final m = prepareMesh(parseStl(binaryStl(cubeTriangles(inverted: inverted))));
        for (var v = 0; v < m.vertexCount; v++) {
          final nx = m.vertexNormals[v * 3], ny = m.vertexNormals[v * 3 + 1], nz = m.vertexNormals[v * 3 + 2];
          expect(nx * nx + ny * ny + nz * nz, closeTo(1, 1e-4));
          final outward = nx * m.positions[v * 3] + ny * m.positions[v * 3 + 1] + nz * m.positions[v * 3 + 2];
          expect(outward, greaterThan(0), reason: 'inverted=$inverted vertex $v');
        }
      }
    });

    test('an indexed draw call can address every vertex: the vertex count never exceeds the 16-bit limit', () {
      final bytes = File('test/fixtures/sample_tooth.stl').readAsBytesSync();
      final m = prepareMesh(parseStl(bytes), maxTriangles: 1000000);
      expect(m.vertexCount, lessThanOrEqualTo(kMaxIndexedVertices));
      expect(m.indices.reduce((a, b) => a > b ? a : b), lessThan(m.vertexCount));
    });
  });

  group('prepareModel (levels of detail)', () {
    test('a model bigger than the preview size gets a lighter preview and keeps the full mesh', () {
      final bytes = File('test/fixtures/sample_tooth.stl').readAsBytesSync();
      final model = prepareModel(parseStl(bytes), maxTriangles: 100000, previewTriangles: 600);
      expect(identical(model.preview, model.full), isFalse);
      expect(model.preview.triangleCount, lessThanOrEqualTo(600));
      expect(model.full.triangleCount, greaterThan(model.preview.triangleCount * 3));
      expect(model.full.isSimplified, isFalse);
      expect(model.preview.isSimplified, isTrue);
    });

    test('a small model has one level of detail', () {
      final model = prepareModel(parseStl(binaryStl(cubeTriangles())));
      expect(identical(model.preview, model.full), isTrue);
    });
  });
}
