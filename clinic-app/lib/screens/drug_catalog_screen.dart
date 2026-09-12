import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/drug_catalog_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/drug.dart';

class DrugCatalogScreen extends StatefulWidget {
  const DrugCatalogScreen({super.key});

  @override
  State<DrugCatalogScreen> createState() => _DrugCatalogScreenState();
}

class _DrugCatalogScreenState extends State<DrugCatalogScreen> {
  String? _selectedCategory;

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final drugProvider = context.watch<DrugCatalogProvider>();
    
    final drugs = _selectedCategory == null 
        ? drugProvider.drugs 
        : drugProvider.drugs.where((d) => d.category == _selectedCategory).toList();

    final categories = drugProvider.drugs
        .map((d) => d.category)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('drug_catalog')),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync Catalog',
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<DrugCatalogProvider>().syncCatalogRemote();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Syncing drug catalog...')),
              );
            } : null,
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _showDrugDialog(context) : null,
          ),
        ],
      ),
      body: Consumer<DrugCatalogProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final drugs = _selectedCategory == null 
              ? provider.drugs 
              : provider.drugs.where((d) => d.category == _selectedCategory).toList();

          final categories = provider.drugs
              .map((d) => d.category)
              .where((c) => c.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Navigation Sidebar
              Container(
                width: 250,
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(right: BorderSide(color: Colors.grey[200]!)),
                ),
                child: ListView(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      color: Colors.blue.withOpacity(0.05),
                      child: Text(
                        l10n.translate('categories'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.blue),
                      ),
                    ),
                    ListTile(
                      leading: Icon(
                        _selectedCategory == null ? Icons.all_inclusive : Icons.radio_button_unchecked,
                        color: _selectedCategory == null ? Colors.blue : Colors.grey,
                      ),
                      title: Text(l10n.translate('desc_all')),
                      selected: _selectedCategory == null,
                      selectedTileColor: Colors.blue.withOpacity(0.1),
                      selectedColor: Colors.blue[700],
                      onTap: () => setState(() => _selectedCategory = null),
                    ),
                    const Divider(),
                    ...categories.map((cat) => ListTile(
                      leading: Icon(
                        _selectedCategory == cat ? Icons.category : Icons.radio_button_unchecked,
                        color: _selectedCategory == cat ? Colors.blue : Colors.grey,
                        size: 20,
                      ),
                      title: Text(cat),
                      selected: _selectedCategory == cat,
                      selectedTileColor: Colors.blue.withOpacity(0.1),
                      selectedColor: Colors.blue[700],
                      onTap: () => setState(() => _selectedCategory = cat),
                    )),
                  ],
                ),
              ),
              
              // Drug List Area
              Expanded(
                child: drugs.isEmpty
                    ? Center(child: Text(l10n.translate('catalog_empty')))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_selectedCategory != null)
                            Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Text(
                                _selectedCategory!,
                                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blue[800],
                                ),
                              ),
                            ),
                          Expanded(child: _buildDrugList(context, drugs, l10n)),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDrugList(BuildContext context, List<Drug> drugs, L10nProvider l10n) {
    final provider = context.read<DrugCatalogProvider>();
    return ListView.builder(
      shrinkWrap: _selectedCategory == null,
      physics: _selectedCategory == null ? const NeverScrollableScrollPhysics() : null,
      itemCount: drugs.length,
      itemBuilder: (context, index) {
        final drug = drugs[index];
        final actualIndex = provider.drugs.indexOf(drug);
        return ListTile(
          title: Text(drug.name),
          subtitle: Text(drug.instructions),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.edit, color: Colors.blue),
                onPressed: context.read<PermissionProvider>().canModifyData ? () => _showDrugDialog(context, existing: drug, index: actualIndex) : null,
              ),
              IconButton(
                icon: const Icon(Icons.delete, color: Colors.red),
                onPressed: context.read<PermissionProvider>().canModifyData ? () => provider.removeDrug(actualIndex) : null,
              ),
            ],
          ),
        );
      },
    );
  }

  void _showDrugDialog(BuildContext context, {Drug? existing, int? index}) {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final instrController = TextEditingController(text: existing?.instructions ?? '');
    final catController = TextEditingController(text: existing?.category ?? _selectedCategory ?? '');
    final allergyController = TextEditingController(text: existing?.allergyTags.join(', ') ?? '');
    bool isPregWarning = existing?.isPregnancyWarning ?? false;
    
    final l10n = context.read<L10nProvider>();
    final drugProvider = context.read<DrugCatalogProvider>();
    
    final existingCategories = drugProvider.drugs
        .map((d) => d.category)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? l10n.translate('add_drug') : l10n.translate('save')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(labelText: l10n.translate('drug_name')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: instrController,
                  decoration: InputDecoration(labelText: l10n.translate('instructions')),
                ),
                const SizedBox(height: 12),
                Autocomplete<String>(
                  initialValue: TextEditingValue(text: catController.text),
                  optionsBuilder: (TextEditingValue textEditingValue) {
                    if (textEditingValue.text.isEmpty) {
                      return existingCategories;
                    }
                    return existingCategories.where((String option) {
                      return option.toLowerCase().contains(textEditingValue.text.toLowerCase());
                    });
                  },
                  onSelected: (String selection) {
                    catController.text = selection;
                  },
                  fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                    controller.addListener(() {
                      catController.text = controller.text;
                    });
                    
                    return TextField(
                      controller: controller,
                      focusNode: focusNode,
                      decoration: InputDecoration(
                        labelText: 'Category',
                        hintText: 'e.g., Antibiotic, Analgesic',
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: allergyController,
                  decoration: InputDecoration(
                    labelText: l10n.translate('allergy_tags'),
                    hintText: 'e.g., Penicillin, Sulfa (comma separated)',
                  ),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  title: Text(l10n.translate('pregnancy_warning')),
                  value: isPregWarning,
                  onChanged: (val) {
                    setDialogState(() {
                      isPregWarning = val ?? false;
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                final drug = Drug(
                  id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                  name: nameController.text,
                  instructions: instrController.text,
                  category: catController.text.trim(),
                  allergyTags: allergyController.text
                      .split(',')
                      .map((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList(),
                  isPregnancyWarning: isPregWarning,
                );
                final provider = context.read<DrugCatalogProvider>();
                if (existing == null) {
                  provider.addDrug(drug);
                } else if (index != null) {
                  provider.updateDrug(index, drug);
                }
                Navigator.pop(context);
              } : null,
              child: Text(l10n.translate('save')),
            ),
          ],
        ),
      ),
    );
  }
}
