import '../models/pharmacy_accounts.dart';
import '../models/pharmacy_drug.dart';
import '../models/pharmacy_transaction.dart';

/// Sales figures per item over a period, from the transactions this device holds. Items not in
/// the catalog are left out. Returns are taken off the item they return.
Map<String, ItemStats> itemStats(List<PharmacyTransaction> transactions, List<PharmacyDrug> drugs, {required DateTime from, DateTime? to}) {
  final byId = {for (final d in drugs) d.id: d};
  final stats = <String, ItemStats>{};
  for (final t in transactions) {
    if (t.type != TransactionType.sale && t.type != TransactionType.refund) continue;
    if (t.date.isBefore(from) || (to != null && !t.date.isBefore(to))) continue;
    final sign = t.type == TransactionType.refund ? -1 : 1;
    for (final i in t.items) {
      if (i.isAdHoc) continue;
      final drug = byId[i.drugId];
      final s = stats.putIfAbsent(i.drugId, () => ItemStats(i.drugId, drug?.name ?? i.drugName));
      final upp = (drug?.unitsPerPack ?? 1) <= 0 ? 1 : drug!.unitsPerPack;
      s.units += sign * i.quantity;
      s.revenue += sign * i.subtotal;
      s.cost += sign * i.quantity * (drug?.purchasePrice ?? 0) / upp;
      if (sign > 0 && (s.lastSale == null || t.date.isAfter(s.lastSale!))) s.lastSale = t.date;
    }
  }
  return stats;
}

/// When each item last sold, over all transactions held.
Map<String, DateTime> lastSaleDates(List<PharmacyTransaction> transactions) {
  final last = <String, DateTime>{};
  for (final t in transactions) {
    if (t.type != TransactionType.sale) continue;
    for (final i in t.items) {
      final prev = last[i.drugId];
      if (prev == null || t.date.isAfter(prev)) last[i.drugId] = t.date;
    }
  }
  return last;
}

/// One line of the suggested order.
class ReorderLine {
  final PharmacyDrug drug;
  /// Units sold per day over the last 30 days.
  final double dailyRate;
  /// Packs suggested.
  final int packs;

  const ReorderLine(this.drug, this.dailyRate, this.packs);

  double get estimatedCost => packs * drug.purchasePrice;
}

/// What to order so each item lasts [coverDays] at its pace of the last 30 days, and is at least
/// back above its minimum level. Only items the pharmacy actually stocks or sells are looked at
/// (not the whole national catalog), and quantities are rounded up to whole packs.
List<ReorderLine> suggestReorder(List<PharmacyDrug> drugs, List<PharmacyTransaction> transactions, {int coverDays = 14, DateTime? now}) {
  final at = now ?? DateTime.now();
  final sold30 = itemStats(transactions, drugs, from: at.subtract(const Duration(days: 30)));
  final sold90 = itemStats(transactions, drugs, from: at.subtract(const Duration(days: 90)));
  // Items received or sold before; a drug at zero that never was is just a catalog entry.
  final seen = {for (final t in transactions) for (final i in t.items) i.drugId};
  final lines = <ReorderLine>[];
  for (final d in drugs) {
    final upp = d.unitsPerPack <= 0 ? 1 : d.unitsPerPack;
    final rate = (sold30[d.id]?.units ?? 0).clamp(0, 1 << 30) / 30.0;
    final active = (sold90[d.id]?.units ?? 0) > 0 || (d.quantity > 0 && d.isLowStock) || (d.quantity <= 0 && seen.contains(d.id));
    if (!active) continue;
    final minUnits = (d.lowStockThreshold + 1) * upp;
    final needUnits = [(rate * coverDays).ceil(), minUnits].reduce((a, b) => a > b ? a : b) - d.quantity;
    if (needUnits <= 0) continue;
    lines.add(ReorderLine(d, rate, (needUnits / upp).ceil()));
  }
  lines.sort((a, b) {
    // Out of stock first, then fewest days left.
    double daysLeft(ReorderLine l) => l.drug.quantity <= 0 ? -1 : (l.dailyRate <= 0 ? 9999 : l.drug.quantity / l.dailyRate);
    return daysLeft(a).compareTo(daysLeft(b));
  });
  return lines;
}
