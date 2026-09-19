import 'dart:typed_data';

/// Unit cube as 12 triangles (2 per face), counter-clockwise seen from OUTSIDE unless [inverted].
List<List<double>> cubeTriangles({bool inverted = false, double size = 1}) {
  final v = <List<double>>[
    [0, 0, 0], [1, 0, 0], [1, 1, 0], [0, 1, 0], // bottom z=0
    [0, 0, 1], [1, 0, 1], [1, 1, 1], [0, 1, 1], // top z=1
  ];
  // Faces as quads (a,b,c,d) counter-clockwise from outside.
  const quads = [
    [0, 3, 2, 1], // bottom (normal -z)
    [4, 5, 6, 7], // top (+z)
    [0, 1, 5, 4], // front (-y)
    [2, 3, 7, 6], // back (+y)
    [1, 2, 6, 5], // right (+x)
    [3, 0, 4, 7], // left (-x)
  ];
  final out = <List<double>>[];
  for (final q in quads) {
    final a = v[q[0]], b = v[q[1]], c = v[q[2]], d = v[q[3]];
    final t1 = inverted ? [a, c, b] : [a, b, c];
    final t2 = inverted ? [a, d, c] : [a, c, d];
    for (final t in [t1, t2]) {
      out.add([for (final p in t) ...p.map((e) => e * size)]);
    }
  }
  return out;
}

/// Binary STL bytes for [triangles] (9 doubles each). Normals are written as zeros on purpose: many
/// exporters do that, and the app must not rely on them.
Uint8List binaryStl(List<List<double>> triangles, {String header = 'binary test'}) {
  final bytes = ByteData(84 + triangles.length * 50);
  for (var i = 0; i < header.length && i < 80; i++) {
    bytes.setUint8(i, header.codeUnitAt(i));
  }
  bytes.setUint32(80, triangles.length, Endian.little);
  var o = 84;
  for (final t in triangles) {
    o += 12; // normal left as zeros
    for (final x in t) {
      bytes.setFloat32(o, x, Endian.little);
      o += 4;
    }
    o += 2;
  }
  return bytes.buffer.asUint8List();
}

Uint8List asciiStl(List<List<double>> triangles, {String name = 'ascii test'}) {
  final b = StringBuffer('solid $name\n');
  for (final t in triangles) {
    b.writeln('  facet normal 0 0 0\n    outer loop');
    for (var k = 0; k < 9; k += 3) {
      b.writeln('      vertex ${t[k]} ${t[k + 1]} ${t[k + 2]}');
    }
    b.writeln('    endloop\n  endfacet');
  }
  b.writeln('endsolid $name');
  return Uint8List.fromList(b.toString().codeUnits);
}
