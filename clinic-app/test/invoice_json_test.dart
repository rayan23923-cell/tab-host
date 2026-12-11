import 'package:azo_clinic/services/invoice_json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads an AI reply with fences, string numbers and dd/MM/yyyy dates', () {
    const reply = '''Sure! Here is the JSON:
```json
{"supplier": "مذخر أدوية الشفاء", "invoiceNumber": "S100570", "invoiceDate": "24/11/2026", "invoiceTotal": "169,000",
 "items": [
  {"name": "ForTuss Syrup 180g", "form": "Syrup", "expiry": "01/03/2029", "quantity": "4", "bonus": null, "price": "8,450", "total": "33,800"},
  {"name": "ForTuss Syrup 180g", "expiry": "2029-05", "quantity": 16, "bonus": 4, "price": 8450, "total": 135200},
  {"name": null, "quantity": 1}
 ]}
```
Let me know if you need anything else.''';
    final doc = parseInvoiceJson(reply);
    expect(doc.supplier, 'مذخر أدوية الشفاء');
    expect(doc.invoiceDate, DateTime(2026, 11, 24));
    expect(doc.paymentMethod, 'credit');
    expect(doc.invoiceTotal, 169000);
    expect(doc.items, hasLength(2));
    expect(doc.warnings, ['3']);
    expect(doc.items[0].expiry, DateTime(2029, 3, 1));
    expect(doc.items[0].price, 8450);
    expect(doc.items[0].quantity, 4);
    expect(doc.items[1].expiry, DateTime(2029, 5, 31));
    expect(doc.items[1].effectiveCost, 6760);
    expect(doc.itemsTotal, 169000);
  });

  test('a bare list of items and Arabic digits', () {
    final doc = parseInvoiceJson('[{"name": "Razine 500mg 30tab", "quantity": "١", "price": "١٢٬١٩٨", "expiry": "01/12/28"}]');
    expect(doc.items.single.quantity, 1);
    expect(doc.items.single.price, 12198);
    expect(doc.items.single.expiry, DateTime(2028, 12, 1));
    expect(doc.items.single.lineTotal, 12198);
  });

  test('bad text throws', () {
    expect(() => parseInvoiceJson('no json here'), throwsA(isA<InvoiceJsonException>()));
    expect(() => parseInvoiceJson('{"items": []}'), throwsA(isA<InvoiceJsonException>()));
  });

  test('numbers, dates and forms', () {
    expect(invoiceNumber('2,5'), 2.5);
    expect(invoiceNumber('1,234.50'), 1234.5);
    expect(invoiceDate('31/02/2028'), isNull);
    expect(invoiceFormCategory('tab'), 'Tablet');
    expect(invoiceFormCategory('sus'), 'Suspension');
    expect(normalizeDrugName('CEFIX 100MG Susp. 60ml'), 'cefix 100mg susp 60ml');
  });
}
