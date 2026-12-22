import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_supplier.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'accounts_screens.dart';
import 'ph_strings.dart';
import 'pharmacy_access.dart';
import 'supplier_drugs_screen.dart';
import 'whatsapp.dart';

/// Whether this user may add, change and delete suppliers.
bool canEditSuppliers(PermissionProvider permissions) =>
    permissions.canModifyData && permissions.canAccess('pharmacy_tabs_suppliers');

/// Suppliers (المذاخر / الموردون): search, add, edit, call, open the account, delete.
class PharmacySuppliersScreen extends StatefulWidget {
  const PharmacySuppliersScreen({super.key});

  @override
  State<PharmacySuppliersScreen> createState() => _PharmacySuppliersScreenState();
}

class _PharmacySuppliersScreenState extends State<PharmacySuppliersScreen> {
  final _search = TextEditingController();
  bool _loading = false;

  bool get _seesAccounts => canOpenPharmacyPage(context.read<PermissionProvider>(), 'supplier_accounts');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The web version keeps no copy between visits, and another device may have changed some.
  Future<void> _refresh() async {
    if (!mounted || _loading) return;
    setState(() => _loading = true);
    final pharmacy = context.read<PharmacyProvider>();
    final accounts = _seesAccounts;
    try {
      await pharmacy.refreshLists();
      if (accounts) await pharmacy.fetchSupplierAccounts();
    } catch (_) {
      // The list on the device stays; the connection banner tells the user.
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _matches(PharmacySupplier s) {
    final q = phNormalizeDigits(_search.text).trim().toLowerCase();
    if (q.isEmpty) return true;
    final digits = q.replaceAll(RegExp(r'[^0-9]'), '');
    final phone = phNormalizeDigits(s.contactNumber ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    return s.name.toLowerCase().contains(q) ||
        (s.address ?? '').toLowerCase().contains(q) ||
        (digits.isNotEmpty && phone.contains(digits));
  }

  double _owed(PharmacyProvider p, String id) =>
      _seesAccounts ? p.supplierAccounts.where((a) => a.supplierId == id).firstOrNull?.balance ?? 0 : 0;

  Future<void> _call(String phone) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: phNormalizeDigits(phone).replaceAll(RegExp(r'[^0-9+]'), '')));
    } catch (_) {}
    if (!ok && mounted) _snack(context, ph(context, 'call_failed'), Colors.red.shade700);
  }

  Future<void> _delete(PharmacySupplier s) async {
    final pharmacy = context.read<PharmacyProvider>();
    final owed = _owed(pharmacy, s.id);
    final ok = await _confirm(
      context,
      title: ph(context, 'delete'),
      text: owed > 0
          ? ph(context, 'delete_supplier_owed_q', args: {'name': s.name, 'amount': phMoney(context, owed)})
          : ph(context, 'delete_q', args: {'name': s.name}),
      yes: ph(context, 'delete'),
      no: ph(context, 'cancel'),
    );
    if (!ok) return;
    try {
      await pharmacy.deleteSupplier(s.id);
    } catch (e) {
      if (mounted) _snack(context, phError(context, e), Colors.red.shade700);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final canEdit = canEditSuppliers(context.watch<PermissionProvider>());
    final all = pharmacy.suppliers;
    final shown = all.where(_matches).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(ph(context, 'set_suppliers')),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: ph(context, 'refresh_list'), onPressed: _loading ? null : _refresh),
        ],
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add_business),
              label: Text(ph(context, 'add_supplier')),
              onPressed: () => editSupplier(context),
            )
          : null,
      body: Column(children: [
        SizedBox(height: 3, child: _loading ? const LinearProgressIndicator() : null),
        if (all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 4),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: ph(context, 'search_suppliers'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_search.clear)),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: shown.isEmpty
                ? ListView(padding: const EdgeInsets.symmetric(vertical: 96, horizontal: 24), children: [
                    Icon(all.isEmpty ? Icons.local_shipping_outlined : Icons.search_off, size: 64, color: Theme.of(context).colorScheme.outlineVariant),
                    const SizedBox(height: 12),
                    Text(ph(context, all.isEmpty ? 'no_suppliers' : 'no_match'), textAlign: TextAlign.center),
                  ])
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                    itemCount: shown.length,
                    itemBuilder: (context, i) => _card(pharmacy, shown[i], canEdit),
                  ),
          ),
        ),
      ]),
    );
  }

  Widget _card(PharmacyProvider pharmacy, PharmacySupplier s, bool canEdit) {
    final scheme = Theme.of(context).colorScheme;
    final phone = s.contactNumber?.trim() ?? '';
    final owed = _owed(pharmacy, s.id);
    final pending = pharmacy.isSupplierPending(s.id);
    // Small enough for all four actions to share one row on a phone.
    final compact = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: WidgetStatePropertyAll(Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13)),
    );
    return Card(
      key: ValueKey(s.id),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canEdit ? () => editSupplier(context, supplier: s) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Avatar(name: s.name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 2),
                  _line(Icons.phone_outlined, phone.isEmpty ? ph(context, 'no_phone_yet') : phone, ltr: phone.isNotEmpty),
                  if (s.address?.isNotEmpty == true) _line(Icons.location_on_outlined, s.address!),
                  if (s.notes?.isNotEmpty == true) _line(Icons.notes, s.notes!),
                  if (owed > 0) _line(Icons.account_balance_wallet_outlined, ph(context, 'owed_to_supplier', args: {'amount': phMoney(context, owed)}), color: scheme.primary),
                  if (pending) _line(Icons.cloud_upload_outlined, ph(context, 'waiting_to_send'), color: Colors.orange.shade800),
                ]),
              ),
              if (canEdit)
                IconButton(
                  icon: Icon(Icons.delete_outline, color: scheme.error),
                  tooltip: ph(context, 'delete'),
                  onPressed: () => _delete(s),
                ),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 0, runSpacing: 4, children: [
              if (canEdit)
                FilledButton.tonalIcon(
                  style: compact,
                  icon: const Icon(Icons.edit, size: 18),
                  label: Text(ph(context, 'edit')),
                  onPressed: () => editSupplier(context, supplier: s),
                ),
              TextButton.icon(
                style: compact,
                icon: const Icon(Icons.medication_outlined, size: 18),
                label: Text(ph(context, 'supplier_drugs_short')),
                onPressed: () => openSupplierDrugs(context, supplierId: s.id, name: s.name),
              ),
              if (phone.isNotEmpty) ...[
                TextButton.icon(style: compact, icon: const Icon(Icons.call, size: 18), label: Text(ph(context, 'call')), onPressed: () => _call(phone)),
                TextButton.icon(style: compact, icon: const Icon(Icons.chat_outlined, size: 18), label: Text(ph(context, 'whatsapp')), onPressed: () => openWhatsApp(context, '', phone: phone)),
              ],
              if (_seesAccounts)
                TextButton.icon(
                  style: compact,
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: Text(ph(context, 'statement')),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SupplierStatementScreen(supplierId: s.id, name: s.name))),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text, {bool ltr = false, Color? color}) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(children: [
        Icon(icon, size: 15, color: c),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: ltr ? TextDirection.ltr : null, style: TextStyle(fontSize: 13, color: c)),
        ),
      ]),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  const _Avatar({required this.name});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = name.trim();
    return CircleAvatar(
      backgroundColor: scheme.primaryContainer,
      child: t.isEmpty
          ? Icon(Icons.store, color: scheme.onPrimaryContainer)
          : Text(t.characters.first.toUpperCase(), style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.bold)),
    );
  }
}

