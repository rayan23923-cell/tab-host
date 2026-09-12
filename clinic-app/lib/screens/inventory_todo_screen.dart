import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/stock_provider.dart';
import '../providers/todo_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/pharmacy_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/stock_material.dart';
import '../models/todo_item.dart';
import '../models/pharmacy_drug.dart';

class InventoryTodoScreen extends StatelessWidget {
  const InventoryTodoScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('inventory_todo_title')),
      ),
      body: Consumer4<StockProvider, PharmacyProvider, ToDoProvider, PermissionProvider>(
        builder: (context, stockProvider, pharmacyProvider, todoProvider, permissionProvider, child) {
          final lowStock = stockProvider.lowStockMaterials;
          final expiring = stockProvider.expiringMaterials;
          
          // Pharmacy alerts
          final lowStockDrugs = pharmacyProvider.drugs.where((d) => d.isLowStock).toList();
          final expiringDrugs = pharmacyProvider.drugs.where((d) => d.isExpiringSoon || d.isExpired).toList();
          
          // Filter manual todo items that might be related to inventory
          final inventoryTasks = todoProvider.items.where((item) {
            final title = item.title.toLowerCase();
            return !item.isCompleted && (
              title.contains('stock') || 
              title.contains('inventory') || 
              title.contains('buy') || 
              title.contains('order') || 
              title.contains('material') ||
              title.contains('drug') ||
              title.contains('pharmacy') ||
              title.contains('مخزون') ||
              title.contains('نقص') ||
              title.contains('شراء') ||
              title.contains('دواء') ||
              title.contains('صيدلية') ||
              title.contains('طلب') ||
              title.contains('مواد')
            );
          }).toList();

          if (lowStock.isEmpty && expiring.isEmpty && lowStockDrugs.isEmpty && expiringDrugs.isEmpty && inventoryTasks.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey),
                  const SizedBox(height: 16),
                  Text(l10n.translate('no_inventory_alerts'), style: const TextStyle(color: Colors.grey, fontSize: 18)),
                ],
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (lowStock.isNotEmpty) ...[
                _buildSectionHeader(l10n.translate('low_stock_materials'), Icons.warning_amber_rounded, Colors.orange),
                ...lowStock.map((m) => _StockAlertTile(material: m, type: 'Low Stock')),
                const SizedBox(height: 24),
              ],
              if (expiring.isNotEmpty) ...[
                _buildSectionHeader(l10n.translate('expiring_materials'), Icons.timer_outlined, Colors.red),
                ...expiring.map((m) => _StockAlertTile(material: m, type: 'Expiring')),
                const SizedBox(height: 24),
              ],
              if (lowStockDrugs.isNotEmpty) ...[
                _buildSectionHeader(l10n.translate('low_stock_drugs'), Icons.medication_outlined, Colors.deepOrange),
                ...lowStockDrugs.map((d) => _PharmacyAlertTile(drug: d, type: 'Low Stock')),
                const SizedBox(height: 24),
              ],
              if (expiringDrugs.isNotEmpty) ...[
                _buildSectionHeader(l10n.translate('expiring_drugs'), Icons.event_busy_outlined, Colors.redAccent),
                ...expiringDrugs.map((d) => _PharmacyAlertTile(drug: d, type: 'Expiring')),
                const SizedBox(height: 24),
              ],
              if (inventoryTasks.isNotEmpty) ...[
                _buildSectionHeader(l10n.translate('related_tasks'), Icons.assignment_outlined, Colors.blue),
                ...inventoryTasks.map((t) => _TaskTile(task: t, todoProvider: todoProvider)),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Text(
            title,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color.withOpacity(0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class _StockAlertTile extends StatelessWidget {
  final StockMaterial material;
  final String type;

  const _StockAlertTile({required this.material, required this.type});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final isExpired = material.isExpired;
    final color = type == 'Low Stock' ? Colors.orange : Colors.red;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withOpacity(0.1),
          child: Icon(type == 'Low Stock' ? Icons.trending_down : Icons.event_busy, color: color),
        ),
        title: Text(material.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          type == 'Low Stock' 
            ? l10n.translate('stock_remaining_msg')
                .replaceFirst('{count}', material.quantity.toString())
                .replaceFirst('{threshold}', material.lowStockThreshold.toString())
            : isExpired 
              ? l10n.translate('expired_on_msg').replaceFirst('{date}', DateFormat('yyyy-MM-dd').format(material.expirationDate!))
              : l10n.translate('expires_soon_msg').replaceFirst('{date}', DateFormat('yyyy-MM-dd').format(material.expirationDate!)),
          style: TextStyle(color: isExpired ? Colors.red : null),
        ),
        trailing: ElevatedButton(
          onPressed: () {
            Navigator.pushNamed(context, '/stock');
          },
          child: Text(l10n.translate('manage')),
        ),
      ),
    );
  }
}

class _PharmacyAlertTile extends StatelessWidget {
  final PharmacyDrug drug;
  final String type;

  const _PharmacyAlertTile({required this.drug, required this.type});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final isExpired = drug.isExpired;
    final color = type == 'Low Stock' ? Colors.deepOrange : Colors.redAccent;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withOpacity(0.1),
          child: Icon(type == 'Low Stock' ? Icons.trending_down : Icons.event_busy, color: color),
        ),
        title: Text(drug.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          type == 'Low Stock' 
            ? l10n.translate('stock_remaining_msg')
                .replaceFirst('{count}', drug.quantity.toString())
                .replaceFirst('{threshold}', drug.lowStockThreshold.toString())
            : isExpired 
              ? l10n.translate('expired_on_msg').replaceFirst('{date}', DateFormat('yyyy-MM-dd').format(drug.expirationDate!))
              : l10n.translate('expires_soon_msg').replaceFirst('{date}', DateFormat('yyyy-MM-dd').format(drug.expirationDate!)),
          style: TextStyle(color: isExpired ? Colors.red : null),
        ),
        trailing: ElevatedButton(
          onPressed: () {
            Navigator.pushNamed(context, '/pharmacy');
          },
          child: Text(l10n.translate('manage')),
        ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  final ToDoItem task;
  final ToDoProvider todoProvider;

  const _TaskTile({required this.task, required this.todoProvider});

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 8),
      child: CheckboxListTile(
        value: task.isCompleted,
        title: Text(task.title),
        subtitle: Text(l10n.translate('created_on_msg').replaceFirst('{date}', DateFormat('yyyy-MM-dd').format(task.createdAt))),
        onChanged: (val) {
          todoProvider.toggleItem(task.id);
        },
      ),
    );
  }
}
