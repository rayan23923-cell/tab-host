import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/l10n_provider.dart';
import '../models/ticket_template.dart';
import 'ticket_designer_screen.dart';

class TemplateListScreen extends StatelessWidget {
  const TemplateListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ticketProvider = Provider.of<TicketProvider>(context);
    final l10n = context.watch<L10nProvider>();

    // Group templates by type
    final hotspotTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.hotspot);
    final drugTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.drugDescription);
    final extractionTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.extraction);
    final instructionTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.instruction);
    final queueTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.queueTicket);
    final prescriptionTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.prescription);
    final treatmentPlanTemplates = ticketProvider.getTemplatesByType(TicketTemplateType.treatmentPlan);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ticket Templates'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => _showNewTemplateDialog(context, ticketProvider),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (hotspotTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'Hotspot Tickets', Icons.wifi),
            ...hotspotTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
            const SizedBox(height: 16),
          ],
          if (drugTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'Drug Descriptions', Icons.medication),
            ...drugTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
            const SizedBox(height: 16),
          ],
          if (extractionTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'Extraction Instructions', Icons.medical_services),
            ...extractionTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
            const SizedBox(height: 16),
          ],
          if (instructionTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'General Instructions', Icons.description),
            ...instructionTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
            const SizedBox(height: 16),
          ],
          if (queueTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'Queue Tickets', Icons.queue),
            ...queueTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
            const SizedBox(height: 16),
          ],
          if (prescriptionTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'Prescriptions', Icons.receipt_long),
            ...prescriptionTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
            const SizedBox(height: 16),
          ],
          if (treatmentPlanTemplates.isNotEmpty) ...[
            _buildSectionHeader(context, 'Treatment Plans', Icons.assignment),
            ...treatmentPlanTemplates.map((t) => _buildTemplateCard(context, ticketProvider, t)),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).primaryColor),
          const SizedBox(width: 8),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).primaryColor,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildTemplateCard(BuildContext context, TicketProvider provider, TicketTemplate template) {
    final l10n = context.read<L10nProvider>();
    final isCurrentTemplate = provider.currentTemplateId == template.id;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: isCurrentTemplate ? 4 : 1,
      color: isCurrentTemplate ? Theme.of(context).primaryColor.withOpacity(0.1) : null,
      child: ListTile(
        leading: Icon(
          _getIconForType(template.type),
          color: isCurrentTemplate ? Theme.of(context).primaryColor : null,
        ),
        title: Text(
          template.name,
          style: TextStyle(
            fontWeight: isCurrentTemplate ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        subtitle: Text(
          '${template.elements.length} elements • ${_formatDate(template.updatedAt)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) => _handleAction(context, provider, template, action),
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit), SizedBox(width: 8), Text('Edit Design')])),
            const PopupMenuItem(value: 'rename', child: Row(children: [Icon(Icons.text_fields), SizedBox(width: 8), Text('Rename')])),
            const PopupMenuItem(value: 'duplicate', child: Row(children: [Icon(Icons.copy), SizedBox(width: 8), Text('Duplicate')])),
            if (provider.templates.length > 1)
              const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red), SizedBox(width: 8), Text('Delete')])),
          ],
        ),
        onTap: () async {
          await provider.switchTemplate(template.id);
          if (context.mounted) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const TicketDesignerScreen()),
            );
          }
        },
      ),
    );
  }

  IconData _getIconForType(TicketTemplateType type) {
    switch (type) {
      case TicketTemplateType.hotspot:
        return Icons.wifi;
      case TicketTemplateType.drugDescription:
        return Icons.medication;
      case TicketTemplateType.extraction:
        return Icons.medical_services;
      case TicketTemplateType.instruction:
        return Icons.description;
      case TicketTemplateType.queueTicket:
        return Icons.queue;
      case TicketTemplateType.prescription:
        return Icons.receipt_long;
      case TicketTemplateType.treatmentPlan:
        return Icons.assignment;
    }
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    
    if (diff.inDays == 0) {
      if (diff.inHours == 0) {
        return '${diff.inMinutes}m ago';
      }
      return '${diff.inHours}h ago';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}d ago';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }

  void _handleAction(BuildContext context, TicketProvider provider, TicketTemplate template, String action) {
    switch (action) {
      case 'edit':
        provider.switchTemplate(template.id);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const TicketDesignerScreen()),
        );
        break;
      case 'rename':
        _showRenameDialog(context, provider, template);
        break;
      case 'duplicate':
        provider.duplicateTemplate(template.id);
        break;
      case 'delete':
        _showDeleteDialog(context, provider, template);
        break;
    }
  }

  void _showNewTemplateDialog(BuildContext context, TicketProvider provider) {
    final controller = TextEditingController();
    TicketTemplateType selectedType = TicketTemplateType.drugDescription;
    final l10n = context.read<L10nProvider>();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(scrollable: true, 
          title: const Text('New Template'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Template Name',
                  hintText: 'e.g., Amoxicillin 500mg',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<TicketTemplateType>(
                value: selectedType,
                isExpanded: true, // Fix overflow
                decoration: const InputDecoration(labelText: 'Template Type'),
                items: [
                  DropdownMenuItem(
                    value: TicketTemplateType.hotspot,
                    child: Row(children: const [Icon(Icons.wifi), SizedBox(width: 8), Expanded(child: Text('Hotspot Ticket', overflow: TextOverflow.ellipsis))]),
                  ),
                  DropdownMenuItem(
                    value: TicketTemplateType.drugDescription,
                    child: Row(children: const [Icon(Icons.medication), SizedBox(width: 8), Expanded(child: Text('Drug Description', overflow: TextOverflow.ellipsis))]),
                  ),
                  DropdownMenuItem(
                    value: TicketTemplateType.extraction,
                    child: Row(children: const [Icon(Icons.medical_services), SizedBox(width: 8), Expanded(child: Text('Extraction Instructions', overflow: TextOverflow.ellipsis))]),
                  ),
                  DropdownMenuItem(
                    value: TicketTemplateType.instruction,
                    child: Row(children: const [Icon(Icons.description), SizedBox(width: 8), Expanded(child: Text('General Instructions', overflow: TextOverflow.ellipsis))]),
                  ),
                  DropdownMenuItem(
                    value: TicketTemplateType.queueTicket,
                    child: Row(children: const [Icon(Icons.queue), SizedBox(width: 8), Expanded(child: Text('Queue Ticket', overflow: TextOverflow.ellipsis))]),
                  ),
                  DropdownMenuItem(
                    value: TicketTemplateType.prescription,
                    child: Row(children: const [Icon(Icons.receipt_long), SizedBox(width: 8), Expanded(child: Text('Prescription', overflow: TextOverflow.ellipsis))]),
                  ),
                  DropdownMenuItem(
                    value: TicketTemplateType.treatmentPlan,
                    child: Row(children: const [Icon(Icons.assignment), SizedBox(width: 8), Expanded(child: Text('Treatment Plan', overflow: TextOverflow.ellipsis))]),
                  ),
                ],
                onChanged: (type) {
                  if (type != null) setState(() => selectedType = type);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
            ElevatedButton(
              onPressed: () {
                if (controller.text.isNotEmpty) {
                  provider.createTemplate(controller.text, selectedType);
                  Navigator.pop(context);
                }
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRenameDialog(BuildContext context, TicketProvider provider, TicketTemplate template) {
    final controller = TextEditingController(text: template.name);
    final l10n = context.read<L10nProvider>();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: const Text('Rename Template'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Template Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                provider.renameTemplate(template.id, controller.text);
                Navigator.pop(context);
              }
            },
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
  }

  void _showDeleteDialog(BuildContext context, TicketProvider provider, TicketTemplate template) {
    final l10n = context.read<L10nProvider>();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Template'),
        content: Text('Are you sure you want to delete "${template.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              provider.deleteTemplate(template.id);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
