import 'package:flutter_test/flutter_test.dart';
import 'package:azo_clinic/services/pharmacy_scan_parser.dart';

void main() {
  group('GS1 DataMatrix', () {
    test('raw element string with GS separators', () {
      final scan = PharmacyScanParser.parse('010629110019123717270531' '10AB12\u001d21XYZ9');
      expect(scan.gtin, '06291100191237');
      expect(scan.expiryDate, DateTime(2027, 5, 31));
      expect(scan.batchNumber, 'AB12');
      expect(scan.serialNumber, 'XYZ9');
      expect(scan.lookupCodes, contains('6291100191237'));
    });

    test('symbology prefix and day 00 means end of month', () {
      final scan = PharmacyScanParser.parse(']d2010629110019123717280200' '10L-7');
      expect(scan.expiryDate, DateTime(2028, 2, 29));
      expect(scan.batchNumber, 'L-7');
    });

    test('human readable brackets', () {
      final scan = PharmacyScanParser.parse('(01)06291100191237(17)261130(10)B55');
      expect(scan.gtin, '06291100191237');
      expect(scan.expiryDate, DateTime(2026, 11, 30));
      expect(scan.batchNumber, 'B55');
    });
  });

  test('plain EAN-13 is used as is', () {
    final scan = PharmacyScanParser.parse('6221234500017');
    expect(scan.isGs1, isFalse);
    expect(scan.code, '6221234500017');
    expect(scan.lookupCodes, containsAll(['6221234500017', '06221234500017']));
  });

  group('expiry in printed text', () {
    test('labelled month/year', () {
      expect(PharmacyScanParser.findExpiryInText('MFG 01/2025\nEXP 05/2027'), DateTime(2027, 5, 31));
    });
    test('labelled full date', () {
      expect(PharmacyScanParser.findExpiryInText('Exp. Date: 15.08.2026'), DateTime(2026, 8, 15));
    });
    test('year first', () {
      expect(PharmacyScanParser.findExpiryInText('EXP: 2027-03'), DateTime(2027, 3, 31));
    });
    test('no label picks the later date', () {
      expect(PharmacyScanParser.findExpiryInText('03/2025 03/2028'), DateTime(2028, 3, 31));
    });
    test('nothing usable', () {
      expect(PharmacyScanParser.findExpiryInText('Batch 12345'), isNull);
    });
  });
}
