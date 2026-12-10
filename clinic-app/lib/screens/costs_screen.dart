import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/cost_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/cost.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../utils/pdf_utils.dart';
import '../utils/app_printing.dart';

class CostsScreen extends StatefulWidget {
  const CostsScreen({super.key});

  @override
  State<CostsScreen> createState() => _CostsScreenState();
}

class _CostsScreenState extends State<CostsScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      context.read<CostProvider>().fetchMoreCosts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context);
    final costProvider = Provider.of<CostProvider>(context);
    final patientProvider = Provider.of<PatientProvider>(context);
    final costs = costProvider.costs;
    final currency = costProvider.currency;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('revenue')),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync Costs',
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              costProvider.syncCostsRemote();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Syncing costs...')),
              );
            } : null,
          ),
          IconButton(
            icon: const Icon(Icons.print),
            onPressed: () => _printGlobalReport(context, costProvider, patientProvider),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildGlobalSummary(context, costProvider),
          Expanded(
            child: costs.isEmpty && !costProvider.isLoading
                ? const Center(child: Text('No financial records found'))
                : ListView.builder(
                    controller: _scrollController,
                    itemCount: costs.length + (costProvider.hasMoreCosts ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == costs.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }

                      final cost = costs[index];
                      final patient = patientProvider.getPatientById(cost.patientId);
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: ListTile(
                          title: Text(patient?.name ?? 'Unknown Patient', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(cost.serviceName),
                              Row(
                                children: [
                                  Text(DateFormat('yyyy-MM-dd').format(cost.date), style: const TextStyle(fontSize: 10)),
                                  if (cost.department != null) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.green.shade50,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.green.shade200),
                                      ),
                                      child: Text(
                                        cost.department!,
                                        style: TextStyle(fontSize: 9, color: Colors.green.shade800, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('${cost.totalAmount} $currency', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text('Paid: ${cost.paidAmount} $currency', style: const TextStyle(fontSize: 12, color: Colors.green)),
                                ],
                              ),
                              IconButton(
                                icon: const Icon(Icons.print, size: 20),
                                onPressed: () => _printSingleReceipt(context, cost, patient?.name ?? 'Unknown'),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalSummary(BuildContext context, CostProvider provider) {
    final l10n = Provider.of<L10nProvider>(context);
    final total = provider.costs.fold(0.0, (sum, c) => sum + c.totalAmount);
    final paid = provider.costs.fold(0.0, (sum, c) => sum + c.paidAmount);
    final remaining = total - paid;
    final curr = provider.currency;

    return Container(
      padding: const EdgeInsets.all(20),
      color: Colors.blue.shade900,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildSummaryCol(l10n.translate('total'), total, curr, Colors.white),
          _buildSummaryCol(l10n.translate('paid'), paid, curr, Colors.greenAccent),
          _buildSummaryCol(l10n.translate('remaining'), remaining, curr, Colors.orangeAccent),
        ],
      ),
    );
  }

  Widget _buildSummaryCol(String label, double val, String curr, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 4),
        Text('${val.toStringAsFixed(0)} $curr', style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Future<void> _printGlobalReport(BuildContext context, CostProvider costProvider, PatientProvider patientProvider) async {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final theme = await PdfUtils.getPdfTheme();
    final pdf = pw.Document();
    final costs = costProvider.costs;
    final currency = costProvider.currency;

    final total = costs.fold(0.0, (sum, c) => sum + c.totalAmount);
    final paid = costs.fold(0.0, (sum, c) => sum + c.paidAmount);
    final remaining = total - paid;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        // Always ltr: PdfUtils.reshape() already reverses Arabic runs itself for an ltr
        // container (see its doc comment) — pairing that with an rtl page direction here
        // double-reverses the text, which is what made Arabic PDFs render backwards.
        textDirection: pw.TextDirection.ltr,
        build: (pw.Context context) => [
          pw.Header(level: 0, child: pw.Text(PdfUtils.reshape(l10n.isArabic ? 'تقرير الإيرادات المالية' : 'Financial Revenue Report', reverse: l10n.isArabic), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 20),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              pw.Column(children: [pw.Text(PdfUtils.reshape(l10n.translate('total'))), pw.Text('${total.toStringAsFixed(0)} $currency', style: pw.TextStyle(fontWeight: pw.FontWeight.bold))]),
              pw.Column(children: [pw.Text(PdfUtils.reshape(l10n.translate('paid'))), pw.Text('${paid.toStringAsFixed(0)} $currency', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.green))]),
              pw.Column(children: [pw.Text(PdfUtils.reshape(l10n.translate('remaining'))), pw.Text('${remaining.toStringAsFixed(0)} $currency', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.red))]),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: [
              PdfUtils.reshape(l10n.translate('name'), reverse: l10n.isArabic), 
              PdfUtils.reshape('Service', reverse: l10n.isArabic), 
              PdfUtils.reshape('Department', reverse: l10n.isArabic), 
              PdfUtils.reshape(l10n.translate('total'), reverse: l10n.isArabic), 
              PdfUtils.reshape(l10n.translate('paid'), reverse: l10n.isArabic), 
              PdfUtils.reshape('Date', reverse: l10n.isArabic)
            ],
            data: costs.map((c) {
              final patient = patientProvider.getPatientById(c.patientId);
              return [
                 PdfUtils.reshape(patient?.name ?? 'Unknown', reverse: l10n.isArabic),
                 PdfUtils.reshape(c.serviceName, reverse: l10n.isArabic),
                 PdfUtils.reshape(c.department ?? '-', reverse: l10n.isArabic),
                 c.totalAmount.toStringAsFixed(0),
                 c.paidAmount.toStringAsFixed(0),
                 DateFormat('yyyy-MM-dd').format(c.date),
               ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerLeft,
            cellStyle: const pw.TextStyle(fontSize: 10),
          ),
        ],
      ),
    );

    await AppPrinting.layoutPdf(onLayout: (PdfPageFormat format) async => pdf.save());
  }

  Future<void> _printSingleReceipt(BuildContext context, Cost cost, String patientName) async {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final currency = Provider.of<CostProvider>(context, listen: false).currency;

    // Show dialog to Choose Format
    final format = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.isArabic ? 'اختر تنسيق الطباعة' : 'Choose Print Format'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.receipt_long),
              title: Text(l10n.isArabic ? 'وصل حراري' : 'Thermal Ticket'),
              onTap: () => Navigator.pop(context, 'Thermal'),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf),
              title: Text(l10n.isArabic ? 'تقرير A4/A5' : 'A4/A5 Report'),
              onTap: () => Navigator.pop(context, 'A4'),
            ),
          ],
        ),
      ),
    );

    if (format == null) return;

    final pdf = await PdfUtils.buildAccountantReceipt(
      patientName: patientName,
      serviceName: cost.serviceName,
      totalAmount: cost.totalAmount,
      paidAmount: cost.paidAmount,
      date: cost.date,
      currency: currency,
      isArabic: l10n.isArabic,
      isA4: format == 'A4',
    );

    await AppPrinting.layoutPdf(onLayout: (PdfPageFormat f) async => pdf.save());
  }
}
