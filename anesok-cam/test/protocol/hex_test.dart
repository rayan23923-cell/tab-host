import 'dart:typed_data';

import 'package:anesok_cam/protocol/hex.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseHex accepts spaced, packed and 0x-prefixed input', () {
    final expected = Uint8List.fromList([0x23, 0x36, 0x00, 0x99]);
    expect(parseHex('23 36 00 99'), expected);
    expect(parseHex('23360099'), expected);
    expect(parseHex('0x23,0x36,0x00,0x99'), expected);
  });

  test('parseHex rejects an odd number of digits instead of dropping a nibble', () {
    expect(() => parseHex('23 3'), throwsFormatException);
  });

  test('parseHex rejects stray characters instead of silently dropping them', () {
    expect(() => parseHex('zz'), throwsFormatException);
    expect(() => parseHex('23 3g 00'), throwsFormatException);
  });

  test('toHex truncates long payloads and reports how many bytes were cut', () {
    expect(toHex([1, 2, 3]), '01 02 03');
    expect(toHex(List.filled(10, 0xAB), max: 4), 'ab ab ab ab …(+6)');
  });
}
