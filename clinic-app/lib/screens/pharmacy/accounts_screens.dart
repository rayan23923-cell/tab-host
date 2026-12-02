import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_accounts.dart';
import '../../models/pharmacy_customer.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'ph_strings.dart';

void _snack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
    content: Text(text),
  ));
}

Future<double?> _askAmount(BuildContext context, {required String title, String? label, double? initial, Widget? extra}) async {
  final ctrl = TextEditingController(text: initial == null || initial <= 0 ? '' : initial.toStringAsFixed(initial % 1 == 0 ? 0 : 2));
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [PhNumberFormatter()],
          decoration: InputDecoration(labelText: label ?? ph(ctx, 'payment_amount'), border: const OutlineInputBorder()),
        ),
        if (extra != null) ...[const SizedBox(height: 8), extra],
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
      ],
    ),
  );
  if (ok != true) return null;
  return phParseNum(ctrl.text);
}

// ============================================================================ supplier accounts

/// What the pharmacy owes each supplier ("حسابات الموردين").
class SupplierAccountsScreen extends StatefulWidget {
  const SupplierAccountsScreen({super.key});

  @override
  State<SupplierAccountsScreen> createState() => _SupplierAccountsScreenState();
}

class _SupplierAccountsScreenState extends State<SupplierAccountsScreen> {
  bool _owedOnly = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      await context.read<PharmacyProvider>().fetchSupplierAccounts();
      _error = null;
    } catch (e) {
      if (mounted) _error = phError(context, e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final list = pharmacy.supplierAccounts.where((a) => !_owedOnly || a.balance > 0).toList();
    final owed = pharmacy.supplierAccounts.fold<double>(0, (s, a) => s + (a.balance > 0 ? a.balance : 0));
    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'supplier_accounts'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Card(
            color: Colors.indigo.shade50,
            child: ListTile(
              leading: Icon(Icons.local_shipping, color: Colors.indigo.shade800),
              title: Text(ph(context, 'total_payable')),
              trailing: Text(phMoney(context, owed), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.indigo.shade900)),
            ),
          ),
          Row(children: [
            FilterChip(label: Text(ph(context, 'owed_only')), selected: _owedOnly, onSelected: (v) => setState(() => _owedOnly = v)),
          ]),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) Card(color: Colors.red.shade50, child: ListTile(leading: const Icon(Icons.cloud_off), title: Text(_error!))),
          if (!_loading && list.isEmpty && _error == null) Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(ph(context, 'no_suppliers'), textAlign: TextAlign.center))),
          for (final a in list)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: a.balance > 0 ? Colors.indigo.shade100 : Colors.green.shade50,
                  child: Icon(Icons.store, color: a.balance > 0 ? Colors.indigo.shade800 : Colors.green.shade700),
                ),
                title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text([
                  '${ph(context, 'credit_purchases')}: ${phMoney(context, a.creditPurchases)}',
                  if (a.lastActivity != null) DateFormat('yyyy-MM-dd').format(a.lastActivity!),
                ].join(' · ')),
                trailing: Text(
                  a.balance > 0 ? phMoney(context, a.balance) : ph(context, 'settled'),
                  style: TextStyle(fontWeight: FontWeight.bold, color: a.balance > 0 ? Colors.indigo.shade900 : Colors.green.shade700),
                ),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => SupplierStatementScreen(supplierId: a.supplierId, name: a.name)));
                  if (mounted) _load();
                },
              ),
            ),
        ]),
      ),
    );
  }
}

class SupplierStatementScreen extends StatefulWidget {
  final String supplierId;
  final String name;
  const SupplierStatementScreen({super.key, required this.supplierId, required this.name});

  @override
  State<SupplierStatementScreen> createState() => _SupplierStatementScreenState();
}

