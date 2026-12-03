import 'package:azo_clinic/models/pharmacy_drug.dart';
import 'package:azo_clinic/screens/pharmacy/stock_browser_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

PharmacyDrug d(String id, String name, int qty, {String cat = 'Other', String form = 'Tablet', String? box}) =>
    PharmacyDrug(id: id, name: name, category: cat, formCategory: form, quantity: qty, box: box);

void main() {
  final drugs = [
    d('1', 'Panadol', 20, cat: 'Analgesic', box: 'A1'),
    d('2', 'Amoxil', 0, cat: 'Antibiotic'),
    d('3', 'Augmentin', 5, cat: 'Antibiotic', form: 'Syrup'),
    d('4', 'Brufen', 3, cat: 'Analgesic', box: 'B2'),
  ];

  test('only drugs in stock, sorted by name', () {
    expect(stockBrowserList(drugs).map((x) => x.name), ['Augmentin', 'Brufen', 'Panadol']);
  });

  test('filters by category, form, box and text', () {
    expect(stockBrowserList(drugs, category: 'Analgesic').map((x) => x.id), ['4', '1']);
    expect(stockBrowserList(drugs, form: 'Syrup').map((x) => x.id), ['3']);
    expect(stockBrowserList(drugs, box: 'A1').map((x) => x.id), ['1']);
    expect(stockBrowserList(drugs, query: 'pana').map((x) => x.id), ['1']);
  });
}
