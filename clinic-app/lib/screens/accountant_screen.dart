import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/xray_provider.dart';
import '../providers/laboratory_provider.dart';
import '../models/xray_request.dart';
import '../models/lab_request.dart';
import '../providers/l10n_provider.dart';
import '../utils/currency_formatter.dart';
import '../utils/number_formatter.dart';
import '../providers/cost_provider.dart';
import '../providers/permission_provider.dart';
import '../utils/pdf_utils.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../providers/clinic_provider.dart';
import '../providers/printer_provider.dart';
import 'dart:io';
import 'dart:typed_data';
import '../utils/app_printing.dart';

class AccountantScreen extends StatefulWidget {
  const AccountantScreen({super.key});

  @override
  State<AccountantScreen> createState() => _AccountantScreenState();
}

class _AccountantScreenState extends State<AccountantScreen> {
  
  // Filtering state
  String _departmentFilter = 'all'; // 'all', 'xray', 'lab'
  String _dateFilterType = 'same_day'; // 'same_day', 'specific_day', 'range'
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  DateTime _specificDay = DateTime.now();

  // Print settings
  String _printFormat = 'Thermal';
  int _printCopies = 1;
  final TextEditingController _copiesController = TextEditingController();
  bool _settingsLoaded = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_settingsLoaded) {
      _loadPrintSettings();
      _settingsLoaded = true;
    }
  }

  void _loadPrintSettings() {
    final prefs = context.read<PermissionProvider>().currentUser?.preferences ?? {};
    setState(() {
      _printFormat = prefs['receipt_format'] ?? 'Thermal';
      _printCopies = prefs['receipt_copies'] ?? 1;
      _copiesController.text = _printCopies.toString();
    });
  }

  Future<void> _savePrintSettings() async {
    final permissionProvider = context.read<PermissionProvider>();
    final currentUser = permissionProvider.currentUser;
    if (currentUser == null) return;

    final updatedPrefs = Map<String, dynamic>.from(currentUser.preferences);
    updatedPrefs['receipt_format'] = _printFormat;
    updatedPrefs['receipt_copies'] = _printCopies;

    final updatedUser = currentUser.copyWith(preferences: updatedPrefs);
    await permissionProvider.updateUser(updatedUser);
  }

  @override
  void dispose() {
    _copiesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context);
    final permissions = context.watch<PermissionProvider>();
    final xrayProvider = context.watch<XRayProvider>();
    final labProvider = context.watch<LaboratoryProvider>();

    final allTabs = [
      {'title': l10n.translate('incoming') ?? 'Incoming', 'perm': 'acc_tabs_incoming', 'widget': _buildIncomingTab(context, xrayProvider, labProvider)},
      {'title': l10n.translate('pending_payments') ?? 'Pending Payments', 'perm': 'acc_tabs_pending', 'widget': _buildPendingList(context, xrayProvider, labProvider)},
      {'title': l10n.translate('completed_payments') ?? 'Completed Payments', 'perm': 'acc_tabs_completed', 'widget': _buildCompletedList(context, xrayProvider, labProvider)},
    ];

    final availableTabs = allTabs.where((tab) {
      if (!permissions.canAccess('cost')) return false;
      return permissions.canAccess(tab['perm'] as String);
    }).toList();

    if (availableTabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.translate('accountant_dashboard') ?? 'Accountant Dashboard')),
        body: Center(child: Text(l10n.translate('access_denied') ?? 'Access Denied')),
      );
    }

    return DefaultTabController(
      key: ValueKey(availableTabs.length),
      length: availableTabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.translate('accountant_dashboard') ?? 'Accountant Dashboard'),
          backgroundColor: Colors.teal,
          foregroundColor: Colors.white,
          bottom: TabBar(
            isScrollable: true,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: availableTabs.map((t) => Tab(text: t['title'] as String)).toList(),
          ),
        ),
        body: TabBarView(
          children: availableTabs.map((t) => t['widget'] as Widget).toList(),
        ),
      ),
    );
  }

