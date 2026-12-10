import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/pharmacy_supplier.dart';
import '../../providers/permission_provider.dart';
import '../../providers/pharmacy_provider.dart';
import 'ph_strings.dart';

enum PharmacyListKind { drugCategories, forms, boxes }

/// One screen for the three simple name lists: drug categories, dosage forms and boxes/shelves.
class PharmacyNameListScreen extends StatelessWidget {
  final PharmacyListKind kind;
  const PharmacyNameListScreen({super.key, required this.kind});

  String _title(BuildContext c) => switch (kind) {
        PharmacyListKind.drugCategories => ph(c, 'set_drug_cats'),
        PharmacyListKind.forms => ph(c, 'set_form_cats'),
        PharmacyListKind.boxes => ph(c, 'set_boxes'),
      };

  IconData get _icon => switch (kind) {
        PharmacyListKind.drugCategories => Icons.category,
        PharmacyListKind.forms => Icons.medication,
        PharmacyListKind.boxes => Icons.inbox,
      };

  List<String> _items(PharmacyProvider p) => switch (kind) {
        PharmacyListKind.drugCategories => p.drugCategories,
        PharmacyListKind.forms => p.formCategories,
        PharmacyListKind.boxes => p.boxes,
      };

  int _usage(PharmacyProvider p, String name) => p.drugs.where((d) => switch (kind) {
        PharmacyListKind.drugCategories => d.category == name,
        PharmacyListKind.forms => d.formCategory == name,
        PharmacyListKind.boxes => d.box == name,
      }).length;

  Future<void> _add(PharmacyProvider p, String name) => switch (kind) {
        PharmacyListKind.drugCategories => p.addDrugCategory(name),
        PharmacyListKind.forms => p.addFormCategory(name),
        PharmacyListKind.boxes => p.addBox(name),
      };

  Future<void> _rename(PharmacyProvider p, String from, String to) => switch (kind) {
        PharmacyListKind.drugCategories => p.updateDrugCategory(from, to),
        PharmacyListKind.forms => p.updateFormCategory(from, to),
        PharmacyListKind.boxes => p.updateBox(from, to),
      };

  Future<void> _delete(PharmacyProvider p, String name) => switch (kind) {
        PharmacyListKind.drugCategories => p.deleteDrugCategory(name),
        PharmacyListKind.forms => p.deleteFormCategory(name),
        PharmacyListKind.boxes => p.deleteBox(name),
      };

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    final items = _items(pharmacy);

    return RefreshListsOnOpen(child: Scaffold(
      appBar: AppBar(title: Text(_title(context))),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(ph(context, 'add')),
              onPressed: () => _edit(context, pharmacy, null),
            )
          : null,
      body: items.isEmpty
          ? Center(child: Text(ph(context, 'nothing_here')))
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final name = items[i];
                final shown = kind == PharmacyListKind.boxes ? name : phCat(context, name);
                final used = _usage(pharmacy, name);
                return ListTile(
                  leading: CircleAvatar(backgroundColor: Colors.teal.shade50, child: Icon(_icon, color: Colors.teal, size: 20)),
                  title: Text(shown, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text([if (shown != name) name, ph(context, 'drugs_count', args: {'n': used})].join(' · ')),
                  trailing: canEdit
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(icon: const Icon(Icons.edit_outlined), tooltip: ph(context, 'edit'), onPressed: () => _edit(context, pharmacy, name)),
                          IconButton(
                            icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
                            tooltip: ph(context, 'delete'),
                            onPressed: () => _confirmDelete(context, pharmacy, name, used),
                          ),
                        ])
                      : null,
                );
              },
            ),
    ));
  }

  Future<void> _edit(BuildContext context, PharmacyProvider pharmacy, String? current) async {
    final controller = TextEditingController(text: current);
    final formKey = GlobalKey<FormState>();
    final existing = _items(pharmacy).map((e) => e.toLowerCase()).toSet();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: Text(current == null ? ph(ctx, 'add') : ph(ctx, 'edit')),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: kind == PharmacyListKind.boxes ? ph(ctx, 'box_location') : ph(ctx, 'name_label'),
              hintText: kind == PharmacyListKind.boxes ? ph(ctx, 'box_hint') : null,
              border: const OutlineInputBorder(),
            ),
            validator: (v) {
              final t = v?.trim() ?? '';
              if (t.isEmpty) return ph(ctx, 'required');
              if (t.toLowerCase() != current?.toLowerCase() && existing.contains(t.toLowerCase())) return ph(ctx, 'already_exists');
              return null;
            },
            onFieldSubmitted: (_) {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, controller.text.trim());
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ph(ctx, 'cancel'))),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, controller.text.trim());
            },
            child: Text(ph(ctx, 'save')),
          ),
        ],
      ),
    );
    if (result == null || result == current) return;
    if (current == null) {
      await _add(pharmacy, result);
    } else {
      await _rename(pharmacy, current, result);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ph(context, 'saved'))));
    }
  }

  Future<void> _confirmDelete(BuildContext context, PharmacyProvider pharmacy, String name, int used) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ph(ctx, 'delete')),
        content: Text(used > 0 ? ph(ctx, 'delete_used_q', args: {'name': name, 'n': used}) : ph(ctx, 'delete_q', args: {'name': name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'delete'))),
        ],
      ),
    );
    if (ok == true) await _delete(pharmacy, name);
  }
}

