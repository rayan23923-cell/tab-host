import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/laboratory_provider.dart';
import '../../models/lab_request.dart';
import '../../models/lab_test.dart';
import '../../widgets/lab_result_entry_dialog.dart';
import '../../utils/lab_report_generator.dart';
import '../../providers/l10n_provider.dart';
import '../../providers/permission_provider.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/number_formatter.dart';
import '../../providers/cost_provider.dart';
import 'package:intl/intl.dart';

class LabRequestsTab extends StatefulWidget {
  const LabRequestsTab({super.key});

  @override
  State<LabRequestsTab> createState() => _LabRequestsTabState();
}

class _LabRequestsTabState extends State<LabRequestsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Consumer<LaboratoryProvider>(
      builder: (context, provider, child) {
        if (provider.isLoading) return const Center(child: CircularProgressIndicator());

        return DefaultTabController(
          length: 2,
          child: Column(
            children: [
              TabBar(
                tabs: [
                  Tab(text: Provider.of<L10nProvider>(context).translate('pending')),
                  Tab(text: Provider.of<L10nProvider>(context).translate('completed')),
                ],
                labelColor: Colors.indigo,
                indicatorColor: Colors.indigo,
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildPendingRequests(provider),
                    _buildCompletedRequests(provider),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPendingRequests(LaboratoryProvider provider) {
    final requests = provider.pendingRequests;
    if (requests.isEmpty) {
      return Center(child: Text(Provider.of<L10nProvider>(context).translate('no_pending_requests'), style: const TextStyle(color: Colors.grey)));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(4), // Reduced from 16
      itemCount: requests.length,
      itemBuilder: (context, index) {
        final req = requests[index];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(req.patientName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Text(req.date.toString().substring(0, 16), style: const TextStyle(color: Colors.grey, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text('${req.groupName ?? Provider.of<L10nProvider>(context).translate("tests_count_label")} | ${req.testIds.length} ${Provider.of<L10nProvider>(context).translate("tests_count_label")}'),
                    const SizedBox(width: 8),
                    if (req.paymentStatus == 'paid')
                       Text(
                        Provider.of<L10nProvider>(context).translate('paid') ?? 'PAID',
                        style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12),
                      )
                    else if (req.paymentStatus == 'partial')
                       Text(
                        Provider.of<L10nProvider>(context).translate('partially_paid') ?? 'PARTIAL PAID',
                        style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: context.watch<PermissionProvider>().canModifyData 
                          ? () => _fulfillLabRequest(context, provider, req)
                          : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.indigo,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: Text(Provider.of<L10nProvider>(context).translate('complete_btn'), style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!req.sentToAccountant)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: context.read<PermissionProvider>().canModifyData 
                            ? () => _showPricingDialog(context, provider, req)
                            : null,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.teal,
                            side: const BorderSide(color: Colors.teal),
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            Provider.of<L10nProvider>(context).translate('send_to_accountant') ?? 'Accountant',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                         decoration: BoxDecoration(
                          color: Colors.teal.shade50,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.teal.shade200),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.check_circle_outline, size: 16, color: Colors.teal),
                            const SizedBox(width: 4),
                            Text(
                              Provider.of<L10nProvider>(context).translate('sent') ?? 'Sent',
                              style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompletedRequests(LaboratoryProvider provider) {
    final requests = provider.completedRequests;
    if (requests.isEmpty) {
      return Center(child: Text(Provider.of<L10nProvider>(context).translate('no_completed_requests'), style: const TextStyle(color: Colors.grey)));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: requests.length,
      itemBuilder: (context, index) {
        final req = requests[index];
        return Card(
          child: ExpansionTile(
            title: Text(req.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Row(
            children: [
              Expanded(
                child: Text('${req.groupName ?? Provider.of<L10nProvider>(context).translate("tests_count_label")}${req.sampleType != null ? " ($req.sampleType)" : ""} | ${Provider.of<L10nProvider>(context).translate("status")}: ${Provider.of<L10nProvider>(context).translate(req.status)}'),
              ),
              const SizedBox(width: 8),
              if (req.paymentStatus == 'paid')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    Provider.of<L10nProvider>(context).translate('paid') ?? 'PAID',
                    style: TextStyle(color: Colors.green.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                )
              else if (req.paymentStatus == 'partial')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    Provider.of<L10nProvider>(context).translate('partially_paid') ?? 'PARTIAL',
                    style: TextStyle(color: Colors.orange.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    Provider.of<L10nProvider>(context).translate('unpaid') ?? 'UNPAID',
                    style: TextStyle(color: Colors.red.shade700, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
            trailing: IconButton(
              icon: const Icon(Icons.print),
              onPressed: () => LabReportGenerator.generate(context, req),
              tooltip: Provider.of<L10nProvider>(context).translate('print_report'),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Provider.of<L10nProvider>(context).translate('results_label'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    ...req.results.entries.map((e) {
                      final test = provider.tests.firstWhere((t) => t.id == e.key, orElse: () => LabTest(id: '?', name: Provider.of<L10nProvider>(context).translate('unknown'), department: '', sampleType: '', unit: '', normalRange: ''));
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(test.name),
                            Text('${e.value} ${test.unit}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      );
                    }).toList(),
                    if (req.technicianNotes != null && req.technicianNotes!.isNotEmpty) ...[
                      const Divider(),
                      Text('${Provider.of<L10nProvider>(context).translate("notes")}: ${req.technicianNotes}', style: const TextStyle(fontStyle: FontStyle.italic)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showPricingDialog(BuildContext context, LaboratoryProvider provider, LabRequest request) async {
    final l10n = context.read<L10nProvider>();
    
    // Calculate base price from tests
    double basePrice = provider.getTestsTotal(request.testIds);

    final TextEditingController priceController = TextEditingController(text: formatCurrency(basePrice));
    final TextEditingController discountController = TextEditingController(text: '0');
    final TextEditingController finalPriceController = TextEditingController(text: formatCurrency(basePrice));

    void calculateFinal() {
      double p = CurrencyInputFormatter.parse(priceController.text);
      double d = CurrencyInputFormatter.parse(discountController.text);
      finalPriceController.text = NumberFormat('#,###.##').format(p - d);
    }

    void calculateDiscount() {
      double p = CurrencyInputFormatter.parse(priceController.text);
      double fp = CurrencyInputFormatter.parse(finalPriceController.text);
      discountController.text = NumberFormat('#,###.##').format(p - fp);
    }

    return showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          void adjustPrice(double delta) {
            double p = CurrencyInputFormatter.parse(priceController.text);
            p += delta;
            if (p < 0) p = 0;
            priceController.text = formatCurrency(p);
            calculateFinal();
            setState(() {});
          }

          void setPreset(double val) {
            priceController.text = formatCurrency(val);
            calculateFinal();
            setState(() {});
          }

          return AlertDialog(
            title: Text(l10n.translate('send_to_accountant') ?? 'Send to Accountant'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                   Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: priceController,
                          inputFormatters: [CurrencyInputFormatter()],
                          decoration: InputDecoration(
                            labelText: l10n.translate('base_price') ?? 'Base Price',
                            prefixText: '\$',
                          ),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) {
                            calculateFinal();
                            setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline, color: Colors.teal),
                            onPressed: () => adjustPrice(1000),
                            tooltip: '+1000',
                          ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                            onPressed: () => adjustPrice(-1000),
                            tooltip: '-1000',
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [5000, 10000, 20000, 25000].map((val) {
                      return ActionChip(
                        label: Text(formatCurrency(val.toDouble())),
                        onPressed: () => setPreset(val.toDouble()),
                        backgroundColor: Colors.teal.shade50,
                        labelStyle: const TextStyle(fontSize: 12, color: Colors.teal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: discountController,
                    inputFormatters: [CurrencyInputFormatter()],
                    decoration: InputDecoration(
                      labelText: l10n.translate('discount') ?? 'Discount',
                      prefixText: '\$',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) {
                      calculateFinal();
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: finalPriceController,
                    inputFormatters: [CurrencyInputFormatter()],
                    decoration: InputDecoration(
                      labelText: l10n.translate('final_price') ?? 'Final Price',
                      prefixText: '\$',
                      labelStyle: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) {
                      calculateDiscount();
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
            actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel') ?? 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final finalPrice = CurrencyInputFormatter.parse(finalPriceController.text);
              final discount = CurrencyInputFormatter.parse(discountController.text);
              final bPrice = CurrencyInputFormatter.parse(priceController.text);

              final updated = request.copyWith(
                sentToAccountant: true,
                sentToAccountantDate: DateTime.now(),
                totalPrice: finalPrice,
                basePrice: bPrice,
                discount: discount,
              );
              provider.updateRequest(updated);
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
            child: Text(l10n.translate('confirm') ?? 'Confirm'),
          ),
        ],
          );
        },
      ),
    );
  }

  void _fulfillLabRequest(BuildContext context, LaboratoryProvider provider, LabRequest request) {
    // Check payment status before allowing completion
    if (request.paymentStatus != 'paid') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Provider.of<L10nProvider>(context).translate('payment_required_error') ?? 'Payment must be completed before sending to doctor'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => LabResultEntryDialog(request: request, provider: provider),
    );
  }
}
