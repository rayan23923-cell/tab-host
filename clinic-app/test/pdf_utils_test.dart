import 'package:flutter_test/flutter_test.dart';
import 'package:characters/characters.dart';
import 'package:azo_clinic/utils/pdf_utils.dart';

void main() {
  group('PdfUtils Robustness Tests', () {
    test('safeSubstring should handle out of range start', () {
      expect(PdfUtils.safeSubstring("abc", 5), "");
      expect(PdfUtils.safeSubstring("abc", -1), "c");
      expect(PdfUtils.safeSubstring("abc", -10), "abc");
    });

    test('safeSubstring should handle length correctly', () {
      expect(PdfUtils.safeSubstring("abcde", 1, 2), "bc");
      expect(PdfUtils.safeSubstring("abcde", 1, 10), "bcde");
    });

    test('safeSubstring should handle surrogate pairs (Emojis)', () {
      const input = "A😀B"; 
      expect(Characters(input).length, 3); 
      expect(PdfUtils.safeSubstring(input, 1, 1), "😀");
      expect(PdfUtils.safeSubstring(input, 1, 2), "😀B");
    });

    test('safeGetEnd should work for IDs', () {
      expect(PdfUtils.safeGetEnd("1234567890", 5), "67890");
      expect(PdfUtils.safeGetEnd("123", 5), "123");
      expect(PdfUtils.safeGetEnd("AB😀", 1), "😀");
    });
  });

  group('PdfUtils.reshape Tests', () {
    test('Pure Arabic should be shaped and reversed by segments if reverse is true', () {
      final input = "مرحبا"; 
      final result = PdfUtils.reshape(input, reverse: true);
      
      // Final ALEF should be the FIRST character if reversed
      expect(result.codeUnits.first, 0xFE8E);
    });

    test('English text should stay logical', () {
      final input = "adol";
      final result = PdfUtils.reshape(input, reverse: true);
      expect(result, "adol");
    });

    test('Mixed Arabic and English', () {
      final input = "مرحبا Hello";
      final result = PdfUtils.reshape(input, reverse: true);

      // The PDF is drawn left-to-right, so a right-to-left line is built with its segments in reverse order:
      // the trailing English segment comes first and the Arabic segment (shaped and reversed inside, so that
      // its final ALEF is its first character) comes last. Visually the Arabic is on the right, as it should be.
      expect(result.startsWith(' Hello'), isTrue);
      expect(result.codeUnits[' Hello'.length], 0xFE8E);
      expect(result.contains("Hello"), isTrue);
    });

    test('Label followed by an Arabic name: right-to-left order, the label ends up to the right of the name', () {
      // Logical "Patient: محمد" reads right to left: label first (rightmost), then the name to its left. Drawn in an
      // LTR container that means the shaped name comes first and the label last.
      final result = PdfUtils.reshape("Patient: محمد", reverse: true);
      expect(result.endsWith('Patient: '), isTrue);
      expect(result.codeUnits.first, greaterThanOrEqualTo(0xFB50), reason: 'starts with a shaped Arabic presentation form');
      expect(result.length, "Patient: محمد".length);
    });

    test('Emojis should stay intact during reshaping', () {
      final input = "مرحبا 😀";
      final result = PdfUtils.reshape(input, reverse: true);
      expect(result.contains("😀"), isTrue);
    });
  });
}
