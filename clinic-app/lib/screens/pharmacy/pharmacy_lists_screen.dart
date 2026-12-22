import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
