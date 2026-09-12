import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/cost_provider.dart';
import '../providers/expense_provider.dart';
import '../providers/l10n_provider.dart';

class DepartmentalFinanceScreen extends StatefulWidget {
  const DepartmentalFinanceScreen({super.key});

  @override
  State<DepartmentalFinanceScreen> createState() => _DepartmentalFinanceScreenState();
}

class _DepartmentalFinanceScreenState extends State<DepartmentalFinanceScreen> {
  String _dateFilter = 'Month'; // Today, Week, Month, All
  DateTimeRange? _customRange;

  DateTime? get _startDate {
    final now = DateTime.now();
    switch (_dateFilter) {
      case 'Today': return DateTime(now.year, now.month, now.day);
      case 'Week': return now.subtract(Duration(days: now.weekday - 1));
      case 'Month': return DateTime(now.year, now.month, 1);
      case 'Custom': return _customRange?.start;
      default: return null;
    }
  }

  DateTime? get _endDate {
    if (_dateFilter == 'Custom') return _customRange?.end;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context);
    final costProvider = Provider.of<CostProvider>(context);
    final expenseProvider = Provider.of<ExpenseProvider>(context);
    final currency = costProvider.currency;

    final departments = ['Clinic', 'Pharmacy', 'Laboratory', 'X-Ray', 'Cosmetic'];
    final Map<String, String> deptTranslationKeys = {
      'Clinic': 'dept_clinic',
      'Pharmacy': 'dept_pharmacy',
      'Laboratory': 'tab_laboratory',
      'X-Ray': 'dept_xray',
      'Cosmetic': 'tab_cosmetic',
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('fin_dept_finance')),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildFilterBar(l10n),
            const SizedBox(height: 24),
            Text(
              l10n.translate('fin_overview_dept'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: departments.length,
              itemBuilder: (context, index) {
                final dept = departments[index];
                final paidIncome = costProvider.getPaidIncomeByDepartment(dept, start: _startDate, end: _endDate);
                final expenses = expenseProvider.getTotalExpensesByDepartment(dept, start: _startDate, end: _endDate);
                
                final deviceIncome = costProvider.getDeviceIncomeByDepartment(dept, start: _startDate, end: _endDate);
                final materialIncome = costProvider.getMaterialIncomeByDepartment(dept, start: _startDate, end: _endDate);
                
                final deviceExpense = expenseProvider.getDeviceExpensesByDepartment(dept, start: _startDate, end: _endDate);
                final materialExpense = expenseProvider.getMaterialExpensesByDepartment(dept, start: _startDate, end: _endDate);

                final net = paidIncome - expenses;

                return Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  elevation: 4,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: ExpansionTile(
                    title: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.translate(deptTranslationKeys[dept] ?? dept),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.indigo),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: net >= 0 ? Colors.green.shade50 : Colors.red.shade50,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${l10n.translate('fin_net')}: ${net.toStringAsFixed(0)} $currency',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: net >= 0 ? Colors.green.shade800 : Colors.red.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          children: [
                            _buildStatRow(l10n.translate('fin_total_paid_income'), paidIncome, currency, Colors.green),
                            _buildStatRow(l10n.translate('fin_total_expenses'), expenses, currency, Colors.red),
                            const Divider(),
                            _buildStatRow('  • ${l10n.translate('fin_device_income')}', deviceIncome, currency, Colors.blue),
                            _buildStatRow('  • ${l10n.translate('fin_device_expense')}', deviceExpense, currency, Colors.orange),
                            _buildStatRow('  • ${l10n.translate('fin_material_income')}', materialIncome, currency, Colors.teal),
                            _buildStatRow('  • ${l10n.translate('fin_material_expense')}', materialExpense, currency, Colors.brown),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: LinearProgressIndicator(
                                value: (paidIncome + expenses) > 0 ? paidIncome / (paidIncome + expenses) : 0,
                                backgroundColor: Colors.red.shade100,
                                valueColor: const AlwaysStoppedAnimation<Color>(Colors.green),
                                minHeight: 8,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
            _buildGlobalSummary(l10n, costProvider, expenseProvider, currency),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar(L10nProvider l10n) {
    final filters = ['Today', 'Week', 'Month', 'All', 'Custom'];
    final filterMap = {
      'Today': 'fin_today',
      'Week': 'fin_week',
      'Month': 'fin_month',
      'All': 'fin_all',
      'Custom': 'fin_custom',
    };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: filters.map((f) => Padding(
          padding: const EdgeInsets.only(right: 8.0),
          child: ChoiceChip(
            label: Text(l10n.translate(filterMap[f] ?? f)),
            selected: _dateFilter == f,
            onSelected: (selected) async {
              if (selected) {
                if (f == 'Custom') {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) {
                    setState(() {
                      _customRange = picked;
                      _dateFilter = f;
                    });
                  }
                } else {
                  setState(() => _dateFilter = f);
                }
              }
            },
          ),
        )).toList(),
      ),
    );
  }

  Widget _buildStatRow(String label, double val, String curr, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: Colors.grey.shade700)),
          Text(
            '${val.toStringAsFixed(0)} $curr',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalSummary(L10nProvider l10n, CostProvider costs, ExpenseProvider expenses, String curr) {
    final start = _startDate;
    final end = _endDate;
    
    final totalPaid = costs.costs.where((c) {
      if (start != null && c.date.isBefore(start)) return false;
      if (end != null && c.date.isAfter(end)) return false;
      return true;
    }).fold(0.0, (sum, item) => sum + item.paidAmount);

    final totalExp = expenses.expenses.where((e) {
      if (start != null && e.date.isBefore(start)) return false;
      if (end != null && e.date.isAfter(end)) return false;
      return true;
    }).fold(0.0, (sum, item) => sum + item.amount);

    final totalNet = totalPaid - totalExp;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.indigo.shade900,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            l10n.translate('fin_total_hospital_balance'),
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            '${totalNet.toStringAsFixed(0)} $curr',
            style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildSimpleStat(l10n.translate('fin_total_revenue'), totalPaid, curr, Colors.greenAccent),
              _buildSimpleStat(l10n.translate('fin_total_expenses'), totalExp, curr, Colors.redAccent),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSimpleStat(String label, double val, String curr, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        Text('${val.toStringAsFixed(0)} $curr', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
      ],
    );
  }
}
