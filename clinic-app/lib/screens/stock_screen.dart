import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/stock_material.dart';
import '../providers/stock_provider.dart';
import '../providers/permission_provider.dart';

class StockScreen extends StatelessWidget {
  const StockScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stock Management'),
          actions: [
            IconButton(
              icon: const Icon(Icons.sync),
              tooltip: 'Sync Stock',
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                context.read<StockProvider>().syncStockRemote();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Syncing stock...')),
                );
              } : null,
            ),
            IconButton(
              icon: const Icon(Icons.settings),
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showSettingsDialog(context) : null,
            ),
          ],
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            dividerColor: Colors.transparent,
            tabs: [
              Tab(text: 'All Materials'),
              Tab(text: 'Alerts (Low/Expiring)'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _StockList(filter: 'all'),
            _StockList(filter: 'alerts'),
          ],
        ),
        floatingActionButton: context.watch<PermissionProvider>().canModifyData ? FloatingActionButton(
          onPressed: () => _showEditDialog(context),
          child: const Icon(Icons.add),
        ) : null,
      ),
    );
  }

  void _showEditDialog(BuildContext context, [StockMaterial? material]) {
    showDialog(
      context: context,
      builder: (context) => _EditStockDialog(material: material),
    );
  }

  void _showSettingsDialog(BuildContext context) {
    final provider = context.read<StockProvider>();
    final daysController = TextEditingController(text: provider.expirationWarningDays.toString());
    final thresholdController = TextEditingController(text: provider.defaultLowStockThreshold.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: const Text('Stock Settings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: daysController,
              decoration: const InputDecoration(
                labelText: 'Expiration Warning (Days)',
                helperText: 'Warn before X days',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: thresholdController,
              decoration: const InputDecoration(
                labelText: 'Default Low Stock Threshold',
                helperText: 'Default value for new items',
              ),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              final days = int.tryParse(daysController.text);
              final threshold = int.tryParse(thresholdController.text);
              context.read<StockProvider>().updateSettings(
                expirationDays: days,
                defaultLowStock: threshold,
              );
              Navigator.pop(ctx);
            } : null,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _StockList extends StatelessWidget {
  final String filter;

  const _StockList({Key? key, required this.filter}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Consumer<StockProvider>(
      builder: (context, provider, child) {
        List<StockMaterial> materials;
        if (filter == 'alerts') {
          materials = [...provider.lowStockMaterials, ...provider.expiringMaterials].toSet().toList(); // Unique
        } else {
          materials = provider.materials;
        }

        if (materials.isEmpty) {
          return Center(child: Text(filter == 'alerts' ? 'No alerts' : 'No materials in stock'));
        }

        return ListView.builder(
          itemCount: materials.length,
          itemBuilder: (context, index) {
            final material = materials[index];
            return _StockTile(material: material);
          },
        );
      },
    );
  }
}

class _StockTile extends StatelessWidget {
  final StockMaterial material;

  const _StockTile({Key? key, required this.material}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isLow = material.isLowStock;
    final isExpired = material.isExpired;
    // Check expiring soon logic locally or rely on provider if needed, 
    // but here we need to know the days. Let's get it from provider.
    final warningDays = context.read<StockProvider>().expirationWarningDays;
    bool isExpiringSoon = false;
    if (material.expirationDate != null && !isExpired) {
        final diff = material.expirationDate!.difference(DateTime.now()).inDays;
        isExpiringSoon = diff >= 0 && diff <= warningDays;
    }

    Color? statusColor;
    if (isExpired) statusColor = Colors.red.shade100;
    else if (isLow || isExpiringSoon) statusColor = Colors.orange.shade100;

    return Card(
      color: statusColor,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: ListTile(
        title: Text(material.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Qty: ${material.quantity} | Threshold: ${material.lowStockThreshold}'),
            Text('Price: \$${material.price.toStringAsFixed(2)}'),
            if (material.expirationDate != null)
              Text(
                'Expires: ${DateFormat('yyyy-MM-dd').format(material.expirationDate!)}' +
                    (isExpired ? ' (EXPIRED)' : isExpiringSoon ? ' (SOON)' : ''),
                style: TextStyle(
                  color: isExpired ? Colors.red : (isExpiringSoon ? Colors.orange[800] : Colors.grey[700]),
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.blue),
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditDialog(context, material) : null,
            ),
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _confirmDelete(context, material) : null,
            ),
          ],
        ),
      ),
    );
  }
  
  void _showEditDialog(BuildContext context, StockMaterial? material) {
    showDialog(
      context: context,
      builder: (context) => _EditStockDialog(material: material),
    );
  }

  void _confirmDelete(BuildContext context, StockMaterial material) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Material'),
        content: Text('Are you sure you want to delete ${material.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              context.read<StockProvider>().deleteMaterial(material.id);
              Navigator.pop(ctx);
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}

class _EditStockDialog extends StatefulWidget {
  final StockMaterial? material;

  const _EditStockDialog({Key? key, this.material}) : super(key: key);

  @override
  _EditStockDialogState createState() => _EditStockDialogState();
}

class _EditStockDialogState extends State<_EditStockDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _qtyController = TextEditingController();
  final _priceController = TextEditingController();
  final _thresholdController = TextEditingController();
  DateTime? _expirationDate;

  @override
  void initState() {
    super.initState();
    if (widget.material != null) {
      _nameController.text = widget.material!.name;
      _qtyController.text = widget.material!.quantity.toString();
      _priceController.text = widget.material!.price.toString();
      _thresholdController.text = widget.material!.lowStockThreshold.toString();
      _expirationDate = widget.material!.expirationDate;
    } else {
      // Use default threshold from provider
      final defaultThreshold = context.read<StockProvider>().defaultLowStockThreshold;
      _thresholdController.text = defaultThreshold.toString(); 
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.material == null ? 'Add Material' : 'Edit Material'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (val) => val!.isEmpty ? 'Required' : null,
              ),
              TextFormField(
                controller: _qtyController,
                decoration: const InputDecoration(labelText: 'Quantity'),
                keyboardType: TextInputType.number,
                validator: (val) => val!.isEmpty ? 'Required' : null,
              ),
              TextFormField(
                controller: _priceController,
                decoration: const InputDecoration(labelText: 'Price'),
                keyboardType: TextInputType.number,
              ),
              TextFormField(
                controller: _thresholdController,
                decoration: const InputDecoration(labelText: 'Low Stock Threshold'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(_expirationDate == null
                      ? 'No Expiration Date'
                      : 'Exp: ${DateFormat('yyyy-MM-dd').format(_expirationDate!)}'),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _expirationDate ?? DateTime.now(),
                        firstDate: DateTime.now().subtract(const Duration(days: 365)),
                        lastDate: DateTime.now().add(const Duration(days: 3650)),
                      );
                      if (picked != null) {
                        setState(() => _expirationDate = picked);
                      }
                    },
                    child: const Text('Pick Date'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: context.read<PermissionProvider>().canModifyData ? () {
            if (_formKey.currentState!.validate()) {
              final newMaterial = StockMaterial(
                id: widget.material?.id ?? const Uuid().v4(),
                name: _nameController.text,
                quantity: int.parse(_qtyController.text),
                price: double.tryParse(_priceController.text) ?? 0.0,
                lowStockThreshold: int.tryParse(_thresholdController.text) ?? 5,
                expirationDate: _expirationDate,
              );

              if (widget.material == null) {
                context.read<StockProvider>().addMaterial(newMaterial);
              } else {
                context.read<StockProvider>().updateMaterial(newMaterial);
              }
              Navigator.pop(context);
            }
            } : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
