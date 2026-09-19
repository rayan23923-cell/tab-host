import 'dart:typed_data';

import 'package:anesok_cam/protocol/jpeg_assembler.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List jpeg(List<int> body) => Uint8List.fromList([0xFF, 0xD8, ...body, 0xFF, 0xD9]);

void main() {
  test('returns a frame that arrives in one chunk', () {
    final f = jpeg([1, 2, 3]);
    expect(JpegAssembler().feed(f), [f]);
  });

  test('reassembles a frame split across chunks, including inside a marker', () {
    final f = jpeg(List.generate(50, (i) => i));
    final a = JpegAssembler();
    expect(a.feed(Uint8List.sublistView(f, 0, 1)), isEmpty); // splits FF | D8
    expect(a.feed(Uint8List.sublistView(f, 1, 30)), isEmpty);
    expect(a.feed(Uint8List.sublistView(f, 30, f.length - 1)), isEmpty); // splits FF | D9
    expect(a.feed(Uint8List.sublistView(f, f.length - 1)), [f]);
  });

  test('discards bytes before the first SOI', () {
    final f = jpeg([9, 9]);
    expect(JpegAssembler().feed(Uint8List.fromList([0, 1, 2, ...f])), [f]);
  });

  test('a new SOI mid-frame restarts it (previous frame was truncated by loss)', () {
    final good = jpeg([7, 7, 7]);
    final truncated = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3]);
    expect(JpegAssembler().feed(Uint8List.fromList([...truncated, ...good])), [good]);
  });

  test('two back-to-back frames in one chunk are both returned', () {
    final a = jpeg([1]), b = jpeg([2]);
    expect(JpegAssembler().feed(Uint8List.fromList([...a, ...b])), [a, b]);
  });

  test('a stream that never ends a frame does not grow without bound', () {
    final asm = JpegAssembler(maxFrameBytes: 100);
    asm.feed(Uint8List.fromList([0xFF, 0xD8, ...List.filled(500, 1)]));
    final f = jpeg([5]);
    expect(asm.feed(f), [f]); // recovered and still works
  });
}