void _snack(BuildContext context, String text, Color color) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: color, content: Text(text)));
}

Future<bool> _confirm(BuildContext context, {required String title, required String text, required String yes, required String no}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white), onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return ok == true;
}

/// Add a supplier, or edit [supplier]. Returns the saved supplier, or null when closed unsaved.
Future<PharmacySupplier?> editSupplier(BuildContext context, {PharmacySupplier? supplier}) {
  return showModalBottomSheet<PharmacySupplier>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Dragging would close the sheet without asking about unsaved changes.
    enableDrag: false,
    builder: (_) => _SupplierForm(supplier: supplier),
  );
}

/// Edits the supplier with this id, for screens that only know its account. The web version may
/// not have the list yet, so it is fetched when the supplier is missing.
Future<PharmacySupplier?> editSupplierById(BuildContext context, String id) async {
  final pharmacy = context.read<PharmacyProvider>();
  PharmacySupplier? find() => pharmacy.suppliers.where((s) => s.id == id).firstOrNull;
  var supplier = find();
  if (supplier == null) {
    try {
      await pharmacy.refreshLists();
    } catch (_) {}
    supplier = find();
  }
  if (!context.mounted) return null;
  if (supplier == null) {
    _snack(context, ph(context, 'needs_server'), Colors.red.shade700);
    return null;
  }
  return editSupplier(context, supplier: supplier);
}

class _SupplierForm extends StatefulWidget {
  final PharmacySupplier? supplier;
  const _SupplierForm({this.supplier});

