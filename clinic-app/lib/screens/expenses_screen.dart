import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'dart:io';
import '../providers/clinic_provider.dart';
import '../providers/expense_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../models/expense.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/pdf_utils.dart';
import '../utils/app_printing.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  DateTime? _startDate;
  DateTime? _endDate;
  ExpenseCategory? _selectedCategory;
  
  // Branding Settings
  bool _includeLogo = true;
  bool _includeHeader = true;
  bool _includeFooter = true;
  PdfPageFormat _selectedFormat = PdfPageFormat.a4;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadReportSettings();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      context.read<ExpenseProvider>().fetchMoreExpenses();
    }
  }

  Future<void> _loadReportSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _includeLogo = prefs.getBool('expense_report_includeLogo') ?? true;
      _includeHeader = prefs.getBool('expense_report_includeHeader') ?? true;
      _includeFooter = prefs.getBool('expense_report_includeFooter') ?? true;
      final formatIndex = prefs.getInt('expense_report_selectedFormat') ?? 0;
      _selectedFormat = formatIndex == 0 ? PdfPageFormat.a4 : PdfPageFormat.a5;
    });
  }

  Future<void> _saveReportPreference(String key, dynamic value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is bool) {
      await prefs.setBool('expense_report_$key', value);
    } else if (value is int) {
      await prefs.setInt('expense_report_$key', value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expenseProvider = context.watch<ExpenseProvider>();
    final l10n = context.watch<L10nProvider>();
    final currency = l10n.currencySymbol;

    final filteredExpenses = expenseProvider.filterExpenses(
      startDate: _startDate,
      endDate: _endDate,
      category: _selectedCategory,
    )..sort((a, b) => b.date.compareTo(a.date));

    final totalAmount = filteredExpenses.fold(0.0, (sum, e) => sum + e.amount);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('expenses')),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_applications),
            onPressed: _showReportSettingsDialog,
            tooltip: 'Report Settings',
          ),
          IconButton(
            icon: const Icon(Icons.print),
            onPressed: () => _printReport(context, filteredExpenses, totalAmount),
            tooltip: l10n.translate('expense_report'),
          ),
          IconButton(
            icon: const Icon(Icons.filter_list),
            onPressed: _showFilterDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSummaryCard(context, totalAmount, currency),
          if (_startDate != null || _endDate != null || _selectedCategory != null)
            _buildActiveFiltersBar(),
          Expanded(
            child: filteredExpenses.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.money_off, size: 64, color: Colors.grey[300]),
                        const SizedBox(height: 16),
                        Text(l10n.translate('no_expenses') ?? 'No expenses found'),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(8),
                    itemCount: filteredExpenses.length + (expenseProvider.hasMoreExpenses ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == filteredExpenses.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final expense = filteredExpenses[index];
                      return _buildExpenseTile(context, expense, currency);
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: context.watch<PermissionProvider>().canModifyData ? FloatingActionButton(
        onPressed: () => _showExpenseDialog(context),
        child: const Icon(Icons.add),
      ) : null,
    );
  }

  Widget _buildSummaryCard(BuildContext context, double total, String currency) {
    final l10n = context.read<L10nProvider>();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.red.shade700, Colors.red.shade400],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.red.withOpacity(0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.translate('total').toUpperCase(),
            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Text(
            '${total.toStringAsFixed(2)} $currency',
            style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFiltersBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 16, color: Colors.blue),
          const SizedBox(width: 8),
          const Text('Filters active', style: TextStyle(fontSize: 12, color: Colors.blue)),
          const Spacer(),
          TextButton(
            onPressed: () {
              setState(() {
                _startDate = null;
                _endDate = null;
                _selectedCategory = null;
              });
            },
            child: const Text('Clear All', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildExpenseTile(BuildContext context, Expense expense, String currency) {
    final l10n = context.read<L10nProvider>();
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: _getCategoryColor(expense.category).withOpacity(0.1),
          child: Icon(_getCategoryIcon(expense.category), color: _getCategoryColor(expense.category)),
        ),
        title: Text(expense.description, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.translate(expense.category.name.toLowerCase())),
            Text(DateFormat('yyyy-MM-dd').format(expense.date), style: const TextStyle(fontSize: 12, color: Colors.grey)),
            if (expense.department != null)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Text(
                  expense.department!,
                  style: TextStyle(fontSize: 10, color: Colors.blue.shade800, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
        trailing: Text(
          '${expense.amount.toStringAsFixed(2)} $currency',
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
        ),
        onTap: context.read<PermissionProvider>().canModifyData ? () => _showExpenseDialog(context, existingExpense: expense) : null,
        onLongPress: context.read<PermissionProvider>().canModifyData ? () => _confirmDelete(context, expense) : null,
      ),
    );
  }

  void _showFilterDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Filter Expenses'),
        content: StatefulBuilder(
          builder: (context, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('Category'),
                trailing: DropdownButton<ExpenseCategory>(
                  value: _selectedCategory,
                  hint: const Text('All'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All')),
                    ...ExpenseCategory.values.map((c) => DropdownMenuItem(
                      value: c,
                      child: Text(context.read<L10nProvider>().translate(c.name.toLowerCase())),
                    )),
                  ],
                  onChanged: (val) => setState(() => _selectedCategory = val),
                ),
              ),
              const Divider(),
              ListTile(
                title: const Text('Start Date'),
                subtitle: Text(_startDate == null ? 'Not set' : DateFormat('yyyy-MM-dd').format(_startDate!)),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: _startDate ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (date != null) setState(() => _startDate = date);
                },
              ),
              ListTile(
                title: const Text('End Date'),
                subtitle: Text(_endDate == null ? 'Not set' : DateFormat('yyyy-MM-dd').format(_endDate!)),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: _endDate ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (date != null) setState(() => _endDate = date);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ElevatedButton(
            onPressed: () {
              this.setState(() {});
              Navigator.pop(ctx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  void _showExpenseDialog(BuildContext context, {Expense? existingExpense}) {
    final l10n = context.read<L10nProvider>();
    final descController = TextEditingController(text: existingExpense?.description ?? '');
    final amountController = TextEditingController(text: existingExpense?.amount.toString() ?? '');
    final notesController = TextEditingController(text: existingExpense?.notes ?? '');
     ExpenseCategory selectedCat = existingExpense?.category ?? ExpenseCategory.other;
     PaymentMethod selectedPay = existingExpense?.paymentMethod ?? PaymentMethod.cash;
     String? selectedDept = existingExpense?.department;
     DateTime selectedDate = existingExpense?.date ?? DateTime.now();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existingExpense == null ? l10n.translate('add_expense') : l10n.translate('edit_expense')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: descController,
                decoration: InputDecoration(labelText: l10n.translate('description')),
              ),
              TextField(
                controller: amountController,
                decoration: InputDecoration(labelText: l10n.translate('amount')),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<ExpenseCategory>(
                value: selectedCat,
                decoration: InputDecoration(labelText: l10n.translate('category')),
                items: ExpenseCategory.values.map((c) => DropdownMenuItem(
                  value: c,
                  child: Text(l10n.translate(c.name.toLowerCase())),
                )).toList(),
                onChanged: (val) => selectedCat = val!,
              ),
              DropdownButtonFormField<PaymentMethod>(
                value: selectedPay,
                decoration: InputDecoration(labelText: l10n.translate('payment_method')),
                items: PaymentMethod.values.map((p) => DropdownMenuItem(
                  value: p,
                  child: Text(l10n.translate(p.name.toLowerCase())),
                )).toList(),
                 onChanged: (val) => selectedPay = val!,
               ),
               const SizedBox(height: 16),
               DropdownButtonFormField<String>(
                 value: selectedDept,
                 decoration: const InputDecoration(labelText: 'Department (Optional)'),
                 items: ['Clinic', 'Pharmacy', 'Laboratory', 'X-Ray'].map((d) => DropdownMenuItem(
                   value: d,
                   child: Text(d),
                 )).toList(),
                 onChanged: (val) => selectedDept = val,
               ),
               const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.translate('date')),
                subtitle: StatefulBuilder(
                  builder: (context, setState) => Text(DateFormat('yyyy-MM-dd').format(selectedDate)),
                ),
                trailing: const Icon(Icons.calendar_today),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: selectedDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (date != null) {
                    selectedDate = date;
                    (ctx as Element).markNeedsBuild();
                  }
                },
              ),
              TextField(
                controller: notesController,
                decoration: InputDecoration(labelText: l10n.translate('notes')),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              if (descController.text.isEmpty || amountController.text.isEmpty) return;
              
              final expense = existingExpense == null
                  ? Expense.create(
                      description: descController.text,
                      amount: double.tryParse(amountController.text) ?? 0,
                      date: selectedDate,
                      category: selectedCat,
                      paymentMethod: selectedPay,
                       notes: notesController.text,
                       department: selectedDept,
                     )
                  : existingExpense.copyWith(
                      description: descController.text,
                      amount: double.tryParse(amountController.text) ?? 0,
                      date: selectedDate,
                      category: selectedCat,
                      paymentMethod: selectedPay,
                      notes: notesController.text,
                      department: selectedDept,
                     );

              if (existingExpense == null) {
                context.read<ExpenseProvider>().addExpense(expense);
              } else {
                context.read<ExpenseProvider>().updateExpense(expense);
              }
              Navigator.pop(ctx);
            } : null,
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, Expense expense) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Expense'),
        content: const Text('Are you sure you want to delete this expense?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<ExpenseProvider>().deleteExpense(expense.id);
              Navigator.pop(ctx);
            } : null,
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _printReport(BuildContext context, List<Expense> expenses, double total) async {
    final l10n = context.read<L10nProvider>();
    final clinic = context.read<ClinicProvider>();
    final pdf = pw.Document();
    final currency = l10n.currencySymbol;

    final theme = await PdfUtils.getPdfTheme();

    final pw.MemoryImage? headerLogo = clinic.headerLogoPath != null && File(clinic.headerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.headerLogoPath!).readAsBytesSync())
        : null;

    final pw.MemoryImage? footerLogo = clinic.footerLogoPath != null && File(clinic.footerLogoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.footerLogoPath!).readAsBytesSync())
        : null;

    final bool isArabic = l10n.isArabic;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: _selectedFormat,
        theme: theme,
        // Always ltr: PdfUtils.reshape() already reverses Arabic runs itself for an ltr
        // container (see its doc comment) — pairing that with an rtl page direction here
        // double-reverses the text, which is what made Arabic PDFs render backwards.
        textDirection: pw.TextDirection.ltr,
        margin: const pw.EdgeInsets.all(32),
        header: (pw.Context context) => _includeHeader ? pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (_includeLogo && headerLogo != null) pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 15),
              child: pw.Image(headerLogo, width: double.infinity, height: _selectedFormat == PdfPageFormat.a4 ? 60 : 45, fit: pw.BoxFit.contain, alignment: pw.Alignment.center),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(PdfUtils.reshape(clinic.name, reverse: isArabic), style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                if (clinic.address.isNotEmpty) pw.Text(PdfUtils.reshape(clinic.address, reverse: isArabic), style: const pw.TextStyle(fontSize: 10)),
                pw.Text(PdfUtils.reshape('Phone: ${clinic.phone} | Email: ${clinic.email}', reverse: isArabic), style: const pw.TextStyle(fontSize: 10)),
                pw.SizedBox(height: 10),
                pw.Text(PdfUtils.reshape(l10n.translate('expense_report'), reverse: isArabic).toUpperCase(), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
                pw.Text(DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()), style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
            pw.Divider(thickness: 2, color: PdfColors.blue900),
            pw.SizedBox(height: 10),
          ],
        ) : pw.SizedBox(),
        footer: (pw.Context context) => pw.Column(
          children: [
            if (_includeFooter) ...[
              if (_includeLogo && footerLogo != null) pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 5),
                child: pw.Image(footerLogo, width: double.infinity, height: _selectedFormat == PdfPageFormat.a4 ? 40 : 30, fit: pw.BoxFit.contain, alignment: pw.Alignment.center),
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  if (clinic.facebook.isNotEmpty) _socialItem(clinic.facebook, isArabic),
                  if (clinic.instagram.isNotEmpty) _socialItem(clinic.instagram, isArabic),
                  if (clinic.whatsapp.isNotEmpty) _socialItem(clinic.whatsapp, isArabic),
                  if (clinic.website.isNotEmpty) _socialItem(clinic.website, isArabic),
                ],
              ),
            ],
            pw.SizedBox(height: 5),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Text('Page ${context.pageNumber} of ${context.pagesCount}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey)),
              ],
            ),
          ],
        ),
        build: (pw.Context context) => [
          pw.SizedBox(height: 10),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('${l10n.translate('total')}:', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
              pw.Text('${total.toStringAsFixed(2)} $currency', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.red)),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: [
              PdfUtils.reshape(l10n.translate('description'), reverse: isArabic),
              PdfUtils.reshape(l10n.translate('category'), reverse: isArabic),
              PdfUtils.reshape(l10n.translate('date'), reverse: isArabic),
              PdfUtils.reshape(l10n.translate('payment_method'), reverse: isArabic),
              PdfUtils.reshape(l10n.translate('amount'), reverse: isArabic)
            ],
            data: expenses.map((e) => [
              PdfUtils.reshape(e.description, reverse: isArabic),
              PdfUtils.reshape(l10n.translate(e.category.name.toLowerCase()), reverse: isArabic),
              DateFormat('yyyy-MM-dd').format(e.date),
              PdfUtils.reshape(l10n.translate(e.paymentMethod.name.toLowerCase()), reverse: isArabic),
              '${e.amount.toStringAsFixed(2)}',
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {4: pw.Alignment.centerRight},
          ),
        ],
      ),
    );

    await AppPrinting.layoutPdf(onLayout: (PdfPageFormat format) async => pdf.save(), name: 'Expense_Report_${DateFormat('yyyyMMdd').format(DateTime.now())}');
  }

  pw.Widget _socialItem(String text, bool isArabic) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5),
      child: pw.Text(PdfUtils.reshape(text, reverse: isArabic), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
    );
  }

  void _showReportSettingsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Report Branding Settings'),
        content: StatefulBuilder(
          builder: (context, setDialogState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                title: const Text('Include Logo'),
                value: _includeLogo,
                onChanged: (v) {
                  setDialogState(() => _includeLogo = v!);
                  setState(() => _includeLogo = v!);
                  _saveReportPreference('includeLogo', v!);
                },
              ),
              CheckboxListTile(
                title: const Text('Include Header'),
                value: _includeHeader,
                onChanged: (v) {
                  setDialogState(() => _includeHeader = v!);
                  setState(() => _includeHeader = v!);
                  _saveReportPreference('includeHeader', v!);
                },
              ),
              CheckboxListTile(
                title: const Text('Include Footer'),
                value: _includeFooter,
                onChanged: (v) {
                  setDialogState(() => _includeFooter = v!);
                  setState(() => _includeFooter = v!);
                  _saveReportPreference('includeFooter', v!);
                },
              ),
              const Divider(),
              const ListTile(title: Text('Paper Format', style: TextStyle(fontWeight: FontWeight.bold))),
              RadioListTile<PdfPageFormat>(
                title: const Text('A4'),
                value: PdfPageFormat.a4,
                groupValue: _selectedFormat,
                onChanged: (v) {
                  setDialogState(() => _selectedFormat = v!);
                  setState(() => _selectedFormat = v!);
                  _saveReportPreference('selectedFormat', 0);
                },
              ),
              RadioListTile<PdfPageFormat>(
                title: const Text('A5'),
                value: PdfPageFormat.a5,
                groupValue: _selectedFormat,
                onChanged: (v) {
                  setDialogState(() => _selectedFormat = v!);
                  setState(() => _selectedFormat = v!);
                  _saveReportPreference('selectedFormat', 1);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  IconData _getCategoryIcon(ExpenseCategory category) {
    switch (category) {
      case ExpenseCategory.rent: return Icons.home;
      case ExpenseCategory.utilities: return Icons.electric_bolt;
      case ExpenseCategory.salaries: return Icons.people;
      case ExpenseCategory.supplies: return Icons.medical_services;
      case ExpenseCategory.equipment: return Icons.build;
      case ExpenseCategory.marketing: return Icons.campaign;
      case ExpenseCategory.maintenance: return Icons.cleaning_services;
      case ExpenseCategory.taxes: return Icons.description;
      case ExpenseCategory.other: return Icons.more_horiz;
    }
  }

  Color _getCategoryColor(ExpenseCategory category) {
    switch (category) {
      case ExpenseCategory.rent: return Colors.blue;
      case ExpenseCategory.utilities: return Colors.orange;
      case ExpenseCategory.salaries: return Colors.green;
      case ExpenseCategory.supplies: return Colors.purple;
      case ExpenseCategory.equipment: return Colors.deepOrange;
      case ExpenseCategory.marketing: return Colors.pink;
      case ExpenseCategory.maintenance: return Colors.teal;
      case ExpenseCategory.taxes: return Colors.red;
      case ExpenseCategory.other: return Colors.grey;
    }
  }
}