class _SupplierStatementScreenState extends State<SupplierStatementScreen> {
  SupplierAccount? _account;
  List<CustomerStatementEntry> _entries = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (a, entries) = await context.read<PharmacyProvider>().fetchSupplierStatement(widget.supplierId);
      if (!mounted) return;
      setState(() {
        _account = a;
        _entries = entries.reversed.toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = phError(context, e);
        });
      }
    }
  }

  Future<void> _pay() async {
    final a = _account;
    if (a == null) return;
    var method = 'cash';
    final amount = await _askAmount(
      context,
      title: ph(context, 'pay_supplier'),
      initial: a.balance,
      extra: StatefulBuilder(
        builder: (ctx, set) => Column(children: [
          RadioListTile<String>(dense: true, value: 'cash', groupValue: method, title: Text(ph(ctx, 'pay_from_drawer')), onChanged: (v) => set(() => method = v!)),
          RadioListTile<String>(dense: true, value: 'bank', groupValue: method, title: Text(ph(ctx, 'pay_bank')), onChanged: (v) => set(() => method = v!)),
        ]),
      ),
    );
    if (amount == null || amount <= 0 || !mounted) return;
    try {
      await context.read<PharmacyProvider>().addSupplierPayment(a.supplierId, amount, method: method);
      if (!mounted) return;
      _snack(context, ph(context, 'payment_saved'));
      await _load();
    } catch (e) {
      if (mounted) _snack(context, phError(context, e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _account;
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      floatingActionButton: a != null && a.balance > 0 && canEdit
          ? FloatingActionButton.extended(icon: const Icon(Icons.payments), label: Text(ph(context, 'pay_supplier')), onPressed: _pay)
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [
                    Card(
                      color: a!.balance > 0 ? Colors.indigo.shade50 : Colors.green.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(ph(context, 'balance'), style: TextStyle(color: Colors.grey.shade700)),
                          Text(phMoney(context, a.balance), style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: a.balance > 0 ? Colors.indigo.shade900 : Colors.green.shade800)),
                          Text('${ph(context, 'credit_purchases')}: ${phMoney(context, a.creditPurchases)} · ${ph(context, 'paid_total')}: ${phMoney(context, a.paid)}', style: const TextStyle(fontSize: 12)),
                          if (a.phone != null) Text('☎ ${a.phone}'),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(ph(context, 'statement'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (_entries.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(ph(context, 'nothing_here')))),
                    for (final e in _entries)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          e.type == 'payment' ? Icons.payments_outlined : Icons.local_shipping_outlined,
                          color: e.amount > 0 ? Colors.indigo.shade800 : e.amount < 0 ? Colors.green.shade700 : Colors.grey,
                        ),
                        title: Text([ph(context, 'st_${e.type}'), if (e.invoiceNumber != null) '#${e.invoiceNumber}'].join(' ')),
                        subtitle: Text(DateFormat('yyyy-MM-dd HH:mm').format(e.date)),
                        trailing: e.type == 'cash_purchase'
                            ? Text(phMoney(context, double.tryParse(e.note ?? '') ?? 0), style: const TextStyle(color: Colors.grey))
                            : Text(
                                '${e.amount > 0 ? '+' : '−'} ${phMoney(context, e.amount.abs())}',
                                style: TextStyle(fontWeight: FontWeight.bold, color: e.amount > 0 ? Colors.indigo.shade900 : Colors.green.shade700),
                              ),
                      ),
                  ]),
                ),
    );
  }
}

// ============================================================================ cash shift

