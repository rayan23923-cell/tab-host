import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/cost_provider.dart';
import '../providers/expense_provider.dart';
import '../providers/l10n_provider.dart';

enum _ReportPeriod { week, month, year }

class _TimeBucket {
  final String label;
  final DateTime start; // inclusive
  final DateTime end; // exclusive

  const _TimeBucket({required this.label, required this.start, required this.end});
}

/// Cross-department analytics: income vs expenses and patient volume, as trend charts (over the
/// selected period's time buckets) and as a per-department breakdown — both fed straight from
/// `CostProvider`/`ExpenseProvider`'s already-loaded, offline-first lists (same source
/// `DepartmentalFinanceScreen` reads), so this screen makes no network calls of its own and works
/// fully offline.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  _ReportPeriod _period = _ReportPeriod.week;

  static const _departments = ['Clinic', 'Pharmacy', 'Laboratory', 'X-Ray', 'Cosmetic'];
  static const _deptTranslationKeys = {
    'Clinic': 'dept_clinic',
    'Pharmacy': 'dept_pharmacy',
    'Laboratory': 'tab_laboratory',
    'X-Ray': 'dept_xray',
    'Cosmetic': 'tab_cosmetic',
  };

  static const _weekdayKeys = [
    'rep_wd_mon', 'rep_wd_tue', 'rep_wd_wed', 'rep_wd_thu', 'rep_wd_fri', 'rep_wd_sat', 'rep_wd_sun',
  ];

  List<_TimeBucket> _buildBuckets(L10nProvider l10n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case _ReportPeriod.week:
        return List.generate(7, (i) {
          final day = today.subtract(Duration(days: 6 - i));
          return _TimeBucket(
            label: l10n.translate(_weekdayKeys[day.weekday - 1]),
            start: day,
            end: day.add(const Duration(days: 1)),
          );
        });
      case _ReportPeriod.month:
        final monthStart = DateTime(now.year, now.month, 1);
        final monthEnd = DateTime(now.year, now.month + 1, 1);
        final buckets = <_TimeBucket>[];
        var cursor = monthStart;
        var weekIndex = 1;
        while (cursor.isBefore(monthEnd)) {
          var end = cursor.add(const Duration(days: 7));
          if (end.isAfter(monthEnd)) end = monthEnd;
          buckets.add(_TimeBucket(label: '${l10n.translate('rep_week_short')}$weekIndex', start: cursor, end: end));
          cursor = end;
          weekIndex++;
        }
        return buckets;
      case _ReportPeriod.year:
        return List.generate(12, (i) {
          return _TimeBucket(
            label: '${i + 1}',
            start: DateTime(now.year, i + 1, 1),
            end: DateTime(now.year, i + 2, 1),
          );
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final costProvider = context.watch<CostProvider>();
    final expenseProvider = context.watch<ExpenseProvider>();
    final currency = costProvider.currency;

    final buckets = _buildBuckets(l10n);
    final rangeStart = buckets.first.start;
    final rangeEnd = buckets.last.end;

    final incomeSpots = <FlSpot>[];
    final expenseSpots = <FlSpot>[];
    final patientBars = <BarChartGroupData>[];
    double maxTrendY = 0;
    int maxPatientY = 0;

    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final costsInBucket = costProvider.costs.where((c) => !c.date.isBefore(b.start) && c.date.isBefore(b.end));
      final expensesInBucket = expenseProvider.expenses.where((e) => !e.date.isBefore(b.start) && e.date.isBefore(b.end));
      final income = costsInBucket.fold(0.0, (sum, c) => sum + c.paidAmount);
      final expense = expensesInBucket.fold(0.0, (sum, e) => sum + e.amount);
      final patientCount = costsInBucket.map((c) => c.patientId).toSet().length;

      incomeSpots.add(FlSpot(i.toDouble(), income));
      expenseSpots.add(FlSpot(i.toDouble(), expense));
      if (income > maxTrendY) maxTrendY = income;
      if (expense > maxTrendY) maxTrendY = expense;
      if (patientCount > maxPatientY) maxPatientY = patientCount;

      patientBars.add(BarChartGroupData(x: i, barRods: [
        BarChartRodData(toY: patientCount.toDouble(), color: Colors.teal, width: 14, borderRadius: BorderRadius.circular(4)),
      ]));
    }

    final deptIncome = <String, double>{};
    final deptExpense = <String, double>{};
    final deptPatients = <String, int>{};
    double maxDeptY = 0;
    int maxDeptPatientY = 0;
    for (final dept in _departments) {
      final costsInDept = costProvider.costs.where(
        (c) => c.department == dept && !c.date.isBefore(rangeStart) && c.date.isBefore(rangeEnd),
      );
      final expensesInDept = expenseProvider.expenses.where(
        (e) => e.department == dept && !e.date.isBefore(rangeStart) && e.date.isBefore(rangeEnd),
      );
      final income = costsInDept.fold(0.0, (sum, c) => sum + c.paidAmount);
      final expense = expensesInDept.fold(0.0, (sum, e) => sum + e.amount);
      final patients = costsInDept.map((c) => c.patientId).toSet().length;
      deptIncome[dept] = income;
      deptExpense[dept] = expense;
      deptPatients[dept] = patients;
      if (income > maxDeptY) maxDeptY = income;
      if (expense > maxDeptY) maxDeptY = expense;
      if (patients > maxDeptPatientY) maxDeptPatientY = patients;
    }

    final hasAnyData = maxTrendY > 0 || maxPatientY > 0 || maxDeptY > 0 || maxDeptPatientY > 0;

    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: Text(l10n.translate('reports_title')),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPeriodSelector(l10n),
            const SizedBox(height: 24),
            if (!hasAnyData)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Text(
                    l10n.translate('rep_no_data'),
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 15),
                  ),
                ),
              )
            else ...[
              _sectionCard(
                title: l10n.translate('rep_income_vs_expense_trend'),
                child: _buildTrendChart(buckets, incomeSpots, expenseSpots, maxTrendY),
              ),
              _buildLegend([
                _LegendItem(l10n.translate('fin_total_paid_income'), Colors.green),
                _LegendItem(l10n.translate('fin_total_expenses'), Colors.red),
              ]),
              const SizedBox(height: 24),
              _sectionCard(
                title: l10n.translate('rep_patient_count_trend'),
                child: _buildPatientTrendChart(buckets, patientBars, maxPatientY),
              ),
              const SizedBox(height: 24),
              _sectionCard(
                title: l10n.translate('rep_income_vs_expense_by_dept'),
                child: _buildDeptFinanceChart(l10n, deptIncome, deptExpense, maxDeptY),
              ),
              _buildLegend([
                _LegendItem(l10n.translate('fin_total_paid_income'), Colors.green),
                _LegendItem(l10n.translate('fin_total_expenses'), Colors.red),
              ]),
              const SizedBox(height: 24),
              _sectionCard(
                title: l10n.translate('rep_patient_count_by_dept'),
                child: _buildDeptPatientChart(l10n, deptPatients, maxDeptPatientY),
              ),
              const SizedBox(height: 8),
              Text(
                '${l10n.translate('currency')}: $currency',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodSelector(L10nProvider l10n) {
    final options = [
      (_ReportPeriod.week, 'rep_week'),
      (_ReportPeriod.month, 'rep_month'),
      (_ReportPeriod.year, 'rep_year'),
    ];
    return Row(
      children: options.map((o) {
        final selected = _period == o.$1;
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(l10n.translate(o.$2)),
            selected: selected,
            onSelected: (_) => setState(() => _period = o.$1),
          ),
        );
      }).toList(),
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.indigo)),
            const SizedBox(height: 16),
            SizedBox(height: 220, child: child),
          ],
        ),
      ),
    );
  }

  Widget _buildLegend(List<_LegendItem> items) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 16,
        children: items.map((item) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: item.color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(item.label, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ],
        )).toList(),
      ),
    );
  }

  Widget _bucketBottomTitles(List<_TimeBucket> buckets, double value, TitleMeta meta) {
    final idx = value.toInt();
    if (idx < 0 || idx >= buckets.length) return const SizedBox.shrink();
    return SideTitleWidget(
      meta: meta,
      child: Text(buckets[idx].label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _buildTrendChart(List<_TimeBucket> buckets, List<FlSpot> incomeSpots, List<FlSpot> expenseSpots, double maxY) {
    final safeMaxY = maxY > 0 ? maxY * 1.2 : 10.0;
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: (buckets.length - 1).toDouble(),
        minY: 0,
        maxY: safeMaxY,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              getTitlesWidget: (value, meta) => _bucketBottomTitles(buckets, value, meta),
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(_compactNumber(value), style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
        ),
        lineTouchData: const LineTouchData(enabled: true),
        lineBarsData: [
          LineChartBarData(
            spots: incomeSpots,
            isCurved: true,
            color: Colors.green,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(show: true, color: Colors.green.withValues(alpha: 0.1)),
          ),
          LineChartBarData(
            spots: expenseSpots,
            isCurved: true,
            color: Colors.red,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(show: true, color: Colors.red.withValues(alpha: 0.1)),
          ),
        ],
      ),
    );
  }

  Widget _buildPatientTrendChart(List<_TimeBucket> buckets, List<BarChartGroupData> bars, int maxY) {
    final safeMaxY = maxY > 0 ? maxY * 1.2 : 5.0;
    return BarChart(
      BarChartData(
        maxY: safeMaxY,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: const BarTouchData(enabled: true),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              getTitlesWidget: (value, meta) => _bucketBottomTitles(buckets, value, meta),
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(value.toInt().toString(), style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
        ),
        barGroups: bars,
      ),
    );
  }

  Widget _buildDeptFinanceChart(L10nProvider l10n, Map<String, double> income, Map<String, double> expense, double maxY) {
    final safeMaxY = maxY > 0 ? maxY * 1.2 : 10.0;
    final groups = <BarChartGroupData>[];
    for (var i = 0; i < _departments.length; i++) {
      final dept = _departments[i];
      groups.add(BarChartGroupData(x: i, barsSpace: 4, barRods: [
        BarChartRodData(toY: income[dept] ?? 0, color: Colors.green, width: 10, borderRadius: BorderRadius.circular(3)),
        BarChartRodData(toY: expense[dept] ?? 0, color: Colors.red, width: 10, borderRadius: BorderRadius.circular(3)),
      ]));
    }
    return BarChart(
      BarChartData(
        maxY: safeMaxY,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: const BarTouchData(enabled: true),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= _departments.length) return const SizedBox.shrink();
                final dept = _departments[idx];
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    l10n.translate(_deptTranslationKeys[dept] ?? dept),
                    style: const TextStyle(fontSize: 10),
                    textAlign: TextAlign.center,
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(_compactNumber(value), style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
        ),
        barGroups: groups,
      ),
    );
  }

  Widget _buildDeptPatientChart(L10nProvider l10n, Map<String, int> patients, int maxY) {
    final safeMaxY = maxY > 0 ? maxY * 1.2 : 5.0;
    final groups = <BarChartGroupData>[];
    for (var i = 0; i < _departments.length; i++) {
      final dept = _departments[i];
      groups.add(BarChartGroupData(x: i, barRods: [
        BarChartRodData(toY: (patients[dept] ?? 0).toDouble(), color: Colors.deepPurple, width: 18, borderRadius: BorderRadius.circular(4)),
      ]));
    }
    return BarChart(
      BarChartData(
        maxY: safeMaxY,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: const BarTouchData(enabled: true),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= _departments.length) return const SizedBox.shrink();
                final dept = _departments[idx];
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    l10n.translate(_deptTranslationKeys[dept] ?? dept),
                    style: const TextStyle(fontSize: 10),
                    textAlign: TextAlign.center,
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(value.toInt().toString(), style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
        ),
        barGroups: groups,
      ),
    );
  }

  String _compactNumber(double value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
    return value.toStringAsFixed(0);
  }
}

class _LegendItem {
  final String label;
  final Color color;
  const _LegendItem(this.label, this.color);
}
