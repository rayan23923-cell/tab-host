import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/service_provider.dart';
import '../providers/permission_provider.dart';
import '../models/service_item.dart';
import '../utils/number_formatter.dart';

class ServicesManagementScreen extends StatefulWidget {
  const ServicesManagementScreen({super.key});

  @override
  State<ServicesManagementScreen> createState() => _ServicesManagementScreenState();
}

class _ServicesManagementScreenState extends State<ServicesManagementScreen> {
  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ServiceProvider>();
    final services = provider.services;
    final permissionProvider = context.watch<PermissionProvider>();
    final canModify = permissionProvider.canModifyData;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Services & Costs'),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync Services',
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<ServiceProvider>().syncServicesRemote();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Syncing services...')),
              );
            } : null,
          ),
        ],
      ),
      body: ListView.separated(
        itemCount: services.length,
        separatorBuilder: (ctx, i) => const Divider(),
        itemBuilder: (ctx, i) {
          final service = services[i];
          return ListTile(
            title: Text(service.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Cost: \$${service.cost.toStringAsFixed(2)}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit, color: Colors.blue),
                  onPressed: canModify ? () => _showAddEditDialog(context, service) : null,
                ),
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: canModify ? () => _confirmDelete(context, service) : null,
                ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: canModify ? FloatingActionButton(
        onPressed: () => _showAddEditDialog(context),
        child: const Icon(Icons.add),
      ) : null,
    );
  }

  void _showAddEditDialog(BuildContext context, [ServiceItem? service]) {
    final nameController = TextEditingController(text: service?.name ?? '');
    final costController = TextEditingController(text: service?.cost.toString() ?? '');
    final expenseController = TextEditingController(text: service?.expense.toString() ?? '0');
    final doctorPercentageController = TextEditingController(text: service?.doctorPercentage.toString() ?? '0');
    final isEditing = service != null;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          final cost = double.tryParse(costController.text.trim()) ?? 0.0;
          final expense = double.tryParse(expenseController.text.trim()) ?? 0.0;
          final doctorPercentage = double.tryParse(doctorPercentageController.text.trim()) ?? 0.0;
          
          final income = cost - expense;
          final doctorShare = income * (doctorPercentage / 100);
          final netIncome = income - doctorShare;

          return AlertDialog(
            title: Text(isEditing ? 'Edit Service' : 'Add Service'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'Service Name'),
                    textCapitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: costController,
                    decoration: const InputDecoration(
                      labelText: 'Price (Charged to Patient)',
                      prefixText: 'IQD ',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: expenseController,
                    decoration: const InputDecoration(
                      labelText: 'Clinic Expense/Cost',
                      prefixText: 'IQD ',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: doctorPercentageController,
                    decoration: const InputDecoration(
                      labelText: 'Doctor Percentage',
                      suffixText: '%',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.teal.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Financial Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 8),
                        _buildFinancialRow('Income', income),
                        _buildFinancialRow('Doctor Share', doctorShare),
                        const Divider(),
                        _buildFinancialRow('Net Income', netIncome, isBold: true),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: context.read<PermissionProvider>().canModifyData ? () {
                  final name = nameController.text.trim();
                  
                  if (name.isNotEmpty) {
                     if (isEditing) {
                       context.read<ServiceProvider>().updateService(
                         service.id, 
                         name, 
                         cost,
                         expense: expense,
                         doctorPercentage: doctorPercentage,
                       );
                     } else {
                       context.read<ServiceProvider>().addService(
                         name, 
                         cost,
                         expense: expense,
                         doctorPercentage: doctorPercentage,
                       );
                     }
                     Navigator.pop(ctx);
                  }
                } : null,
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFinancialRow(String label, double value, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 12, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
          Text(
            formatCurrencyWithSuffix(value),
            style: TextStyle(fontSize: 12, fontWeight: isBold ? FontWeight.bold : FontWeight.normal, color: Colors.teal.shade700),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, ServiceItem service) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Service?'),
        content: Text('Are you sure you want to delete "${service.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
             onPressed: context.read<PermissionProvider>().canModifyData ? () {
               context.read<ServiceProvider>().deleteService(service.id);
               Navigator.pop(ctx);
             } : null,
             child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}