/// Opening and closing the cash drawer's shift, with what the drawer should hold.
class ShiftScreen extends StatefulWidget {
  const ShiftScreen({super.key});

  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  PharmacyShift? _current;
  List<PharmacyShift> _history = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final pharmacy = context.read<PharmacyProvider>();
    try {
      final current = await pharmacy.fetchCurrentShift();
      final history = await pharmacy.fetchShifts();
      if (!mounted) return;
      setState(() {
        _current = current;
        _history = history.where((s) => !s.isOpen).toList();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '${ph(context, 'needs_server')}\n${phError(context, e)}');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open() async {
    final cash = await _askAmount(context, title: ph(context, 'open_shift'), label: ph(context, 'opening_cash'));
    if (cash == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<PharmacyProvider>().openShift(cash);
      await _load();
    } catch (e) {
      if (mounted) _snack(context, phError(context, e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _close(PharmacyShift s) async {
    final notes = TextEditingController();
    final counted = await _askAmount(
      context,
      title: ph(context, 'close_shift'),
      label: ph(context, 'counted_cash'),
      extra: TextField(controller: notes, decoration: InputDecoration(labelText: ph(context, 'notes'), border: const OutlineInputBorder())),
    );
    if (counted == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final closed = await context.read<PharmacyProvider>().closeShift(s.id, counted, notes: notes.text.trim().isEmpty ? null : notes.text.trim());
      if (!mounted) return;
      await showDialog(context: context, builder: (ctx) => AlertDialog(content: _ShiftCard(shift: closed), actions: [
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'ok'))),
      ]));
      await _load();
    } on StateError {
      if (mounted) _snack(context, ph(context, 'shift_wait_sync'), error: true);
    } catch (e) {
      if (mounted) _snack(context, phError(context, e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    final s = _current;
    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'shift'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (_loading || _busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(color: Colors.orange.shade50, child: ListTile(leading: const Icon(Icons.cloud_off, color: Colors.orange), title: Text(_error!)))
          else if (!_loading && s == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Icon(Icons.point_of_sale, size: 48, color: Colors.grey.shade500),
                  const SizedBox(height: 8),
                  Text(ph(context, 'no_open_shift'), style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 12),
                  if (canEdit) FilledButton.icon(onPressed: _busy ? null : _open, icon: const Icon(Icons.lock_open), label: Text(ph(context, 'open_shift'))),
                ]),
              ),
            )
          else if (s != null) ...[
            _ShiftCard(shift: s),
            const SizedBox(height: 8),
            if (canEdit)
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: Colors.red.shade700),
                onPressed: _busy ? null : () => _close(s),
                icon: const Icon(Icons.lock),
                label: Text(ph(context, 'close_shift')),
              ),
          ],
          if (_history.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(ph(context, 'shift_history'), style: const TextStyle(fontWeight: FontWeight.bold)),
            for (final h in _history)
              Card(
                child: ListTile(
                  leading: Icon(
                    (h.difference ?? 0) == 0 ? Icons.check_circle : Icons.warning_amber,
                    color: (h.difference ?? 0) == 0 ? Colors.green : ((h.difference ?? 0) < 0 ? Colors.red : Colors.orange),
                  ),
                  title: Text('${DateFormat('yyyy-MM-dd HH:mm').format(h.openedAt)} → ${h.closedAt == null ? '' : DateFormat('HH:mm').format(h.closedAt!)}'),
                  subtitle: Text('${ph(context, 'expected_cash')}: ${phMoney(context, h.expectedCash ?? 0)} · ${ph(context, 'counted_cash')}: ${phMoney(context, h.countedCash ?? 0)}'),
                  trailing: _DiffChip(diff: h.difference ?? 0),
                  onTap: () => showDialog(context: context, builder: (ctx) => AlertDialog(content: SingleChildScrollView(child: _ShiftCard(shift: h)))),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

class _DiffChip extends StatelessWidget {
  final double diff;
  const _DiffChip({required this.diff});

  @override
  Widget build(BuildContext context) {
    final label = diff == 0 ? ph(context, 'balanced') : '${ph(context, diff < 0 ? 'shortage' : 'surplus')} ${phMoney(context, diff.abs())}';
    final color = diff == 0 ? Colors.green : (diff < 0 ? Colors.red : Colors.orange);
    return Text(label, style: TextStyle(color: color.shade800, fontWeight: FontWeight.bold));
  }
}

class _ShiftCard extends StatelessWidget {
  final PharmacyShift shift;
  const _ShiftCard({required this.shift});

  @override
  Widget build(BuildContext context) {
    final m = shift.summary;
    Widget row(String label, double v, {bool bold = false, Color? color, String sign = ''}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : null))),
            Text('$sign${phMoney(context, v)}', style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.w500, color: color)),
          ]),
        );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(
            ph(context, 'shift_opened_at', args: {'at': DateFormat('yyyy-MM-dd HH:mm').format(shift.openedAt), 'by': shift.openedBy ?? '-'}),
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
          ),
          const Divider(),
          row(ph(context, 'opening_cash'), shift.openingCash),
          row(ph(context, 'cash_sales'), m.cashSales, sign: '+ ', color: Colors.green.shade800),
          row(ph(context, 'customer_payments'), m.customerPayments, sign: '+ ', color: Colors.green.shade800),
          row(ph(context, 'cash_returns'), m.cashReturns, sign: '− ', color: Colors.red.shade700),
          row(ph(context, 'supplier_payments_cash'), m.supplierPaymentsCash, sign: '− ', color: Colors.red.shade700),
          const Divider(),
          row(ph(context, 'expected_cash'), m.expectedCash, bold: true),
          if (shift.countedCash != null) ...[
            row(ph(context, 'counted_cash'), shift.countedCash!, bold: true),
            Align(alignment: AlignmentDirectional.centerEnd, child: _DiffChip(diff: shift.difference ?? 0)),
          ],
          const Divider(),
          Text('${ph(context, 'today_count')}: ${m.salesCount}', style: const TextStyle(fontSize: 12)),
          row(ph(context, 'card_sales'), m.cardSales),
          row(ph(context, 'credit_sales'), m.creditSales),
          if (m.cashPurchases > 0) row(ph(context, 'cash_purchases_info'), m.cashPurchases),
          if (shift.notes != null) Text(shift.notes!, style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 4),
          Text(ph(context, 'expected_formula'), style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        ]),
      ),
    );
  }
}
