import 'package:flutter_test/flutter_test.dart';
import 'package:characters/characters.dart';
import 'package:azo_clinic/utils/pdf_utils.dart';
import 'package:azo_clinic/utils/arabic_helper.dart';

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
      
      // First character of the Arabic part (which is the first segment) should be 0xFE8E (Final ALEF) if reversed
      expect(result.codeUnits.first, 0xFE8E);
      expect(result.contains("Hello"), isTrue);
    });

    test('Emojis should stay intact during reshaping', () {
      final input = "مرحبا 😀";
      final result = PdfUtils.reshape(input, reverse: true);
      expect(result.contains("😀"), isTrue);
    });
  });
}
