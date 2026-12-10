import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/laboratory_provider.dart';
import '../../providers/permission_provider.dart';
import '../../providers/patient_provider.dart';
import '../../providers/l10n_provider.dart';
import '../../models/lab_group.dart';
import '../../models/lab_test.dart';
import '../../models/patient.dart';
import '../../models/lab_request.dart';


class LabGroupsTab extends StatefulWidget {
  final bool isOffer;
  
  const LabGroupsTab({super.key, this.isOffer = false});

  @override
  State<LabGroupsTab> createState() => _LabGroupsTabState();
}

class _LabGroupsTabState extends State<LabGroupsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Consumer<LaboratoryProvider>(
      builder: (context, provider, child) {
        final items = widget.isOffer ? provider.offers : provider.groups;
        final permissions = context.watch<PermissionProvider>();
        final canModify = permissions.canModifyData;
        final canCreate = permissions.canAccess('laboratory_create') || permissions.currentUser?.defaultRole == UserRole.admin;

        return Scaffold(
          body: Column(
            children: [
              _buildSearchBox(provider),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                itemBuilder: (context, index) => _buildGroupCard(items[index], provider, widget.isOffer),
              ),
            ),
          ],
          ),
          floatingActionButton: (canCreate && canModify) ? FloatingActionButton(
             onPressed: () => _showAddGroupDialog(context, type: widget.isOffer ? 'offer' : 'group'),
             child: const Icon(Icons.add),
             heroTag: widget.isOffer ? 'add_offer' : 'add_group',
          ) : null,
        );
      },
    );
  }

  Widget _buildSearchBox(LaboratoryProvider provider) {
    return Container(
      padding: const EdgeInsets.all(16),
      color: Theme.of(context).cardColor,
      child: TextField(
        decoration: InputDecoration(
          labelText: Provider.of<L10nProvider>(context).translate('search_hint'),
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: (val) => provider.setSearchQuery(val),
      ),
    );
  }

  Widget _buildGroupCard(LabGroup group, LaboratoryProvider provider, bool isOffer) {
    final permissions = context.read<PermissionProvider>();
    final canModify = permissions.canModifyData;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        title: Text(group.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          '\$${group.price.toStringAsFixed(2)} - ${group.testIds.length} ${Provider.of<L10nProvider>(context).translate('tests_count_label')}${group.description.isNotEmpty ? ' | ${group.description}' : ''}',
          style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
        ),
        children: [
          Padding(
             padding: const EdgeInsets.all(16),
             child: Column(
               crossAxisAlignment: CrossAxisAlignment.start,
               children: [
                 if (isOffer && group.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(group.description, style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.grey)),
                    ),
                 Text(Provider.of<L10nProvider>(context).translate('lab_included_tests'), style: const TextStyle(fontWeight: FontWeight.bold)),
                 const SizedBox(height: 8),
                 Wrap(
                   spacing: 8,
                   runSpacing: 4,
                   children: group.testIds.map((tid) {
                     final test = provider.tests.firstWhere((t) => t.id == tid, orElse: () => LabTest(id: '?', name: 'Unknown', department: '', sampleType: '', unit: '', normalRange: ''));
                     return Chip(
                       label: Text(test.name, style: const TextStyle(fontSize: 12)),
                       backgroundColor: Colors.indigo.shade50,
                       visualDensity: VisualDensity.compact,
                     );
                   }).toList(),
                 ),
                 const SizedBox(height: 16),
                 Row(
                   mainAxisAlignment: MainAxisAlignment.end,
                   children: [
                     ElevatedButton.icon(
                       onPressed: canModify ? () => _selectPatientAndCreateLabOrder(context, group, provider) : null,
                       icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                       label: Text(Provider.of<L10nProvider>(context).translate('order_btn') ?? 'Order'),
                       style: ElevatedButton.styleFrom(
                         backgroundColor: Colors.indigo,
                         foregroundColor: Colors.white,
                       ),
                     ),
                     const SizedBox(width: 8),
                     TextButton.icon(
                       onPressed: canModify ? () => _showAddGroupDialog(context, type: group.type, group: group) : null, 
                       icon: const Icon(Icons.edit), 
                       label: Text(Provider.of<L10nProvider>(context).translate('edit'))
                     ),
                     const SizedBox(width: 8),
                     TextButton.icon(
                       onPressed: canModify ? () => _confirmDeleteGroup(context, group, provider) : null, 
                       icon: const Icon(Icons.delete), 
                       label: Text(Provider.of<L10nProvider>(context).translate('delete')),
                       style: TextButton.styleFrom(foregroundColor: Colors.red),
                     ),
                   ],
                 )
               ],
             ),
          ),
        ],
      ),
    );
  }

  void _showAddGroupDialog(BuildContext context, {required String type, LabGroup? group}) {
    final nameCtrl = TextEditingController(text: group?.name ?? '');
    final priceCtrl = TextEditingController(text: group?.price.toString() ?? '');
    final descCtrl = TextEditingController(text: group?.description ?? '');
    final testSearchCtrl = TextEditingController();
    List<String> selectedTests = List.from(group?.testIds ?? []);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          final provider = context.watch<LaboratoryProvider>();
          final l10n = context.read<L10nProvider>();
          final allTests = provider.tests.where((t) {
            return t.name.toLowerCase().contains(testSearchCtrl.text.toLowerCase()) || 
                   t.department.toLowerCase().contains(testSearchCtrl.text.toLowerCase());
          }).toList();

          return Dialog(
            child: Container(
              width: 500,
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Text(
                    group == null 
                      ? (type == 'offer' ? l10n.translate('lab_offer_create') : l10n.translate('lab_group_create')) 
                      : l10n.translate('edit') + ' ' + (type == 'offer' ? l10n.translate('lab_offer_name') : l10n.translate('lab_group_name')),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: type == 'offer' ? l10n.translate('lab_offer_name') : l10n.translate('lab_group_name'),
                      border: const OutlineInputBorder()
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: l10n.translate('lab_group_price'),
                      prefixText: '\$ ',
                      border: const OutlineInputBorder()
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: descCtrl,
                    decoration: InputDecoration(
                      labelText: l10n.translate('lab_group_desc'),
                      border: const OutlineInputBorder()
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: testSearchCtrl,
                    decoration: InputDecoration(
                      labelText: l10n.translate('lab_search_tests_hint'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: testSearchCtrl.text.isNotEmpty 
                        ? IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => setState(() => testSearchCtrl.clear())) 
                        : null,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (val) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l10n.translate('lab_select_tests'), style: const TextStyle(fontWeight: FontWeight.bold)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(12)),
                        child: Text(l10n.translate('lab_selected_count').replaceFirst('{count}', '${selectedTests.length}'), style: TextStyle(color: Colors.indigo.shade700, fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 200,
                    decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(4)),
                    child: ListView.builder(
                      itemCount: allTests.length,
                      itemBuilder: (context, index) {
                         final test = allTests[index];
                         final isSelected = selectedTests.contains(test.id);
                         return CheckboxListTile(
                           title: Text(test.name),
                           subtitle: Text(test.department, style: const TextStyle(fontSize: 10)),
                           value: isSelected,
                           dense: true,
                           onChanged: context.read<PermissionProvider>().canModifyData ? (val) {
                             setState(() {
                               if (val == true) {
                                 selectedTests.add(test.id);
                               } else {
                                 selectedTests.remove(test.id);
                               }
                             });
                           } : null,
                         );
                      },
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
                      const SizedBox(width: 16),
                      ElevatedButton(
                        onPressed: context.read<PermissionProvider>().canModifyData ? () {
                          if (nameCtrl.text.isEmpty) return;
                          
                          final newGroup = LabGroup(
                            id: group?.id ?? DateTime.now().millisecondsSinceEpoch.toString(), 
                            name: nameCtrl.text, 
                            type: type, 
                            testIds: selectedTests,
                            price: double.tryParse(priceCtrl.text) ?? 0.0,
                            description: descCtrl.text,
                          );

                          if (group != null) {
                             context.read<LaboratoryProvider>().updateGroup(newGroup);
                          } else {
                             context.read<LaboratoryProvider>().addGroup(newGroup);
                          }
                          Navigator.pop(ctx);
                        } : null,
                        child: Text(l10n.translate('save')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          );
        }
      ),
    );
  }

  void _confirmDeleteGroup(BuildContext context, LabGroup group, LaboratoryProvider provider) {
     final l10n = Provider.of<L10nProvider>(context, listen: false);
     showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('lab_delete_item_title')),
        content: Text(l10n.translate('lab_delete_confirm').replaceFirst('{name}', group.name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              provider.deleteGroup(group.id);
              Navigator.pop(ctx);
            } : null,
            child: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _selectPatientAndCreateLabOrder(BuildContext context, LabGroup group, LaboratoryProvider provider) async {
    final l10n = context.read<L10nProvider>();
    final patientProvider = context.read<PatientProvider>();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('xr_select_patient') ?? 'Select Patient'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_search, color: Colors.indigo),
              title: Text(l10n.translate('xr_registered_patient') ?? 'Registered Patient'),
              onTap: () async {
                Navigator.pop(context);
                final Patient? selected = await showSearch<Patient?>(
                  context: context,
                  delegate: _PatientSearchDelegate(patientProvider, l10n),
                );
                if (selected != null) {
                  _executeLabOrder(context, group, selected.id, selected.name);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt_1, color: Colors.orange),
              title: Text(l10n.translate('xr_external_patient') ?? 'External Patient'),
              onTap: () {
                Navigator.pop(context);
                _showExternalPatientDialog(context, group);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showExternalPatientDialog(BuildContext context, LabGroup group) {
    final l10n = context.read<L10nProvider>();
    final TextEditingController nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('xr_external_patient_name') ?? 'External Patient Name'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            hintText: l10n.translate('xr_enter_name') ?? 'Enter full name...',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel') ?? 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameController.text.trim().isEmpty) return;
              Navigator.pop(context);
              _executeLabOrder(context, group, 'external', nameController.text.trim());
            },
            child: Text(l10n.translate('confirm') ?? 'Confirm'),
          ),
        ],
      ),
    );
  }

  void _executeLabOrder(BuildContext context, LabGroup group, String patientId, String patientName) {
    final labProvider = context.read<LaboratoryProvider>();
    final permissionProvider = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();

    final request = LabRequest(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientId: patientId,
      patientName: patientName,
      testIds: group.testIds,
      groupId: group.id,
      groupName: group.name,
      type: 'group',
      results: {},
      date: DateTime.now(),
      status: 'pending',
      requestedByDoctorId: permissionProvider.currentUser?.id,
      requestedByDoctorName: permissionProvider.currentUser?.username,
      totalPrice: group.price,
    );

    labProvider.addRequest(request);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.translate('lab_order_success') ?? 'Lab order created for $patientName'),
        backgroundColor: Colors.green,
      ),
    );
  }
}

class _PatientSearchDelegate extends SearchDelegate<Patient?> {
  final PatientProvider patientProvider;
  final L10nProvider l10n;

  _PatientSearchDelegate(this.patientProvider, this.l10n);

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () => query = '',
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildList();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildList();
  }

  Widget _buildList() {
    final results = patientProvider.patients
        .where((p) => p.name.toLowerCase().contains(query.toLowerCase()) || 
                     p.phone.contains(query))
        .toList();

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final patient = results[index];
        return ListTile(
          title: Text(patient.name),
          subtitle: Text(patient.phone),
          onTap: () => close(context, patient),
        );
      },
    );
  }
}
