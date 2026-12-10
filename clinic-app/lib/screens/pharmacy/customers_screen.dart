import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/pharmacy_customer.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import '../../services/clinic_system_api_service.dart';
import 'ph_strings.dart';
import 'whatsapp.dart';

void _showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    backgroundColor: Colors.red.shade700,
    content: Text(phError(context, e)),
  ));
}

/// Credit customers and what each one owes ("ديون الزبائن").
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _q = '';
  bool _debtOnly = false;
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
      await context.read<PharmacyProvider>().fetchCustomers();
      _error = null;
    } catch (e) {
      _error = phError(context, e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final q = _q.trim().toLowerCase();
    final list = pharmacy.customers
        .where((c) => (!_debtOnly || c.balance > 0) && (q.isEmpty || c.name.toLowerCase().contains(q) || (c.phone?.contains(q) ?? false)))
        .toList();
    final owed = pharmacy.customers.fold<double>(0, (s, c) => s + (c.balance > 0 ? c.balance : 0));

    return Scaffold(
      appBar: AppBar(title: Text(ph(context, 'customers'))),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add),
        label: Text(ph(context, 'new_customer')),
        onPressed: () => editCustomer(context),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            Card(
              color: Colors.orange.shade50,
              child: ListTile(
                leading: Icon(Icons.account_balance_wallet, color: Colors.orange.shade800),
                title: Text(ph(context, 'total_receivable')),
                trailing: Text(phMoney(context, owed), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.orange.shade900)),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: InputDecoration(
                hintText: '${ph(context, 'name_label')} / ${ph(context, 'phone')}',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            Row(children: [
              FilterChip(label: Text(ph(context, 'debtors_only')), selected: _debtOnly, onSelected: (v) => setState(() => _debtOnly = v)),
            ]),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) Card(color: Colors.red.shade50, child: ListTile(leading: const Icon(Icons.cloud_off), title: Text(_error!))),
            if (!_loading && list.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(ph(context, 'no_customers')))),
            for (final c in list)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: c.balance > 0 ? Colors.orange.shade100 : Colors.green.shade50,
                    child: Text(c.name.isEmpty ? '?' : c.name.characters.first, style: TextStyle(color: c.balance > 0 ? Colors.orange.shade900 : Colors.green.shade800)),
                  ),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text([
                    if (c.phone != null) c.phone!,
                    if (c.points > 0) '⭐ ${c.points}',
                    if (c.lastActivity != null) DateFormat('yyyy-MM-dd').format(c.lastActivity!),
                  ].join(' · ')),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(
                      c.balance > 0 ? phMoney(context, c.balance) : ph(context, 'settled'),
                      style: TextStyle(fontWeight: FontWeight.bold, color: c.balance > 0 ? Colors.orange.shade900 : Colors.green.shade700),
                    ),
                    if (c.overLimit) Text(ph(context, 'over_limit'), style: const TextStyle(color: Colors.red, fontSize: 11)),
                  ]),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerStatementScreen(customerId: c.id))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A customer's account: every credit sale, return and payment, with a payment button.
class CustomerStatementScreen extends StatefulWidget {
  final String customerId;
  const CustomerStatementScreen({super.key, required this.customerId});

  @override
  State<CustomerStatementScreen> createState() => _CustomerStatementScreenState();
}

