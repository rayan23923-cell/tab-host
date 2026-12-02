import 'package:flutter_test/flutter_test.dart';
import 'package:azo_clinic/models/pharmacy_drug.dart';
import 'package:azo_clinic/models/pharmacy_transaction.dart';
import 'package:azo_clinic/screens/pharmacy/whatsapp.dart';
import 'package:azo_clinic/services/pharmacy_insights.dart';

void main() {
  final now = DateTime(2026, 12, 2, 12);
  PharmacyDrug drug(String id, {int qty = 0, int upp = 1, int min = 2, double cost = 1000}) => PharmacyDrug(
        id: id, name: id, category: 'x', formCategory: 'Tablet', quantity: qty, unitsPerPack: upp,
        lowStockThreshold: min, purchasePrice: cost, sellingPrice: cost * 1.5,
      );
  PharmacyTransaction sale(String drugId, int qty, DateTime at, {TransactionType type = TransactionType.sale}) => PharmacyTransaction(
        id: '$drugId-$at-$type', type: type, date: at, totalAmount: qty * 1500.0,
        items: [TransactionItem(drugId: drugId, drugName: drugId, quantity: qty, pricePerUnit: 1500, subtotal: qty * 1500.0)],
      );

  test('item stats count sales less returns within the period', () {
    final drugs = [drug('a'), drug('b')];
    final txs = [
      sale('a', 5, now.subtract(const Duration(days: 2))),
      sale('a', 1, now.subtract(const Duration(days: 1)), type: TransactionType.refund),
      sale('b', 9, now.subtract(const Duration(days: 40))),
    ];
    final stats = itemStats(txs, drugs, from: now.subtract(const Duration(days: 30)));
    expect(stats.keys, ['a']);
    expect(stats['a']!.units, 4);
    expect(stats['a']!.revenue, 6000);
    expect(stats['a']!.profit, 2000);
  });

  test('reorder covers the pace of sales and the minimum, in whole packs', () {
    final drugs = [
      drug('fast', qty: 20, upp: 10, min: 1), // sells 60 units / 30 days = 2 a day
      drug('low', qty: 1, min: 3), // under its minimum, never sold
      drug('fine', qty: 500, min: 3),
      drug('catalog'), // never bought nor sold: not suggested
      drug('ran_out', qty: 0, min: 1),
    ];
    final txs = [
      for (var i = 0; i < 6; i++) sale('fast', 10, now.subtract(Duration(days: i * 4 + 1))),
      sale('fine', 1, now.subtract(const Duration(days: 3))),
      sale('ran_out', 4, now.subtract(const Duration(days: 200)), type: TransactionType.purchase),
    ];
    final lines = {for (final l in suggestReorder(drugs, txs, coverDays: 14, now: now)) l.drug.id: l};
    expect(lines.keys.toSet(), {'fast', 'low', 'ran_out'});
    expect(lines['fast']!.packs, 1); // 28 needed − 20 held = 8 units → 1 pack
    expect(lines['low']!.packs, 3); // up to 4 units (min 3 + 1) − 1
    expect(lines['ran_out']!.packs, 2);
  });

  test('phone numbers become WhatsApp numbers', () {
    expect(waNumber('0770 123 4567'), '9647701234567');
    expect(waNumber('+44 7700 900123'), '447700900123');
    expect(waNumber('00964 770 1234567'), '9647701234567');
    expect(waNumber('٠٧٧٠١٢٣٤٥٦٧'), '9647701234567');
    expect(waNumber(''), isNull);
  });
}
