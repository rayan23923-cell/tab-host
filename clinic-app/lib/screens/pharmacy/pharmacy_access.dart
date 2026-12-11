import '../../providers/permission_provider.dart';

/// The permission each pharmacy page needs (see the pharmacy group in permission_constants.dart).
const pharmacyPagePermission = {
  'returns': 'pharmacy_returns',
  'customers': 'pharmacy_customers',
  'supplier_accounts': 'pharmacy_supplier_accounts',
  'shift': 'pharmacy_shift',
  'reorder': 'pharmacy_insights',
  'insights': 'pharmacy_insights',
  'stock_count': 'pharmacy_stock_count',
  'price_tools': 'pharmacy_price_tools',
  'import_drugs': 'pharmacy_price_tools',
  'invoice_json': 'pharmacy_tabs_inventory',
  'settings': 'pharmacy_settings',
};

bool canOpenPharmacyPage(PermissionProvider permissions, String page) {
  final needed = pharmacyPagePermission[page];
  return needed == null || permissions.canAccess(needed);
}