class _CustomerStatementScreenState extends State<CustomerStatementScreen> {
  PharmacyCustomer? _customer;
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
      final (c, entries) = await context.read<PharmacyProvider>().fetchStatement(widget.customerId);
      if (!mounted) return;
      setState(() {
        _customer = c;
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
    final c = _customer;
    if (c == null) return;
    final amount = TextEditingController(text: c.balance > 0 ? c.balance.toStringAsFixed(c.balance % 1 == 0 ? 0 : 2) : '');
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(ph(ctx, 'add_payment')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${ph(ctx, 'balance')}: ${phMoney(ctx, c.balance)}'),
          const SizedBox(height: 12),
          TextField(
            controller: amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [PhNumberFormatter()],
            decoration: InputDecoration(labelText: ph(ctx, 'payment_amount'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          TextField(controller: note, decoration: InputDecoration(labelText: ph(ctx, 'notes'), border: const OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'save'))),
        ],
      ),
    );
    final value = phParseNum(amount.text) ?? 0;
    if (ok != true || value <= 0 || !mounted) return;
    try {
      await context.read<PharmacyProvider>().addCustomerPayment(c.id, value, note: note.text.trim().isEmpty ? null : note.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.green.shade700, content: Text(ph(context, 'payment_saved'))));
      await _load();
    } catch (e) {
      if (mounted) _showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _customer;
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    return Scaffold(
      appBar: AppBar(
        title: Text(c?.name ?? ph(context, 'statement')),
        actions: [
          if (c != null && canEdit)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') {
                  await editCustomer(context, customer: c);
                  _load();
                } else {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      content: Text(ph(ctx, 'delete_customer_q', args: {'name': c.name})),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
                        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'delete'))),
                      ],
                    ),
                  );
                  if (ok != true || !context.mounted) return;
                  try {
                    await context.read<PharmacyProvider>().deleteCustomer(c.id);
                    if (context.mounted) Navigator.pop(context);
                  } catch (e) {
                    if (context.mounted) _showError(context, e);
                  }
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(value: 'edit', child: Text(ph(ctx, 'edit'))),
                PopupMenuItem(value: 'delete', child: Text(ph(ctx, 'delete'))),
              ],
            ),
        ],
      ),
      floatingActionButton: c != null && c.balance > 0
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              FloatingActionButton.extended(
                heroTag: 'remind',
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.chat),
                label: Text(ph(context, 'debt_reminder')),
                onPressed: () => c.phone == null
                    ? sendOnWhatsAppAsking(context, debtReminderText(context, c))
                    : openWhatsApp(context, debtReminderText(context, c), phone: c.phone),
              ),
              const SizedBox(height: 10),
              FloatingActionButton.extended(heroTag: 'pay', icon: const Icon(Icons.payments), label: Text(ph(context, 'add_payment')), onPressed: _pay),
            ])
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [
                    Card(
                      color: c!.balance > 0 ? Colors.orange.shade50 : Colors.green.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(ph(context, 'balance'), style: TextStyle(color: Colors.grey.shade700)),
                          Text(phMoney(context, c.balance), style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: c.balance > 0 ? Colors.orange.shade900 : Colors.green.shade800)),
                          if (c.phone != null) Text('☎ ${c.phone}'),
                          if (c.points > 0) Text('⭐ ${ph(context, 'points_n', args: {'n': c.points})}', style: TextStyle(color: Colors.amber.shade900, fontWeight: FontWeight.bold)),
                          if (c.creditLimit != null) Text('${ph(context, 'credit_limit')}: ${phMoney(context, c.creditLimit!)}', style: const TextStyle(fontSize: 12)),
                          if (c.notes != null) Text(c.notes!, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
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
                          e.type == 'sale' ? Icons.shopping_bag_outlined : e.type == 'return' ? Icons.undo : Icons.payments_outlined,
                          color: e.amount > 0 ? Colors.orange.shade800 : Colors.green.shade700,
                        ),
                        title: Text([ph(context, 'st_${e.type}'), if (e.invoiceNumber != null) '#${e.invoiceNumber}'].join(' ')),
                        subtitle: Text([DateFormat('yyyy-MM-dd HH:mm').format(e.date), if (e.note != null) e.note!].join(' · ')),
                        trailing: Text(
                          '${e.amount > 0 ? '+' : '−'} ${phMoney(context, e.amount.abs())}',
                          style: TextStyle(fontWeight: FontWeight.bold, color: e.amount > 0 ? Colors.orange.shade900 : Colors.green.shade700),
                        ),
                      ),
                  ]),
                ),
    );
  }
}

/// Add or edit a credit customer.
Future<PharmacyCustomer?> editCustomer(BuildContext context, {PharmacyCustomer? customer, String? name}) {
  return showModalBottomSheet<PharmacyCustomer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CustomerForm(customer: customer, name: name),
  );
}

