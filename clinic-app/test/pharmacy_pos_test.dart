import 'package:azo_clinic/models/pharmacy_drug.dart';
import 'package:azo_clinic/models/pharmacy_transaction.dart';
import 'package:azo_clinic/screens/pharmacy/label_studio_screen.dart';
import 'package:azo_clinic/screens/pharmacy/ph_strings.dart';
import 'package:azo_clinic/screens/pharmacy/pos_tab.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PharmacyDrug drug({int upp = 10, double pack = 5000, double? unit}) => PharmacyDrug(
        id: 'd1',
        name: 'Panadol',
        category: 'Analgesic',
        formCategory: 'Tablet',
        unitsPerPack: upp,
        sellingPrice: pack,
        unitPrice: unit,
      );

  group('line price', () {
    test('whole packs at the pack price, loose strips at the strip price', () {
      final d = drug(unit: 600); // strips cost more than a tenth of the pack
      expect(linePrice(d, 20), 10000);
      expect(linePrice(d, 23), 10000 + 3 * 600);
    });
    test('with no strip price the pack price is split', () {
      expect(linePrice(drug(), 5), 2500);
    });
    test('a price override for the sale', () {
      expect(linePrice(drug(), 10, packPrice: 4000), 4000);
      expect(linePrice(drug(), 12, packPrice: 4000), 4000 + 2 * 400);
    });
  });

  group('store barcodes', () {
    test('are valid EAN-13 in the 200 range', () {
      final code = generateStoreBarcode(1);
      expect(code, '2000000000015');
      expect(isStoreBarcode(code), isTrue);
      expect(generateStoreBarcode(123456789).length, 13);
    });
  });

  group('numbers typed in Arabic', () {
    test('Arabic-Indic digits and separators', () {
      expect(phParseNum('١٢٬٥٠٠'), 12500);
      expect(phParseNum('12,500'), 12500);
      expect(phParseNum('٢٫٥'), 2.5);
      expect(phParseInt('۳۰'), 30);
      expect(phParseNum('abc'), isNull);
    });
  });

  test('items not in the catalog keep their name, type and cost through save and load', () {
    final item = TransactionItem(
      drugId: '${TransactionItem.adHocPrefix}x',
      drugName: 'كمامة',
      quantity: 3,
      pricePerUnit: 250,
      subtotal: 750,
      itemType: 'supplies',
      unitCost: 100,
    );
    final back = TransactionItem.fromMap(item.toMap());
    expect(back.isAdHoc, isTrue);
    expect(back.itemType, 'supplies');
    expect(back.unitCost, 100);
    expect(item.toMap()['adHoc'], isTrue);
    expect(TransactionItem(drugId: 'd1', drugName: 'P', quantity: 1, pricePerUnit: 1, subtotal: 1).isAdHoc, isFalse);
  });
}