Widget _buildIncomingTab(BuildContext context, XRayProvider xrayProvider, LaboratoryProvider labProvider) {
  final l10n = Provider.of<L10nProvider>(context);

  // Get all requests sent to accountant (UNFILTERED by provider-level filterDate)
  final allXray = [...xrayProvider.allPendingRequests, ...xrayProvider.allCompletedRequests]
      .where((r) => r.sentToAccountant)
      .toList();
  final allLab = [...labProvider.allPendingRequests, ...labProvider.allCompletedRequests]
      .where((r) => r.sentToAccountant)
      .toList();

  List<dynamic> filteredRequests = [];

  // Filter by department
  if (_departmentFilter == 'all' || _departmentFilter == 'xray') {
    filteredRequests.addAll(allXray);
  }
  if (_departmentFilter == 'all' || _departmentFilter == 'lab') {
    filteredRequests.addAll(allLab);
  }

  // Filter by date
  filteredRequests = filteredRequests.where((r) {
    DateTime date = r is XRayRequest 
        ? (r.sentToAccountantDate ?? r.date) 
        : ((r as LabRequest).sentToAccountantDate ?? r.date);
    
    if (_dateFilterType == 'same_day') {
      final now = DateTime.now();
      return date.year == now.year && date.month == now.month && date.day == now.day;
    } else if (_dateFilterType == 'specific_day') {
      return date.year == _specificDay.year && date.month == _specificDay.month && date.day == _specificDay.day;
    } else if (_dateFilterType == 'range') {
      final start = DateTime(_startDate.year, _startDate.month, _startDate.day, 0, 0, 0);
      final end = DateTime(_endDate.year, _endDate.month, _endDate.day, 23, 59, 59);
      return date.isAfter(start) && date.isBefore(end);
    }
    return true;
  }).toList();

  filteredRequests.sort((a, b) {
    DateTime dateA = a is XRayRequest 
        ? (a.sentToAccountantDate ?? a.date) 
        : ((a as LabRequest).sentToAccountantDate ?? a.date);
    DateTime dateB = b is XRayRequest 
        ? (b.sentToAccountantDate ?? b.date) 
        : ((b as LabRequest).sentToAccountantDate ?? b.date);
    return dateB.compareTo(dateA); // Newest first
  });

  return Column(
    children: [
      _buildFilterSection(context, l10n),
      Expanded(
        child: filteredRequests.isEmpty
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.filter_list_off, size: 64, color: Colors.grey.shade300),
                    const SizedBox(height: 16),
                    Text(l10n.translate('no_results') ?? 'No results found'),
                  ],
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: filteredRequests.length,
                itemBuilder: (context, index) {
                  final item = filteredRequests[index];
                  bool isCompleted = (item is XRayRequest) ? item.paymentStatus == 'paid' : (item as LabRequest).paymentStatus == 'paid';
                  return _buildPaymentCard(context, item, isCompleted: isCompleted);
                },
              ),
      ),
    ],
  );
}