/// Suppliers (المذاخر / الموردون): add, edit, delete, with each one's number of deliveries.
class PharmacySuppliersScreen extends StatelessWidget {
  const PharmacySuppliersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pharmacy = context.watch<PharmacyProvider>();
    final canEdit = context.watch<PermissionProvider>().canModifyData;
    final suppliers = pharmacy.suppliers;

    return RefreshListsOnOpen(child: Scaffold(
      appBar: AppBar(title: Text(ph(context, 'set_suppliers'))),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add_business),
              label: Text(ph(context, 'add_supplier')),
              onPressed: () => editSupplier(context),
            )
          : null,
      body: suppliers.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.local_shipping_outlined, size: 64, color: Colors.grey.shade300),
                const SizedBox(height: 12),
                Text(ph(context, 'no_suppliers')),
              ]),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
              itemCount: suppliers.length,
              itemBuilder: (context, i) {
                final s = suppliers[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.indigo.shade50,
                      child: Text(s.name.isNotEmpty ? s.name.characters.first.toUpperCase() : '?', style: TextStyle(color: Colors.indigo.shade800, fontWeight: FontWeight.bold)),
                    ),
                    title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text([
                      if (s.contactNumber?.isNotEmpty == true) '☎ ${s.contactNumber}',
                      if (s.address?.isNotEmpty == true) s.address!,
                    ].join(' · ')),
                    trailing: canEdit
                        ? PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'edit') {
                                editSupplier(context, supplier: s);
                              } else {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(ph(ctx, 'delete')),
                                    content: Text(ph(ctx, 'delete_q', args: {'name': s.name})),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ph(ctx, 'cancel'))),
                                      FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(ctx, true), child: Text(ph(ctx, 'delete'))),
                                    ],
                                  ),
                                );
                                if (ok == true && context.mounted) {
                                  try {
                                    await pharmacy.deleteSupplier(s.id);
                                  } catch (e) {
                                    if (context.mounted) _error(context, e);
                                  }
                                }
                              }
                            },
                            itemBuilder: (ctx) => [
                              PopupMenuItem(value: 'edit', child: ListTile(leading: const Icon(Icons.edit), title: Text(ph(ctx, 'edit')))),
                              PopupMenuItem(value: 'delete', child: ListTile(leading: const Icon(Icons.delete, color: Colors.red), title: Text(ph(ctx, 'delete')))),
                            ],
                          )
                        : null,
                    onTap: canEdit ? () => editSupplier(context, supplier: s) : null,
                  ),
                );
              },
            ),
    ));
  }
}

void _error(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    backgroundColor: Colors.red.shade700,
    content: Text(phError(context, e)),
  ));
}

/// Add or edit a supplier. Returns the saved supplier (also used by the receiving screen).
Future<PharmacySupplier?> editSupplier(BuildContext context, {PharmacySupplier? supplier}) {
  return showModalBottomSheet<PharmacySupplier>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SupplierForm(supplier: supplier),
  );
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
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _address, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final pharmacy = context.read<PharmacyProvider>();
    final s = PharmacySupplier(
      id: widget.supplier?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      contactNumber: _opt(_phone),
      email: _opt(_email),
      address: _opt(_address),
      notes: _opt(_notes),
    );
    try {
      PharmacySupplier saved = s;
      if (widget.supplier == null) {
        saved = await pharmacy.addSupplier(s);
      } else {
        await pharmacy.updateSupplier(s);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.green.shade700, content: Text(ph(context, 'saved'))));
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _error(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = context.read<PharmacyProvider>().suppliers;
    InputDecoration deco(String label, IconData icon) => InputDecoration(labelText: label, prefixIcon: Icon(icon), border: const OutlineInputBorder(), isDense: true);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.supplier == null ? ph(context, 'add_supplier') : ph(context, 'edit_supplier'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              autofocus: widget.supplier == null,
              textInputAction: TextInputAction.next,
              decoration: deco(ph(context, 'supplier_name'), Icons.business),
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
              decoration: deco(ph(context, 'phone'), Icons.phone),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                return RegExp(r'^[+0-9 \-]{6,20}$').hasMatch(t) ? null : ph(context, 'invalid_phone');
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: deco(ph(context, 'email'), Icons.email_outlined),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t) ? null : ph(context, 'invalid_email');
              },
            ),
            const SizedBox(height: 10),
            TextFormField(controller: _address, textInputAction: TextInputAction.next, decoration: deco(ph(context, 'address'), Icons.location_on_outlined)),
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

/// Asks the server for the latest suppliers and name lists when a list screen opens: the web
/// version keeps no copy between visits, and another device may have added some meanwhile.
class RefreshListsOnOpen extends StatefulWidget {
  final Widget child;
  const RefreshListsOnOpen({super.key, required this.child});

  @override
  State<RefreshListsOnOpen> createState() => _RefreshListsOnOpenState();
}

class _RefreshListsOnOpenState extends State<RefreshListsOnOpen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PharmacyProvider>().refreshLists().catchError((_) => <void>[]);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
