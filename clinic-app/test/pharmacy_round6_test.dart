import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:azo_clinic/screens/pharmacy/import_drugs_screen.dart';
import 'package:azo_clinic/services/drug_interactions.dart';
import 'package:azo_clinic/services/sheet_reader.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _xlsx(String sheetXml, String sharedXml) {
  final a = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    a.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('xl/sharedStrings.xml', sharedXml);
  add('xl/worksheets/sheet1.xml', sheetXml);
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  test('reads an xlsx with shared strings, numbers and gaps', () {
    const shared = '<sst><si><t>الاسم</t></si><si><t>الكمية</t></si><si><t>سعر البيع</t></si><si><t>Panadol</t></si><si><r><t>Amoxi</t></r><r><t>cillin</t></r></si></sst>';
    const sheet = '<worksheet><sheetData>'
        '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>'
        '<row r="2"><c r="A2" t="s"><v>3</v></c><c r="B2"><v>12</v></c><c r="C2"><v>1500</v></c></row>'
        '<row r="3"><c r="A3" t="s"><v>4</v></c><c r="C3"><v>3000</v></c></row>'
        '</sheetData></worksheet>';
    final rows = readSheet(_xlsx(sheet, shared), 'drugs.xlsx');
    expect(rows[0], ['الاسم', 'الكمية', 'سعر البيع']);
    expect(rows[2], ['Amoxicillin', '', '3000']);
    final parsed = parseImportRows(rows);
    expect(parsed.map((r) => r.name), ['Panadol', 'Amoxicillin']);
    expect(parsed.first.quantity, 12);
    expect(parsed.last.price, 3000);
  });

  test('reads csv with quotes and maps English headers', () {
    final rows = readCsv('Name,Barcode,Qty,Cost,Price,Expiry,Units per pack\n"Brufen, 400",6291100000017,3,2000,3000,12/2027,2\n');
    final r = parseImportRows(rows).single;
    expect(r.name, 'Brufen, 400');
    expect(r.barcode, '6291100000017');
    expect(r.quantity, 6); // 3 packs of 2
    expect(r.cost, 2000);
    expect(r.expiry, DateTime(2027, 12, 31));
  });

  test('excel serial dates', () {
    expect(sheetDate('46387'), DateTime(2026, 12, 31));
    expect(sheetDate('2027-03-01'), DateTime(2027, 3, 1));
  });

  test('interactions are found between two items, not within one', () {
    final w = findInteractions({'Marevan 5mg': 'marevan warfarin', 'Brufen': 'brufen ibuprofen', 'Panadol': 'panadol paracetamol'});
    expect(w.length, 1);
    expect(w.single.first, 'Marevan 5mg');
    expect(w.single.interaction.severity, 'major');
    expect(findInteractions({'Panadol': 'paracetamol', 'Augmentin': 'amoxicillin'}), isEmpty);
  });
}
