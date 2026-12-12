import 'package:flutter/material.dart';

class PermissionGroup {
  final String id;
  final String label;
  final IconData icon;
  final bool hasCrud;
  
  // Base permissions (usually just 'id' or 'id_view')
  final String accessPermission;
  
  // CRUD permissions
  final String? createPermission;
  final String? editPermission;
  final String? deletePermission;
  
  // Extra specific permissions (label -> code)
  final Map<String, String> extraPermissions;

  const PermissionGroup({
    required this.id,
    required this.label,
    required this.icon,
    this.hasCrud = false,
    String? accessOverride,
    this.createPermission,
    this.editPermission,
    this.deletePermission,
    this.extraPermissions = const {},
  }) : accessPermission = accessOverride ?? id;

  List<String> get allPermissions {
    final list = [accessPermission];
    if (createPermission != null) list.add(createPermission!);
    if (editPermission != null) list.add(editPermission!);
    if (deletePermission != null) list.add(deletePermission!);
    list.addAll(extraPermissions.values);
    return list;
  }
}

// Define all permission groups here
const List<PermissionGroup> kPermissionGroups = [
  // --- Core Modules ---
  PermissionGroup(
    id: 'patients',
    label: 'Patients',
    icon: Icons.people,
    hasCrud: true,
    createPermission: 'patients_create',
    editPermission: 'patients_edit',
    deletePermission: 'patients_delete',
    extraPermissions: {
      'Basic Info Tab': 'patient_tabs_basic',
      'Anamnesis Tab': 'patient_tabs_anamnesis',
      'Photos Tab': 'patient_tabs_photos',
      'Radiographs Tab': 'patient_tabs_radiographs',
      'STL / 3D Scans Tab': 'patient_tabs_stl',
      'Dental Chart Tab': 'patient_tabs_dental_chart',
      'Periodontal Chart Tab': 'patient_tabs_perio',
      'Orthodontic Chart Tab': 'patient_tabs_ortho',
      'Oral Exam Tab': 'patient_tabs_oral_exam',
      'Treatment Plan Tab': 'patient_tabs_treatment_plan',
      'Prescription Tab': 'patient_tabs_prescription',
      'Ratings Tab': 'patient_tabs_ratings',
      'Follow Ups Tab': 'patient_tabs_follow_ups',
      'Costs Tab': 'patient_tabs_costs',
      'X-Ray Request Tab': 'patient_tabs_xray',
      'Laboratory Tab': 'laboratory_view',
      'Cosmetic Tab': 'cosmetic_view',
      'Show Patient List': 'patients_list',
    },
  ),
  PermissionGroup(
    id: 'pharmacy',
    label: 'Pharmacy',
    icon: Icons.local_pharmacy,
    hasCrud: true,
    createPermission: 'pharmacy_create',
    editPermission: 'pharmacy_edit',
    deletePermission: 'pharmacy_delete',
    extraPermissions: {
      'Home & Alerts': 'pharmacy_tabs_alerts',
      'Sales': 'pharmacy_tabs_sales',
      'Prescriptions waiting (in Sales)': 'pharmacy_tabs_pending',
      'Inventory': 'pharmacy_tabs_inventory',
      'Receiving stock': 'pharmacy_tabs_smart_add',
      'Reports & History': 'pharmacy_tabs_history',
      'Settings: Drug Categories': 'pharmacy_tabs_drug_cats',
      'Settings: Dosage Forms': 'pharmacy_tabs_form_cats',
      'Settings: Boxes / Storage': 'pharmacy_tabs_boxes',
      'Settings: Suppliers': 'pharmacy_tabs_suppliers',
      'Settings: Label Printing': 'pharmacy_tabs_label',
      'Returns': 'pharmacy_returns',
      'Customer debts & points': 'pharmacy_customers',
      'Supplier accounts & returns to supplier': 'pharmacy_supplier_accounts',
      'Cash shift': 'pharmacy_shift',
      'Reorder list & item insights': 'pharmacy_insights',
      'Stock count': 'pharmacy_stock_count',
      'Bulk prices & Excel import': 'pharmacy_price_tools',
      'Pharmacy settings (dollar rate, loyalty)': 'pharmacy_settings',
    },
  ),
  PermissionGroup(
    id: 'appointments',
    label: 'Appointments',
    icon: Icons.calendar_today,
    hasCrud: true,
    createPermission: 'appointments_create',
    editPermission: 'appointments_edit',
    deletePermission: 'appointments_delete',
  ),
  PermissionGroup(
    id: 'prescription',
    label: 'Prescriptions',
    icon: Icons.medication,
    hasCrud: true,
    createPermission: 'prescription_create',
    editPermission: 'prescription_edit',
    deletePermission: 'prescription_delete',
    extraPermissions: {
      'History': 'history', // Shared history view
    },
  ),
  PermissionGroup(
    id: 'cost',
    label: 'Finance / Costs',
    icon: Icons.attach_money,
    hasCrud: true, // Assuming we want basic CRUD for costs
    createPermission: 'cost_create',
    editPermission: 'cost_edit',
    deletePermission: 'cost_delete',
    extraPermissions: {
      'Expenses': 'expenses',
      'Incoming Tab': 'acc_tabs_incoming',
      'Pending Tab': 'acc_tabs_pending',
      'Completed Tab': 'acc_tabs_completed',
    },
  ),
  
  // --- Use existing single permissions for others currently, upgrade later if needed ---
  PermissionGroup(
    id: 'queue',
    label: 'Queue Management',
    icon: Icons.queue,
  ),
  PermissionGroup(
    id: 'stock',
    label: 'Stock / Inventory',
    icon: Icons.inventory,
  ),
  PermissionGroup(
    id: 'services',
    label: 'Medical Services',
    icon: Icons.room_service,
  ),
  PermissionGroup(
    id: 'catalog',
    label: 'Drug Catalog',
    icon: Icons.list_alt,
  ),
  PermissionGroup(
    id: 'medical_conditions',
    label: 'Medical Conditions',
    icon: Icons.medical_services,
  ),
  PermissionGroup(
    id: 'laboratory',
    label: 'Laboratory',
    icon: Icons.biotech,
    hasCrud: true,
    createPermission: 'laboratory_create',
    editPermission: 'laboratory_edit',
    deletePermission: 'laboratory_delete',
    extraPermissions: {
      'Requests Tab': 'lab_tabs_requests',
      'Catalog Tab': 'lab_tabs_catalog',
      'Groups Tab': 'lab_tabs_groups',
      'Offers Tab': 'lab_tabs_offers',
      'Calculators Tab': 'lab_tabs_calculators',
    },
  ),
   PermissionGroup(
    id: 'notes',
    label: 'Notes',
    icon: Icons.note,
  ),
  PermissionGroup(
    id: 'messages',
    label: 'Staff Messages',
    icon: Icons.forum_outlined,
  ),
  PermissionGroup(
    id: 'dashboard_todo',
    label: 'Dashboard To-Do List',
    icon: Icons.checklist,
    hasCrud: true,
    createPermission: 'todo_create',
    editPermission: 'todo_edit',
    deletePermission: 'todo_delete',
  ),
  PermissionGroup(
    id: 'inventory_todo',
    label: 'Inventory To-Do',
    icon: Icons.inventory_2_outlined,
  ),
  PermissionGroup(
    id: 'x_ray',
    label: 'X-Ray',
    icon: Icons.document_scanner_outlined,
    hasCrud: true,
    createPermission: 'x_ray_create',
    editPermission: 'x_ray_edit',
    deletePermission: 'x_ray_delete',
    extraPermissions: {
      'Catalog Tab': 'xray_tabs_catalog',
      'Pending Tab': 'xray_tabs_pending',
      'Completed Tab': 'xray_tabs_completed',
    },
  ),
  PermissionGroup(
    id: 'cosmetic',
    label: 'Cosmetic',
    icon: Icons.face,
    hasCrud: true, // For adding services to catalog
    createPermission: 'cosmetic_create', 
    editPermission: 'cosmetic_edit',
    deletePermission: 'cosmetic_delete',
    extraPermissions: {
      'Laser Tab': 'cosmetic_tabs_laser',
      'Botox Tab': 'cosmetic_tabs_botox',
      'Filler Tab': 'cosmetic_tabs_filler',
      'Skin Care Tab': 'cosmetic_tabs_skincare',
      'Machine Settings': 'cosmetic_settings',
    },
  ),
  PermissionGroup(
    id: 'archived_patients',
    label: 'Archived Patients',
    icon: Icons.archive_outlined,
  ),
  PermissionGroup(
    // Must match clinic-system's PERMISSION_AI constant (see AiRoutes.kt) — the server checks
    // this exact string, independently of whether AI is turned on at all for the server
    // (see AiService.isAvailable, exposed via the /ai/status endpoint the client checks first).
    id: 'ai_assistant',
    label: 'AI Assistant',
    icon: Icons.auto_awesome,
  ),

  PermissionGroup(
    id: 'clinic_info',
    label: 'Clinic Info (Sidebar)',
    icon: Icons.business,
  ),

  // --- System / Admin ---
  PermissionGroup(
    id: 'admin_controls',
    label: 'Administration',
    icon: Icons.admin_panel_settings,
    accessOverride: 'admin_panel_access', // Virtual group container
    extraPermissions: {
      'System Users': 'system_users',
      'System Settings': 'system_settings',
      'Printers': 'printers',
      'Designer': 'designer',
      'Templates': 'templates',
      'Drug Catalog': 'catalog_settings',
      'Medical Conditions': 'conditions_settings',
      'TV Setup': 'tv_setup',
      'Hotspot': 'hotspot',
      'Backup': 'backup',
      'Logs': 'logs',
      'Main Shell': 'main_shell',
      'Subscription': 'subscription',
      'Printing Settings': 'printing_settings',
    }
  ),
];
