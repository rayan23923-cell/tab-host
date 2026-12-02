import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Reads the first sheet of an .xlsx file, or a .csv file, into rows of cell text.
/// Enough for importing a drug list; formulas give their saved value.
List<List<String>> readSheet(Uint8List bytes, String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.csv') || lower.endsWith('.txt')) return readCsv(utf8.decode(bytes, allowMalformed: true));
  return readXlsx(bytes);
}

List<List<String>> readXlsx(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  String? text(String name) {
    final f = zip.findFile(name);
    return f == null ? null : utf8.decode(f.content as List<int>, allowMalformed: true);
  }

  final shared = <String>[];
  final sst = text('xl/sharedStrings.xml');
  if (sst != null) {
    for (final si in XmlDocument.parse(sst).findAllElements('si')) {
      shared.add(si.findAllElements('t').map((t) => t.innerText).join());
    }
  }
  // The first sheet in workbook order.
  var sheetPath = 'xl/worksheets/sheet1.xml';
  final wb = text('xl/workbook.xml');
  final rels = text('xl/_rels/workbook.xml.rels');
  if (wb != null && rels != null) {
    final first = XmlDocument.parse(wb).findAllElements('sheet').firstOrNull;
    final rid = first?.attributes.where((a) => a.name.local == 'id').firstOrNull?.value;
    final target = XmlDocument.parse(rels).findAllElements('Relationship').where((r) => r.getAttribute('Id') == rid).firstOrNull?.getAttribute('Target');
    if (target != null) sheetPath = target.startsWith('/') ? target.substring(1) : 'xl/$target';
  }
  final sheet = text(sheetPath);
  if (sheet == null) return const [];
  final rows = <List<String>>[];
  for (final row in XmlDocument.parse(sheet).findAllElements('row')) {
    final cells = <int, String>{};
    var next = 0;
    for (final c in row.findElements('c')) {
      final ref = c.getAttribute('r');
      final col = ref == null ? next : _columnIndex(ref);
      next = col + 1;
      final type = c.getAttribute('t');
      String value;
      if (type == 'inlineStr') {
        value = c.findAllElements('t').map((t) => t.innerText).join();
      } else {
        final v = c.findElements('v').firstOrNull?.innerText ?? '';
        if (type == 's') {
          final i = int.tryParse(v);
          value = i != null && i < shared.length ? shared[i] : '';
        } else {
          value = v;
        }
      }
      cells[col] = value.trim();
    }
    if (cells.isEmpty) continue;
    final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
  }
  return rows;
}

int _columnIndex(String ref) {
  var n = 0;
  for (final ch in ref.codeUnits) {
    if (ch < 65 || ch > 90) break;
    n = n * 26 + (ch - 64);
  }
  return n - 1;
}

/// CSV with commas or semicolons and "quoted, fields".
List<List<String>> readCsv(String data) {
  final text = data.startsWith('﻿') ? data.substring(1) : data;
  final firstLine = text.split('\n').first;
  final sep = ';'.allMatches(firstLine).length > ','.allMatches(firstLine).length ? ';' : ',';
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      row.add(cell.toString().trim());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString().trim());
      cell.clear();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString().trim());
  if (row.any((c) => c.isNotEmpty)) rows.add(row);
  return rows;
}

/// Excel stores dates as days since 1899-12-30; a sheet may also hold text dates.
DateTime? sheetDate(String v) {
  final t = v.trim();
  if (t.isEmpty) return null;
  final n = double.tryParse(t);
  if (n != null && n > 20000 && n < 80000) return DateTime(1899, 12, 30).add(Duration(days: n.floor()));
  final iso = DateTime.tryParse(t);
  if (iso != null) return iso;
  // 31/12/2027, 12/2027, 2027/12
  final parts = t.split(RegExp(r'[/\-.]')).map(int.tryParse).toList();
  if (parts.length == 3 && parts.every((p) => p != null)) {
    final a = parts[0]!, b = parts[1]!, c = parts[2]!;
    if (a > 1900) return DateTime(a, b, c);
    return DateTime(c < 100 ? 2000 + c : c, b, a);
  }
  if (parts.length == 2 && parts.every((p) => p != null)) {
    final a = parts[0]!, b = parts[1]!;
    if (a > 1900) return DateTime(a, b + 1, 0);
    return DateTime(b < 100 ? 2000 + b : b, a + 1, 0);
  }
  return null;
}