Widget _buildFilterSection(BuildContext context, L10nProvider l10n) {
  return Container(
    padding: const EdgeInsets.all(16),
    color: Colors.grey.shade100,
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _departmentFilter,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.translate('select_department') ?? 'Select Department',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: const OutlineInputBorder(),
                  fillColor: Colors.white,
                  filled: true,
                ),
                items: [
                  DropdownMenuItem(value: 'all', child: Text(l10n.translate('all_departments') ?? 'All Departments')),
                  DropdownMenuItem(value: 'xray', child: Text(l10n.translate('xray_requests') ?? 'X-Ray')),
                  DropdownMenuItem(value: 'lab', child: Text(l10n.translate('lab_requests') ?? 'Laboratory')),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _departmentFilter = val);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _dateFilterType,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.translate('filter_by_date') ?? 'Filter by Date',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: const OutlineInputBorder(),
                  fillColor: Colors.white,
                  filled: true,
                ),
                items: [
                  DropdownMenuItem(value: 'same_day', child: Text(l10n.translate('same_day') ?? 'Same Day')),
                  DropdownMenuItem(value: 'specific_day', child: Text(l10n.translate('specific_day') ?? 'Specific Day')),
                  DropdownMenuItem(value: 'range', child: Text(l10n.translate('date_to_date') ?? 'Date to Date')),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _dateFilterType = val);
                },
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              onPressed: () => _printIncomingReport(context),
              icon: const Icon(Icons.print, color: Colors.teal),
              tooltip: l10n.translate('print_report') ?? 'Print Report',
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                padding: const EdgeInsets.all(12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                side: BorderSide(color: Colors.teal.shade200),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Print Settings Row
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.teal.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.teal.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.print, color: Colors.teal.shade700, size: 20),
              const SizedBox(width: 8),
              Text(
                l10n.translate('receipt_settings') ?? 'Receipt Settings',
                style: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal.shade700),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _printFormat,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.translate('print_format') ?? 'Format',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: const OutlineInputBorder(),
                    fillColor: Colors.white,
                    filled: true,
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(value: 'Thermal', child: Text(l10n.translate('thermal') ?? 'Thermal')),
                    DropdownMenuItem(value: 'A4', child: Text(l10n.translate('a4_a5') ?? 'A4/A5')),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _printFormat = val);
                      _savePrintSettings();
                    }
                  },
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 100,
                child: TextField(
                  controller: _copiesController,
                  decoration: InputDecoration(
                    labelText: l10n.translate('print_copies') ?? 'Copies',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: const OutlineInputBorder(),
                    fillColor: Colors.white,
                    filled: true,
                    isDense: true,
                  ),
                  keyboardType: TextInputType.number,
                  onChanged: (val) {
                    final copies = int.tryParse(val) ?? 1;
                    if (copies > 0 && copies <= 10) {
                      setState(() => _printCopies = copies);
                      _savePrintSettings();
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        if (_dateFilterType != 'same_day') ...[
          const SizedBox(height: 12),
          if (_dateFilterType == 'specific_day')
            InkWell(
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _specificDay,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 1)),
                );
                if (date != null) setState(() => _specificDay = date);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.translate('specific_day') ?? 'Specific Day',
                  border: const OutlineInputBorder(),
                  fillColor: Colors.white,
                  filled: true,
                  suffixIcon: const Icon(Icons.calendar_today),
                ),
                child: Text(DateFormat('yyyy-MM-dd').format(_specificDay)),
              ),
            ),
          if (_dateFilterType == 'range')
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _startDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                      );
                      if (date != null) setState(() => _startDate = date);
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: l10n.translate('start_date') ?? 'Start Date',
                        border: const OutlineInputBorder(),
                        fillColor: Colors.white,
                        filled: true,
                      ),
                      child: Text(DateFormat('yyyy-MM-dd').format(_startDate)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _endDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                      );
                      if (date != null) setState(() => _endDate = date);
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: l10n.translate('end_date') ?? 'End Date',
                        border: const OutlineInputBorder(),
                        fillColor: Colors.white,
                        filled: true,
                      ),
                      child: Text(DateFormat('yyyy-MM-dd').format(_endDate)),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ],
    ),
  );
  }
  

  Widget _buildPendingList(BuildContext context, XRayProvider xrayProvider, LaboratoryProvider labProvider) {
    // Combining lists. Note: XRayProvider usually splits pending/completed by clinical status. 
    // Payment status is separate. 
    // Let's get ALL requests that are sentToAccountant and not paid.
    // But XRayProvider only exposes pendingRequests and completedRequests (which is filtered by clinical status).
    // Accessing underlying data might be needed, but 'completedRequests' + 'pendingRequests' covers all.
    
    final allXray = [...xrayProvider.allPendingRequests, ...xrayProvider.allCompletedRequests];
    final pendingXrayPayments = allXray.where((r) => r.sentToAccountant && r.paymentStatus != 'paid').toList();

    final allLab = [...labProvider.allPendingRequests, ...labProvider.allCompletedRequests];
    final pendingLabPayments = allLab.where((r) => r.sentToAccountant && r.paymentStatus != 'paid').toList();

    final allPending = [...pendingXrayPayments, ...pendingLabPayments];
    allPending.sort((a, b) {
      DateTime dateA = a is XRayRequest ? a.date : (a as LabRequest).date;
      DateTime dateB = b is XRayRequest ? b.date : (b as LabRequest).date;
      return dateB.compareTo(dateA); // Newest first
    });

    final l10n = Provider.of<L10nProvider>(context);

    if (allPending.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.payments_outlined, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(Provider.of<L10nProvider>(context).translate('no_pending_payments') ?? 'No pending payments'),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Print Settings Section
        Container(
          padding: const EdgeInsets.all(16),
          color: Colors.grey.shade100,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.teal.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.teal.shade200),
            ),
            child: Row(
              children: [
                Icon(Icons.print, color: Colors.teal.shade700, size: 20),
                const SizedBox(width: 8),
                Text(
                  l10n.translate('receipt_settings') ?? 'Receipt Settings',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal.shade700),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _printFormat,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.translate('print_format') ?? 'Format',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      border: const OutlineInputBorder(),
                      fillColor: Colors.white,
                      filled: true,
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(value: 'Thermal', child: Text(l10n.translate('thermal') ?? 'Thermal')),
                      DropdownMenuItem(value: 'A4', child: Text(l10n.translate('a4_a5') ?? 'A4/A5')),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _printFormat = val);
                        _savePrintSettings();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 100,
                  child: TextField(
                    controller: _copiesController,
                    decoration: InputDecoration(
                      labelText: l10n.translate('print_copies') ?? 'Copies',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      border: const OutlineInputBorder(),
                      fillColor: Colors.white,
                      filled: true,
                      isDense: true,
                    ),
                    keyboardType: TextInputType.number,
                    onChanged: (val) {
                      final copies = int.tryParse(val) ?? 1;
                      if (copies > 0 && copies <= 10) {
                        setState(() => _printCopies = copies);
                        _savePrintSettings();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        // Pending Payments List
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: allPending.length,
            itemBuilder: (context, index) {
              final item = allPending[index];
              return _buildPaymentCard(context, item);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedList(BuildContext context, XRayProvider xrayProvider, LaboratoryProvider labProvider) {
    final allXray = [...xrayProvider.allPendingRequests, ...xrayProvider.allCompletedRequests];
    final completedXrayPayments = allXray.where((r) => r.sentToAccountant && r.paymentStatus == 'paid').toList();

    final allLab = [...labProvider.allPendingRequests, ...labProvider.allCompletedRequests];
    final completedLabPayments = allLab.where((r) => r.sentToAccountant && r.paymentStatus == 'paid').toList();

    final allCompleted = [...completedXrayPayments, ...completedLabPayments];
    allCompleted.sort((a, b) {
      DateTime dateA = a is XRayRequest ? a.date : (a as LabRequest).date;
      DateTime dateB = b is XRayRequest ? b.date : (b as LabRequest).date;
      return dateB.compareTo(dateA);
    });

    if (allCompleted.isEmpty) {
      return Center(child: Text(Provider.of<L10nProvider>(context).translate('no_completed_payments') ?? 'No completed payments'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: allCompleted.length,
      itemBuilder: (context, index) {
        final item = allCompleted[index];
        return _buildPaymentCard(context, item, isCompleted: true);
      },
    );
  }

  Widget _buildPaymentCard(BuildContext context, dynamic item, {bool isCompleted = false}) {
    final isXray = item is XRayRequest;
    final String type = isXray ? 'X-Ray' : 'Laboratory';
    final String patientName = isXray ? (item as XRayRequest).patientName : (item as LabRequest).patientName;
    final double price = isXray ? (item as XRayRequest).totalPrice : (item as LabRequest).totalPrice;
    final double basePrice = isXray ? (item as XRayRequest).basePrice : (item as LabRequest).basePrice;
    final double discount = isXray ? (item as XRayRequest).discount : (item as LabRequest).discount;
    final String details = isXray ? (item as XRayRequest).xrayTypeName : '${(item as LabRequest).testIds.length} Tests';
    final DateTime date = isXray ? (item as XRayRequest).date : (item as LabRequest).date;
    final String currentStatus = isXray ? (item as XRayRequest).paymentStatus : (item as LabRequest).paymentStatus;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.0), // Reduced from 16
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(patientName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: isXray ? Colors.indigo.shade50 : Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: isXray ? Colors.indigo.shade200 : Colors.blue.shade200),
                  ),
                  child: Text(type, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isXray ? Colors.indigo : Colors.blue)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$details'),
                      if (discount > 0)
                        Text(
                          '${Provider.of<L10nProvider>(context).translate("base_price") ?? "Base"}: \$${formatCurrency(basePrice)} | -${Provider.of<L10nProvider>(context).translate("discount") ?? "Discount"}: \$${formatCurrency(discount)}',
                          style: const TextStyle(fontSize: 10, color: Colors.grey, fontStyle: FontStyle.italic),
                        ),
                    ],
                  ),
                ),
                Text('\$${formatCurrency(price)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green)),
              ],
            ),
            const SizedBox(height: 4),
            Text(DateFormat('MMM dd, yyyy HH:mm').format(date), style: const TextStyle(color: Colors.grey, fontSize: 12)),
            if (currentStatus == 'partial') ...[
              const SizedBox(height: 4),
              Text(
                Provider.of<L10nProvider>(context).translate('partially_paid') ?? 'Partially Paid',
                style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ],
            
            if (!isCompleted) ...[
              const Divider(height: 16),
              Row(
                children: [
                   if (currentStatus != 'partial')
                    Expanded(
                      child: SizedBox(
                        height: 32,
                        child: OutlinedButton(
                          onPressed: () {
                            _showPaymentDialog(context, item, 'partial');
                          },
                          style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                          child: Text(Provider.of<L10nProvider>(context).translate('mark_partial') ?? 'Partial Pay', style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                    ),
                  if (currentStatus != 'partial') const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 32,
                      child: ElevatedButton(
                        onPressed: () {
                           _showPaymentDialog(context, item, 'paid');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal, 
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.zero,
                        ),
                        child: Text(Provider.of<L10nProvider>(context).translate('mark_paid') ?? 'Mark Paid', style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: 12),
            Center(
              child: OutlinedButton.icon(
                onPressed: () => _printReceipt(context, item),
                icon: const Icon(Icons.print, size: 14),
                label: Text(Provider.of<L10nProvider>(context).translate('print_receipt') ?? 'Receipt', style: const TextStyle(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  minimumSize: const Size(0, 30),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPaymentDialog(BuildContext context, dynamic item, String status) async {
    final isXray = item is XRayRequest;
    final double totalPrice = isXray ? (item as XRayRequest).totalPrice : (item as LabRequest).totalPrice;
    final double? currentPaid = isXray ? (item as XRayRequest).paidAmount : (item as LabRequest).paidAmount;
    
    final TextEditingController amountController = TextEditingController(
      text: status == 'paid' ? formatCurrency(totalPrice - (currentPaid ?? 0)) : '',
    );

    return showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(scrollable: true, 
          title: Text(status == 'paid' 
            ? (Provider.of<L10nProvider>(context).translate('confirm_full_payment') ?? 'Confirm Full Payment') 
            : (Provider.of<L10nProvider>(context).translate('enter_partial_payment') ?? 'Enter Partial Payment')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${Provider.of<L10nProvider>(context).translate('total_price_label') ?? 'Total Price'}: \$${formatCurrency(totalPrice)}'),
              if (currentPaid != null && currentPaid > 0)
                Text('${Provider.of<L10nProvider>(context).translate('already_paid') ?? 'Already Paid'}: \$${formatCurrency(currentPaid)}'),
              const SizedBox(height: 16),
              TextField(
                controller: amountController,
                inputFormatters: [CurrencyInputFormatter()],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: Provider.of<L10nProvider>(context).translate('amount') ?? 'Amount',
                  border: const OutlineInputBorder(),
                  prefixText: '\$',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(Provider.of<L10nProvider>(context).translate('cancel') ?? 'Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final amount = CurrencyInputFormatter.parse(amountController.text);
                
                // For partial, we add to existing. For paid, we generally just mark paid but tracking total is good.
                // Simplified: Just update the total paid amount record.
                // Actually, if 'partial', we usually just want to ADD a payment. 
                // But the model just has `paidAmount`. Let's assume the user enters the TOTAL amount paid so far, or just increment?
                // Let's implement as: Enter the amount being paid NOW.
                // And we update paidAmount = currentPaid + newAmount.
                
                final double finalPaidAmount = (currentPaid ?? 0) + amount;
                
                _updateStatus(context, item, status, amount: finalPaidAmount);
                Navigator.pop(context);
              },
              child: Text(Provider.of<L10nProvider>(context).translate('confirm') ?? 'Confirm'),
            ),
          ],
        );
      },
    );
  }

  void _updateStatus(BuildContext context, dynamic item, String status, {double? amount}) {
    final isXray = item is XRayRequest;
    final String patientName = isXray ? (item as XRayRequest).patientName : (item as LabRequest).patientName;
    final double totalPrice = isXray ? (item as XRayRequest).totalPrice : (item as LabRequest).totalPrice;
    
    if (item is XRayRequest) {
      context.read<XRayProvider>().updatePaymentStatus(item, status, amount: amount);
    } else if (item is LabRequest) {
      context.read<LaboratoryProvider>().updatePaymentStatus(item, status, amount: amount);
    }

    // Show success message and auto-print if payment is made
    if (status == 'paid' || status == 'partial') {
      // Auto-print receipt
      _printReceipt(context, item, paidAmount: amount);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(status == 'paid' 
            ? (Provider.of<L10nProvider>(context, listen: false).translate('payment_completed') ?? 'Payment completed - Receipt printing...')
            : (Provider.of<L10nProvider>(context, listen: false).translate('payment_updated') ?? 'Payment updated - Receipt printing...')),
          backgroundColor: status == 'paid' ? Colors.green : Colors.blue,
        ),
      );
    }
  }

  Future<void> _printReceipt(BuildContext context, dynamic item, {double? paidAmount}) async {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final currency = Provider.of<CostProvider>(context, listen: false).currency;
    final isXray = item is XRayRequest;
    
    final String patientName = isXray ? (item as XRayRequest).patientName : (item as LabRequest).patientName;
    final String serviceName = isXray ? 'X-Ray: ${(item as XRayRequest).xrayTypeName}' : 'Laboratory: ${(item as LabRequest).testIds.length} Tests';
    final double totalAmount = isXray ? (item as XRayRequest).totalPrice : (item as LabRequest).totalPrice;
    final double paid = paidAmount ?? (isXray ? ((item as XRayRequest).paidAmount ?? 0) : ((item as LabRequest).paidAmount ?? 0));
    final DateTime date = isXray ? (item as XRayRequest).date : (item as LabRequest).date;

    // Get clinic info
    final clinicProvider = context.read<ClinicProvider>();
    final clinicName = clinicProvider.name;
    final clinicAddress = clinicProvider.address;
    final clinicPhone = clinicProvider.phone;
    
    pw.MemoryImage? logoImage;
    if (clinicProvider.logoPath != null) {
      final file = File(clinicProvider.logoPath!);
      if (await file.exists()) {
        try {
          logoImage = pw.MemoryImage(await file.readAsBytes());
        } catch (e) {
          debugPrint('Error loading clinic logo for PDF: $e');
        }
      }
    }

    // Get settings (prefer local UI state, fallback to stored prefs if UI defaults are used)
    final prefs = context.read<PermissionProvider>().currentUser?.preferences ?? {};
    String? format = _printFormat;
    int copies = _printCopies;

    // If no format in preferences, show dialog
    if (format == null) {
      format = await showDialog<String>(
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
    }

    if (format == null) return;

    try {
      final pdf = await PdfUtils.buildAccountantReceipt(
        patientName: patientName,
        serviceName: serviceName,
        totalAmount: totalAmount,
        paidAmount: paid,
        date: date,
        currency: currency,
        isArabic: l10n.isArabic,
        isA4: format == 'A4',
        clinicName: clinicName,
        clinicAddress: clinicAddress,
        clinicPhone: clinicPhone,
        logo: logoImage,
      );

      final bytes = await pdf.save();

      // Silent Printing Logic
      final bool silentThermal = prefs['silent_thermal'] ?? true; // Default to true if format is Thermal
      final bool silentA4 = prefs['silent_a4'] ?? false;
      final String? a4PrinterName = prefs['a4_printer_name'];

      if (format == 'Thermal') {
        final printerProvider = context.read<PrinterProvider>();
        // Auto-connect if not connected
        if (!printerProvider.isConnected) {
          await printerProvider.autoConnect();
        }

        if (printerProvider.isConnected) {
          final images = <Uint8List>[];
          await for (var page in Printing.raster(bytes, pages: [0], dpi: 200)) {
            images.add(await page.toPng());
          }
          
          for (int i = 0; i < copies; i++) {
            for (var img in images) {
              await printerProvider.printReceiptImage(img);
            }
          }
          return;
        } else {
          debugPrint('Thermal printing fallback: Printer not connected after autoConnect');
          // Fallback to layoutPdf
        }
      } else if (format == 'A4' || format == 'A5') {
        // Direct print to default or specified printer
        try {
          final printers = await Printing.listPrinters();
          Printer? targetPrinter;
          
          if (a4PrinterName != null) {
            try {
              targetPrinter = printers.firstWhere((p) => p.name == a4PrinterName);
            } catch (_) {}
          }
          
          // If no specific printer or not found, try to find default
          targetPrinter ??= printers.firstWhere((p) => p.isDefault, orElse: () => printers.isNotEmpty ? printers.first : throw Exception('No printers found'));

          if (targetPrinter != null) {
            for (int i = 0; i < copies; i++) {
              await Printing.directPrintPdf(
                printer: targetPrinter,
                onLayout: (PdfPageFormat f) async => bytes,
              );
            }
            return;
          }
        } catch (e) {
          debugPrint('Direct A4 print failed, falling back to dialog: $e');
        }
      }

      for (int i = 0; i < copies; i++) {
        await AppPrinting.layoutPdf(onLayout: (PdfPageFormat f) async => bytes);
      }
    } catch (e, stack) {
      debugPrint('CRITICAL Error printing receipt: $e');
      debugPrint('Stack Trace: $stack');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.isArabic ? 'فشل الطباعة: $e' : 'Print Failed: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  Future<void> _printIncomingReport(BuildContext context) async {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    
    try {
      final xrayProvider = context.read<XRayProvider>();
      final labProvider = context.read<LaboratoryProvider>();
      final currency = context.read<CostProvider>().currency;

      // DATA COLLECTION LOGIC (RESTORED)
      final allXray = [...xrayProvider.pendingRequests, ...xrayProvider.completedRequests]
          .where((r) => r.sentToAccountant).toList();
      final allLab = [...labProvider.pendingRequests, ...labProvider.completedRequests]
          .where((r) => r.sentToAccountant).toList();

      List<dynamic> filtered = [];
      if (_departmentFilter == 'all' || _departmentFilter == 'xray') filtered.addAll(allXray);
      if (_departmentFilter == 'all' || _departmentFilter == 'lab') filtered.addAll(allLab);

      filtered = filtered.where((r) {
        DateTime date = r is XRayRequest ? r.date : (r as LabRequest).date;
        if (_dateFilterType == 'same_day') {
          final now = DateTime.now();
          return date.year == now.year && date.month == now.month && date.day == now.day;
        } else if (_dateFilterType == 'specific_day') {
          return date.year == _specificDay.year && date.month == _specificDay.month && date.day == _specificDay.day;
        } else if (_dateFilterType == 'range') {
          final start = DateTime(_startDate.year, _startDate.month, _startDate.day, 0, 0, 0);
          final end = DateTime(_endDate.year, _endDate.month, _endDate.day, 23, 59, 59);
          return date.isAfter(start) && date.isBefore(end);
        }
        return true;
      }).toList();

      filtered.sort((a, b) {
        DateTime dateA = a is XRayRequest ? a.date : (a as LabRequest).date;
        DateTime dateB = b is XRayRequest ? b.date : (b as LabRequest).date;
        return dateB.compareTo(dateA);
      });

      if (filtered.isEmpty) {
        scaffoldMessenger.showSnackBar(
          SnackBar(content: Text(l10n.translate('no_results') ?? 'No results to print')),
        );
        return;
      }
      // END DATA COLLECTION

      // Get clinic info
      final clinicProvider = context.read<ClinicProvider>();
      final clinicName = clinicProvider.name;
      final clinicAddress = clinicProvider.address;
      final clinicPhone = clinicProvider.phone;
      
      pw.MemoryImage? logoImage;
      if (clinicProvider.logoPath != null) {
        final file = File(clinicProvider.logoPath!);
        if (await file.exists()) {
          try {
            logoImage = pw.MemoryImage(await file.readAsBytes());
          } catch (e) {
            debugPrint('Error loading clinic logo for PDF: $e');
          }
        }
      }

      final pdf = await PdfUtils.buildIncomingReport(
        requests: filtered,
        currency: currency,
        isArabic: l10n.isArabic,
        filterInfo: _getFilterInfo(l10n),
        clinicName: clinicName,
        clinicAddress: clinicAddress,
        clinicPhone: clinicPhone,
        logo: logoImage,
      );

      debugPrint('AccountantScreen: PDF Document built, saving...');
      final bytes = await pdf.save();
      debugPrint('AccountantScreen: PDF Bytes generated (${bytes.length} bytes), printing...');
      
      for (int i = 0; i < _printCopies; i++) {
        await AppPrinting.layoutPdf(onLayout: (PdfPageFormat f) async => bytes);
      }
    } catch (e, stack) {
      debugPrint('CRITICAL Error printing incoming report: $e');
      debugPrint('Stack Trace: $stack');
      if (scaffoldMessenger.mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(l10n.isArabic ? 'فشل طباعة التقرير: $e' : 'Report Print Failed: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
            action: SnackBarAction(
              label: l10n.isArabic ? 'تجاهل' : 'Dismiss',
              textColor: Colors.white,
              onPressed: () {},
            ),
          ),
        );
      }
    }
  }

  String _getFilterInfo(L10nProvider l10n) {
    String dept = _departmentFilter == 'all' 
        ? (l10n.translate('all_departments') ?? 'All')
        : (_departmentFilter == 'xray' ? (l10n.translate('xray_requests') ?? 'X-Ray') : (l10n.translate('lab_requests') ?? 'Lab'));
    
    String date = '';
    if (_dateFilterType == 'same_day') {
      date = DateFormat('yyyy-MM-dd').format(DateTime.now());
    } else if (_dateFilterType == 'specific_day') {
      date = DateFormat('yyyy-MM-dd').format(_specificDay);
    } else if (_dateFilterType == 'range') {
      date = '${DateFormat('yyyy-MM-dd').format(_startDate)} - ${DateFormat('yyyy-MM-dd').format(_endDate)}';
    }

    return '$dept | $date';
  }
}