class _CustomerForm extends StatefulWidget {
  final PharmacyCustomer? customer;
  final String? name;
  const _CustomerForm({this.customer, this.name});

  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.customer?.name ?? widget.name);
  late final _phone = TextEditingController(text: widget.customer?.phone);
  late final _limit = TextEditingController(text: widget.customer?.creditLimit?.toStringAsFixed(0));
  late final _notes = TextEditingController(text: widget.customer?.notes);
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _limit, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final saved = await context.read<PharmacyProvider>().saveCustomer(
            id: widget.customer?.id,
            name: _name.text.trim(),
            phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
            notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
            creditLimit: phParseNum(_limit.text),
          );
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label, IconData icon) => InputDecoration(labelText: label, prefixIcon: Icon(icon), border: const OutlineInputBorder(), isDense: true);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.customer == null ? ph(context, 'new_customer') : ph(context, 'edit'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              autofocus: widget.customer == null,
              decoration: deco(ph(context, 'customer_name'), Icons.person),
              validator: (v) => (v?.trim().isEmpty ?? true) ? ph(context, 'required') : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: deco(ph(context, 'phone'), Icons.phone),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                return RegExp(r'^[+0-9 \-]{6,20}$').hasMatch(t) ? null : ph(context, 'invalid_phone');
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _limit,
              keyboardType: TextInputType.number,
              inputFormatters: const [PhNumberFormatter(decimal: false)],
              decoration: deco(ph(context, 'credit_limit'), Icons.speed),
            ),
            const SizedBox(height: 10),
            TextFormField(controller: _notes, maxLines: 2, decoration: deco(ph(context, 'notes'), Icons.notes)),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
                label: Text(ph(context, 'save')),
                onPressed: _busy ? null : _save,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Search sheet to choose a credit customer, or add one by name.