  @override
  State<_SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends State<_SupplierForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.supplier?.name);
  late final _phone = TextEditingController(text: widget.supplier?.contactNumber);
  late final _email = TextEditingController(text: widget.supplier?.email);
  late final _address = TextEditingController(text: widget.supplier?.address);
  late final _notes = TextEditingController(text: widget.supplier?.notes);
  late final _fields = [_name, _phone, _email, _address, _notes];
  late final List<String> _initial = [for (final c in _fields) c.text.trim()];
  bool _busy = false;
  bool _dirty = false;

  bool get _isNew => widget.supplier == null;

  @override
  void initState() {
    super.initState();
    _initial; // read the starting values before anything is typed
    for (final c in _fields) {
      c.addListener(_checkDirty);
    }
  }

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  void _checkDirty() {
    var dirty = false;
    for (var i = 0; i < _fields.length; i++) {
      if (_fields[i].text.trim() != _initial[i]) dirty = true;
    }
    if (dirty != _dirty) setState(() => _dirty = dirty);
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _close() async {
    if (_busy) return;
    if (_dirty) {
      final leave = await _confirm(
        context,
        title: ph(context, _isNew ? 'add_supplier' : 'edit_supplier'),
        text: ph(context, 'discard_q'),
        yes: ph(context, 'discard'),
        no: ph(context, 'keep_editing'),
      );
      if (!leave || !mounted) return;
    }
    Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_busy || !_dirty || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final pharmacy = context.read<PharmacyProvider>();
    final phone = _opt(_phone);
    var saved = PharmacySupplier(
      id: widget.supplier?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      contactNumber: phone == null ? null : phNormalizeDigits(phone),
      email: _opt(_email),
      address: _opt(_address),
      notes: _opt(_notes),
    );
    try {
      if (_isNew) {
        saved = await pharmacy.addSupplier(saved);
      } else {
        await pharmacy.updateSupplier(saved);
      }
      if (!mounted) return;
      if (pharmacy.isSupplierPending(saved.id)) {
        _snack(context, ph(context, 'saved_on_device'), Colors.orange.shade800);
      } else {
        _snack(context, ph(context, _isNew ? 'saved' : 'supplier_updated'), Colors.green.shade700);
      }
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      // A snack bar would be hidden behind this sheet.
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.error_outline, color: Theme.of(ctx).colorScheme.error),
          content: Text(phError(context, e)),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'ok')))],
        ),
      );
    }
  }

  Widget _section(String key) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 12),
        child: Text(ph(context, key), style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    final existing = context.read<PharmacyProvider>().suppliers;
    InputDecoration deco(String key, IconData icon) => InputDecoration(labelText: ph(context, key), prefixIcon: Icon(icon), border: const OutlineInputBorder(), isDense: true);
    return PopScope<PharmacySupplier>(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Form(
          key: _form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              _Avatar(name: _isNew ? '' : widget.supplier!.name),
              const SizedBox(width: 12),
              Expanded(
                child: Text(ph(context, _isNew ? 'add_supplier' : 'edit_supplier'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              ),
              IconButton(icon: const Icon(Icons.close), tooltip: ph(context, 'cancel'), onPressed: _busy ? null : _close),
            ]),
            Flexible(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _section('supplier_basic'),
                  TextFormField(
                    controller: _name,
                    autofocus: _isNew,
                    textInputAction: TextInputAction.next,
                    decoration: deco('supplier_name', Icons.business),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return ph(context, 'required');
                      final dup = existing.any((s) => s.id != widget.supplier?.id && s.name.trim().toLowerCase() == t.toLowerCase());
                      return dup ? ph(context, 'already_exists') : null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    decoration: deco('phone', Icons.phone),
                    validator: (v) {
                      final t = phNormalizeDigits(v ?? '').trim();
                      if (t.isEmpty) return null;
                      return RegExp(r'^[+0-9 \-]{6,20}$').hasMatch(t) ? null : ph(context, 'invalid_phone');
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(controller: _address, textInputAction: TextInputAction.next, decoration: deco('address', Icons.location_on_outlined)),
                  _section('supplier_more'),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: deco('email', Icons.email_outlined),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return null;
                      return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t) ? null : ph(context, 'invalid_email');
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(controller: _notes, minLines: 2, maxLines: 4, decoration: deco('notes', Icons.notes)),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
                label: Text(ph(context, _isNew ? 'save' : _dirty ? 'save_changes' : 'no_changes')),
                onPressed: _busy || !_dirty ? null : _save,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
