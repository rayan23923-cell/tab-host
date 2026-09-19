import 'dart:convert';
import 'dart:typed_data';

/// Raised when a file is not a usable STL.
class StlFormatException implements Exception {
  const StlFormatException(this.message);
  final String message;
  @override
  String toString() => 'StlFormatException: $message';
}

/// A triangle soup: [triangles] holds 9 floats per triangle (x,y,z of each of its 3 vertices).
/// STL stores every triangle with its own copy of each vertex, so nothing is shared yet.
class StlMesh {
  StlMesh(this.triangles) : assert(triangles.length % 9 == 0);

  final Float32List triangles;

  int get triangleCount => triangles.length ~/ 9;
}

/// Parses a binary or ASCII STL.
///
/// Binary layout: 80-byte header, u32 triangle count, then 50 bytes per triangle (normal, 3 vertices,
/// u16 attribute). Many binary files start their header with the word "solid", so the format is decided
/// by whether the size matches the declared count, not by that word. Triangles containing NaN/infinite
/// coordinates are dropped. The normals stored in the file are ignored: they are recomputed from the
/// vertices, because exporters often write zeros or garbage there.
StlMesh parseStl(Uint8List bytes) {
  if (bytes.length < 15) throw const StlFormatException('File is too small to be an STL');

  if (bytes.length >= 84) {
    final declared = ByteData.sublistView(bytes).getUint32(80, Endian.little);
    if (declared > 0 && 84 + declared * 50 <= bytes.length && _looksBinary(bytes, declared)) {
      return _parseBinary(bytes, declared);
    }
  }
  if (_startsWithSolid(bytes)) return _parseAscii(bytes);
  throw const StlFormatException('Not a valid STL file (neither binary nor ASCII)');
}

/// A file whose size fits the declared triangle count exactly is binary. When there are extra trailing
/// bytes it is only accepted as binary if it does not read as ASCII text, so a text file whose bytes 80-83
/// happen to form a small number is not misread.
bool _looksBinary(Uint8List bytes, int declared) {
  if (84 + declared * 50 == bytes.length) return true;
  return !_startsWithSolid(bytes) || !_containsFacet(bytes);
}

bool _startsWithSolid(Uint8List b) {
  var i = 0;
  while (i < b.length && i < 64 && (b[i] == 0x20 || b[i] == 0x09 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0xEF || b[i] == 0xBB || b[i] == 0xBF)) {
    i++;
  }
  if (i + 5 > b.length) return false;
  return (b[i] | 0x20) == 0x73 && (b[i + 1] | 0x20) == 0x6F && (b[i + 2] | 0x20) == 0x6C && (b[i + 3] | 0x20) == 0x69 && (b[i + 4] | 0x20) == 0x64;
}

bool _containsFacet(Uint8List b) {
  final limit = b.length < 4096 ? b.length : 4096;
  for (var i = 0; i + 5 < limit; i++) {
    if ((b[i] | 0x20) == 0x66 && (b[i + 1] | 0x20) == 0x61 && (b[i + 2] | 0x20) == 0x63 && (b[i + 3] | 0x20) == 0x65 && (b[i + 4] | 0x20) == 0x74) {
      return true;
    }
  }
  return false;
}

StlMesh _parseBinary(Uint8List bytes, int count) {
  final data = ByteData.sublistView(bytes);
  final out = Float32List(count * 9);
  var written = 0;
  for (var t = 0; t < count; t++) {
    final base = 84 + t * 50 + 12; // skip the stored normal
    var ok = true;
    for (var k = 0; k < 9; k++) {
      final v = data.getFloat32(base + k * 4, Endian.little);
      if (!v.isFinite) {
        ok = false;
        break;
      }
      out[written + k] = v;
    }
    if (ok) written += 9;
  }
  if (written == 0) throw const StlFormatException('The STL contains no valid triangles');
  return StlMesh(written == out.length ? out : Float32List.sublistView(out, 0, written));
}

StlMesh _parseAscii(Uint8List bytes) {
  final text = latin1.decode(bytes, allowInvalid: true);
  final out = <double>[];
  var pos = 0;
  while (true) {
    pos = text.indexOf('vertex', pos);
    if (pos < 0) break;
    pos += 6;
    for (var k = 0; k < 3; k++) {
      pos = _skipSpace(text, pos);
      final end = _tokenEnd(text, pos);
      final v = double.tryParse(text.substring(pos, end));
      if (v == null) throw StlFormatException('Bad number near offset $pos');
      out.add(v);
      pos = end;
    }
  }
  if (out.length < 9 || out.length % 9 != 0) {
    throw StlFormatException('ASCII STL has ${out.length ~/ 3} vertices, which is not a whole number of triangles');
  }
  final triangles = Float32List(out.length);
  var written = 0;
  for (var t = 0; t < out.length; t += 9) {
    var ok = true;
    for (var k = 0; k < 9; k++) {
      if (!out[t + k].isFinite) {
        ok = false;
        break;
      }
    }
    if (!ok) continue;
    for (var k = 0; k < 9; k++) {
      triangles[written + k] = out[t + k];
    }
    written += 9;
  }
  if (written == 0) throw const StlFormatException('The STL contains no valid triangles');
  return StlMesh(Float32List.sublistView(triangles, 0, written));
}

int _skipSpace(String s, int i) {
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      i++;
    } else {
      break;
    }
  }
  return i;
}

int _tokenEnd(String s, int i) {
  var j = i;
  while (j < s.length) {
    final c = s.codeUnitAt(j);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) break;
    j++;
  }
  return j;
}
