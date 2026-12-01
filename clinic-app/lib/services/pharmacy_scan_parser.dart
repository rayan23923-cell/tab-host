/// Reads what a pharmacy camera scan contains.
///
/// Most medicine boxes carry either a plain retail barcode (EAN-13 / UPC) or a GS1 DataMatrix,
/// the small square code that also holds the expiry date and batch number. A DataMatrix lets the
/// receiving screen fill in expiry and batch without typing.
class PharmacyScan {
  /// What to look the drug up by: the GTIN from a GS1 code, otherwise the raw barcode.
  final String code;
  final String raw;
  final String? gtin;
  final DateTime? expiryDate;
  final String? batchNumber;
  final String? serialNumber;

  const PharmacyScan({
    required this.code,
    required this.raw,
    this.gtin,
    this.expiryDate,
    this.batchNumber,
    this.serialNumber,
  });

  bool get isGs1 => gtin != null;

  /// Codes to try when looking a drug up: a 14-digit GTIN is also tried as its 13-digit EAN.
  List<String> get lookupCodes {
    final codes = <String>{code, raw};
    final g = gtin;
    if (g != null && g.length == 14 && g.startsWith('0')) codes.add(g.substring(1));
    if (code.length == 13) codes.add('0$code');
    return codes.where((c) => c.isNotEmpty).toList();
  }
}

class PharmacyScanParser {
  static const _gs = '\u001d';

  /// Fixed-length GS1 application identifiers we may meet on medicine packs (length of data).
  static const Map<String, int> _fixed = {
    '00': 18, '01': 14, '02': 14, '11': 6, '12': 6, '13': 6, '15': 6, '16': 6, '17': 6, '20': 2,
  };

  static PharmacyScan parse(String rawInput) {
    var raw = rawInput.trim();
    // Symbology identifiers some scanners prepend, e.g. "]d2" for GS1 DataMatrix, "]C1" GS1-128.
    if (raw.startsWith(']') && raw.length > 3) raw = raw.substring(3);

    final fields = raw.contains('(') ? _parseBracketed(raw) : _parseElementString(raw);
    final gtin = fields['01'];
    if (gtin == null) {
      return PharmacyScan(code: rawInput.trim(), raw: rawInput.trim());
    }
    return PharmacyScan(
      code: gtin,
      raw: rawInput.trim(),
      gtin: gtin,
      expiryDate: _gs1Date(fields['17']),
      batchNumber: fields['10'],
      serialNumber: fields['21'],
    );
  }

  /// "(01)06291100191237(17)270531(10)AB12"
  static Map<String, String> _parseBracketed(String s) {
    final out = <String, String>{};
    final re = RegExp(r'\((\d{2,4})\)([^(]*)');
    for (final m in re.allMatches(s)) {
      out[m.group(1)!] = m.group(2)!.replaceAll(_gs, '').trim();
    }
    return out;
  }

  /// "0106291100191237172705311" + "0AB12<GS>21XYZ" — the raw form inside a DataMatrix.
  static Map<String, String> _parseElementString(String s) {
    final out = <String, String>{};
    if (!s.startsWith('01') || s.length < 16) return out;
    var i = 0;
    var guard = 0;
    while (i < s.length && guard++ < 20) {
      if (s[i] == _gs) {
        i++;
        continue;
      }
      if (i + 2 > s.length) break;
      final ai2 = s.substring(i, i + 2);
      if (_fixed.containsKey(ai2)) {
        final len = _fixed[ai2]!;
        if (i + 2 + len > s.length) break;
        out[ai2] = s.substring(i + 2, i + 2 + len);
        i += 2 + len;
        continue;
      }
      // Variable-length fields end at a GS separator or the end of the data.
      String ai;
      if (ai2 == '10' || ai2 == '21' || ai2 == '22' || ai2 == '30' || ai2 == '37') {
        ai = ai2;
      } else if (i + 3 <= s.length && const ['240', '241', '250', '251', '400', '710', '711', '712', '713', '714'].contains(s.substring(i, i + 3))) {
        ai = s.substring(i, i + 3);
      } else {
        break; // Unknown identifier: stop rather than guess.
      }
      final start = i + ai.length;
      var end = s.indexOf(_gs, start);
      if (end == -1) end = s.length;
      out[ai] = s.substring(start, end);
      i = end;
    }
    return out;
  }