Future<PharmacyCustomer?> pickCustomer(BuildContext context) {
  return showModalBottomSheet<PharmacyCustomer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _CustomerPicker(),
  );
}

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker();

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String _q = '';

  @override
  void initState() {
    super.initState();
    context.read<PharmacyProvider>().fetchCustomers().catchError((_) => <PharmacyCustomer>[]);
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final q = _q.trim().toLowerCase();
    final list = pharmacy.customers.where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || (c.phone?.contains(q) ?? false)).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(
              hintText: '${ph(context, 'customer_name')} / ${ph(context, 'phone')}',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.person_add, color: Colors.teal),
          title: Text(ph(context, 'new_customer')),
          subtitle: _q.trim().isEmpty ? null : Text(_q.trim()),
          onTap: () async {
            final created = await editCustomer(context, name: _q.trim().isEmpty ? null : _q.trim());
            if (created != null && context.mounted) Navigator.pop(context, created);
          },
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) {
              final c = list[i];
              return ListTile(
                title: Text(c.name),
                subtitle: c.phone == null ? null : Text(c.phone!),
                trailing: Text(c.balance > 0 ? phMoney(context, c.balance) : ph(context, 'settled'),
                    style: TextStyle(color: c.balance > 0 ? Colors.orange.shade900 : Colors.green.shade700, fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(context, c),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// The "name this invoice" dialog at the point of sale: type any name, or search the saved
/// customers (debtors first) and pick one, seeing what each owes and their credit limit.
/// Returns null on cancel; an empty name means "walk-in".
Future<({String name, String? customerId})?> nameInvoiceDialog(BuildContext context,
    {String initialName = '', String? initialCustomerId}) {
  return showDialog<({String name, String? customerId})>(
    context: context,
    builder: (_) => _NameInvoiceDialog(initialName: initialName, initialCustomerId: initialCustomerId),
  );
}

class _NameInvoiceDialog extends StatefulWidget {
  final String initialName;
  final String? initialCustomerId;
  const _NameInvoiceDialog({required this.initialName, this.initialCustomerId});

  @override
  State<_NameInvoiceDialog> createState() => _NameInvoiceDialogState();
}

class _NameInvoiceDialogState extends State<_NameInvoiceDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initialName);
  late final String? _customerId = widget.initialCustomerId;
  bool _debtorsOnly = true;

  @override
  void initState() {
    super.initState();
    context.read<PharmacyProvider>().fetchCustomers().catchError((_) => <PharmacyCustomer>[]);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pick(PharmacyCustomer c) => Navigator.pop(context, (name: c.name, customerId: c.id));

  void _save(List<PharmacyCustomer> all) {
    final text = _name.text.trim();
    // Keep the link only while the name still matches the linked customer; otherwise an
    // exact name match links to that customer, and anything else is a free-text name.
    final linked = all.where((c) => c.id == _customerId).firstOrNull;
    String? id;
    if (linked != null && linked.name.trim() == text) {
      id = linked.id;
    } else {
      final exact = all.where((c) => c.name.trim() == text).toList();
      if (text.isNotEmpty && exact.length == 1) id = exact.first.id;
    }
    Navigator.pop(context, (name: text, customerId: id));
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final all = pharmacy.customers;
    final q = _name.text.trim().toLowerCase();
    final list = all
        .where((c) => !_debtorsOnly || c.balance > 0.001 || c.id == _customerId)
        .where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || (c.phone?.contains(q) ?? false))
        .toList()
      ..sort((a, b) {
        final byBalance = b.balance.compareTo(a.balance);
        return byBalance != 0 ? byBalance : a.name.compareTo(b.name);
      });
    final exactExists = all.any((c) => c.name.trim().toLowerCase() == q);
    final size = MediaQuery.of(context).size;

    return AlertDialog(
      title: Text(ph(context, 'rename_invoice')),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 460,
        height: size.height * 0.6,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(all),
            decoration: InputDecoration(
              labelText: ph(context, 'customer_name'),
              hintText: ph(context, 'name_or_search_customer'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _name.text.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_name.clear)),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text(ph(context, 'saved_customers'),
                  style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
            ),
            ChoiceChip(
              label: Text(ph(context, 'debtors_only')),
              selected: _debtorsOnly,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setState(() => _debtorsOnly = true),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: Text(ph(context, 'all_customers')),
              selected: !_debtorsOnly,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setState(() => _debtorsOnly = false),
            ),
          ]),
          const Divider(height: 12),
          Expanded(
            child: ListView(children: [
              if (q.isNotEmpty && !exactExists)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.person_add, color: Colors.teal),
                  title: Text(ph(context, 'new_customer')),
                  subtitle: Text(_name.text.trim()),
                  onTap: () async {
                    final created = await editCustomer(context, name: _name.text.trim());
                    if (created != null && context.mounted) _pick(created);
                  },
                ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    ph(context, q.isEmpty ? 'no_customers' : 'no_match_customers'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).hintColor),
                  ),
                ),
              for (final c in list) _customerTile(context, c),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(ph(context, 'cancel'))),
        FilledButton(onPressed: () => _save(all), child: Text(ph(context, 'save'))),
      ],
    );
  }

  Widget _customerTile(BuildContext context, PharmacyCustomer c) {
    final owes = c.balance > 0.001;
    final limit = c.creditLimit;
    final over = c.overLimit;
    final selected = c.id == _customerId;
    final infoStyle = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _pick(c),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: (over ? Colors.red : owes ? Colors.orange : Colors.green).withValues(alpha: 0.15),
              child: Icon(selected ? Icons.check : Icons.person, size: 18,
                  color: over ? Colors.red.shade700 : owes ? Colors.orange.shade800 : Colors.green.shade700),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                Wrap(spacing: 10, children: [
                  if (c.phone != null && c.phone!.isNotEmpty) Text(c.phone!, style: infoStyle),
                  Text(limit == null ? ph(context, 'no_limit') : ph(context, 'limit_x', args: {'v': phMoney(context, limit)}),
                      style: infoStyle),
                  if (limit != null && !over)
                    Text(ph(context, 'left_x', args: {'v': phMoney(context, limit - c.balance)}),
                        style: infoStyle.copyWith(color: Colors.teal.shade700)),
                ]),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(owes ? ph(context, 'owes_x', args: {'v': phMoney(context, c.balance)}) : ph(context, 'settled'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: over ? Colors.red.shade700 : owes ? Colors.orange.shade900 : Colors.green.shade700,
                  )),
              if (over)
                Text(ph(context, 'over_limit'), style: TextStyle(fontSize: 11, color: Colors.red.shade700)),
            ]),
          ]),
        ),
      ),
    );
  }
}
