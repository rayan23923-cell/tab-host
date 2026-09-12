import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../utils/permission_constants.dart';

class RoleTemplatesScreen extends StatefulWidget {
  const RoleTemplatesScreen({super.key});

  @override
  State<RoleTemplatesScreen> createState() => _RoleTemplatesScreenState();
}

class _RoleTemplatesScreenState extends State<RoleTemplatesScreen> {
  UserRole _selectedRole = UserRole.reception;
  List<String> _selectedPermissions = [];

  @override
  void initState() {
    super.initState();
    _loadRolePermissions();
  }

  void _loadRolePermissions() {
    final permissions = context.read<PermissionProvider>();
    setState(() {
      _selectedPermissions = permissions.getRoleTemplate(_selectedRole);
    });
  }

  Future<void> _saveRoleTemplate() async {
    final permissions = context.read<PermissionProvider>();
    await permissions.updateRoleTemplate(_selectedRole, _selectedPermissions);
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${_selectedRole.toString().split('.').last.toUpperCase()} role template updated'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  void _togglePermission(String feature, bool? value) {
    setState(() {
      if (value == true) {
        if (!_selectedPermissions.contains(feature)) {
          _selectedPermissions.add(feature);
        }
      } else {
        _selectedPermissions.remove(feature);
      }
    });
  }

  void _toggleGroup(PermissionGroup group, bool selectAll) {
    setState(() {
      final allGroupPerms = group.allPermissions;
      for (var feature in allGroupPerms) {
        if (selectAll) {
          if (!_selectedPermissions.contains(feature)) {
            _selectedPermissions.add(feature);
          }
        } else {
          _selectedPermissions.remove(feature);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Role Permission Templates'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: context.read<PermissionProvider>().canModifyData ? _saveRoleTemplate : null,
            tooltip: 'Save Template',
          ),
        ],
      ),
      body: Column(
        children: [
          // Role Selector
          Container(
            padding: const EdgeInsets.all(16),
            color: Theme.of(context).primaryColor.withOpacity(0.1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Role to Configure',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: UserRole.values.map((role) {
                    final isSelected = role == _selectedRole;
                    return ChoiceChip(
                      label: Text(context.read<L10nProvider>().translate(role.toString().split('.').last)),
                      selected: isSelected,
                      onSelected: context.read<PermissionProvider>().canModifyData ? (selected) {
                        if (selected) {
                          setState(() {
                            _selectedRole = role;
                            _selectedPermissions = context.read<PermissionProvider>().getRoleTemplate(role);
                          });
                        }
                      } : null,
                      selectedColor: Theme.of(context).primaryColor,
                      labelStyle: TextStyle(
                        color: isSelected ? Colors.white : null,
                        fontWeight: isSelected ? FontWeight.bold : null,
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          
          Expanded(
            child: ListView(
              children: [
                ...kPermissionGroups.map((group) => _buildPermissionGroupCard(context, group)),
                const SizedBox(height: 80),
              ],
            ),
          ),
          
          // Save Button
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 4,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: context.read<PermissionProvider>().canModifyData ? _saveRoleTemplate : null,
                icon: const Icon(Icons.save),
                label: Text('Save ${context.read<L10nProvider>().translate(_selectedRole.toString().split('.').last)} Template'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionGroupCard(BuildContext context, PermissionGroup group) {
    final allPerms = group.allPermissions;
    final selectedCount = allPerms.where((p) => _selectedPermissions.contains(p)).length;
    final totalCount = allPerms.length;
    final isPartiallySelected = selectedCount > 0 && selectedCount < totalCount;
    final isFullySelected = selectedCount == totalCount;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: ExpansionTile(
        leading: Icon(group.icon, color: Theme.of(context).primaryColor),
        title: Text(group.label, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('$selectedCount / $totalCount selected'),
        children: [
          // Header Actions
          Container(
            color: Colors.grey.withOpacity(0.05),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Spacer(),
                TextButton.icon(
                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _toggleGroup(group, true) : null,
                  icon: const Icon(Icons.check_box_outlined, size: 18),
                  label: const Text('Select All'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _toggleGroup(group, false) : null,
                  icon: const Icon(Icons.check_box_outline_blank, size: 18),
                  label: const Text('Clear'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          
          // 1. Access Permission (Main Toggle)
          CheckboxListTile(
            title: Text(context.read<L10nProvider>().translate(group.id), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ID: ${group.accessPermission}', style: const TextStyle(fontSize: 10, color: Colors.grey)),
                Text(
                  context.read<L10nProvider>().translate('${group.id}_desc'),
                  style: const TextStyle(fontSize: 11, color: Colors.blueGrey),
                ),
              ],
            ),
            value: _selectedPermissions.contains(group.accessPermission),
            onChanged: context.read<PermissionProvider>().canModifyData ? (val) => _togglePermission(group.accessPermission, val) : null,
            dense: true,
            activeColor: Theme.of(context).primaryColor,
          ),

          // 2. CRUD Row (if applicable)
          if (group.hasCrud) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(context.read<L10nProvider>().translate('actions'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
            ),
            Row(
              children: [
                if (group.createPermission != null)
                  Expanded(
                    child: _buildCompactCheckbox(context.read<L10nProvider>().translate('create'), group.createPermission!, group.id),
                  ),
                if (group.editPermission != null)
                  Expanded(
                    child: _buildCompactCheckbox(context.read<L10nProvider>().translate('edit'), group.editPermission!, group.id),
                  ),
                if (group.deletePermission != null)
                  Expanded(
                    child: _buildCompactCheckbox(context.read<L10nProvider>().translate('delete'), group.deletePermission!, group.id),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],

          // 3. Extra Permissions
          if (group.extraPermissions.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Specific Features', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
            ),
            ...group.extraPermissions.entries.map((entry) {
              return CheckboxListTile(
                title: Text(entry.key),
                subtitle: Text(
                  context.read<L10nProvider>().translate('${entry.value}_desc'),
                  style: const TextStyle(fontSize: 11, color: Colors.blueGrey),
                ),
                value: _selectedPermissions.contains(entry.value),
                onChanged: context.read<PermissionProvider>().canModifyData ? (val) => _togglePermission(entry.value, val) : null,
                dense: true,
                visualDensity: VisualDensity.compact,
              );
            }),
          ]
        ],
      ),
    );
  }

  Widget _buildCompactCheckbox(String label, String permission, String groupId) {
    final l10n = context.read<L10nProvider>();
    String descKey = permission;
    // Handle cases where permission is e.g. 'patients_create' becomes 'patients_create_desc'
    if (!descKey.endsWith('_desc')) {
      descKey = '${descKey}_desc';
    }
    
    return Tooltip(
      message: l10n.translate(descKey),
      child: InkWell(
        onTap: () {
          final current = _selectedPermissions.contains(permission);
          _togglePermission(permission, !current);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                height: 24,
                width: 24,
                child: Checkbox(
                  value: _selectedPermissions.contains(permission),
                  onChanged: context.read<PermissionProvider>().canModifyData ? (val) => _togglePermission(permission, val) : null,
                ),
              ),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}