  /// GS1 dates are YYMMDD; day "00" means the last day of that month.
  static DateTime? _gs1Date(String? v) {
    if (v == null || v.length != 6) return null;
    final yy = int.tryParse(v.substring(0, 2));
    final mm = int.tryParse(v.substring(2, 4));
    final dd = int.tryParse(v.substring(4, 6));
    if (yy == null || mm == null || dd == null || mm < 1 || mm > 12) return null;
    final year = 2000 + yy;
    if (dd == 0) return DateTime(year, mm + 1, 0);
    return DateTime(year, mm, dd);
  }

  /// Finds an expiry date in text read off a box by the camera, e.g. "EXP 05/2027",
  /// "Exp. Date: 2027-05", "EXP: 31.05.27", "انتهاء 05-2027". Prefers a date next to an
  /// expiry label over a manufacturing date.
  static DateTime? findExpiryInText(String text) {
    final upper = text.toUpperCase().replaceAll('\n', ' ');
    final labelled = RegExp('(EXP(IRY)?\\.?\\s*(DATE)?|USE\\s*BY|BEST\\s*BEFORE|انتهاء|الانتهاء|صالح\\s*لغاية)\\s*[:.]?\\s*($_dateToken)');
    final m = labelled.firstMatch(upper);
    if (m != null) {
      final d = _parseLooseDate(m.group(4)!);
      if (d != null) return d;
    }
    // No label: take the latest plausible date on the box (the manufacturing date comes first).
    final any = RegExp('(?<![0-9])($_dateToken)(?![0-9])');
    DateTime? best;
    for (final match in any.allMatches(upper)) {
      final d = _parseLooseDate(match.group(1)!);
      if (d != null && (best == null || d.isAfter(best))) best = d;
    }
    return best;
  }

  /// Longest forms first so "05/2027" isn't read as "05/20".
  static const _dateToken =
      r'[0-9]{1,2}[\s./-][0-9]{1,2}[\s./-][0-9]{4}|[0-9]{4}[\s./-][0-9]{1,2}[\s./-][0-9]{1,2}|[0-9]{1,2}[./-][0-9]{1,2}[./-][0-9]{2}(?![0-9])|[0-9]{4}[\s./-][0-9]{1,2}|[0-9]{1,2}[\s./-][0-9]{4}|[0-9]{1,2}[./-][0-9]{2}(?![0-9])';

  static DateTime? _parseLooseDate(String s) {
    final parts = s.split(RegExp(r'[\s./-]+')).where((p) => p.isNotEmpty).map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return null;
    final p = parts.cast<int>();
    int? y, mo, d;
    if (p.length == 2) {
      // MM/YYYY, YYYY-MM, MM/YY
      if (p[0] > 999) {
        y = p[0];
        mo = p[1];
      } else {
        mo = p[0];
        y = p[1] < 100 ? 2000 + p[1] : p[1];
      }
    } else if (p.length == 3) {
      if (p[0] > 999) {
        y = p[0];
        mo = p[1];
        d = p[2];
      } else {
        d = p[0];
        mo = p[1];
        y = p[2] < 100 ? 2000 + p[2] : p[2];
      }
    } else {
      return null;
    }
    if (mo < 1 || mo > 12 || y < 2000 || y > 2100) return null;
    if (d == null) return DateTime(y, mo + 1, 0); // month only: last day of that month
    if (d < 1 || d > 31) return null;
    return DateTime(y, mo, d);
  }
}
