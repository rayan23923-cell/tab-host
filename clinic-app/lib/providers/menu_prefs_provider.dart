import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'permission_provider.dart';
import '../models/clinic_user.dart';

/// One home-screen section the user can show or hide.
class MenuSection {
  final String key;

  /// L10nProvider key for its name.
  final String label;
  final IconData icon;
  final bool Function(PermissionProvider p) allowed;
  const MenuSection(this.key, this.label, this.icon, this.allowed);
}

/// Every home-screen section, in the order the dashboard shows them.
final List<MenuSection> menuSections = [
  MenuSection('patients', 'patients', Icons.people, (p) => p.canAccess('patients') || p.canAccess('patients_list')),
  MenuSection('appointments', 'appointments', Icons.calendar_month, (p) => p.canAccess('appointments')),
  MenuSection('queue', 'queue', Icons.queue, (p) => p.canAccess('queue')),
  MenuSection('prescription', 'prescription', Icons.assignment, (p) => p.canAccess('prescription')),
  MenuSection('x_ray', 'x_ray', Icons.document_scanner, (p) => p.canAccess('x_ray')),
  MenuSection('pharmacy', 'pharmacy', Icons.local_pharmacy, (p) => p.canAccess('pharmacy')),
  MenuSection('laboratory', 'laboratory', Icons.biotech, (p) => p.canAccess('laboratory')),
  MenuSection('cosmetic', 'cosmetic', Icons.spa, (p) => p.canAccess('cosmetic')),
  MenuSection('cost', 'cost', Icons.attach_money, (p) => p.canAccess('cost')),
  MenuSection('expenses', 'expenses', Icons.money_off, (p) => p.canAccess('expenses')),
  MenuSection('dept_finance', 'dept_finance', Icons.pie_chart, (p) => p.canAccess('cost')),
  MenuSection('reports', 'reports_title', Icons.insert_chart, (p) => p.canAccess('cost')),
  MenuSection('accountant', 'accountant', Icons.account_balance_wallet, (p) => p.canAccess('cost')),
  MenuSection('stock', 'inventory', Icons.inventory, (p) => p.canAccess('stock')),
  MenuSection('inventory_todo', 'inventory_todo', Icons.fact_check_outlined, (p) => p.canAccess('inventory_todo')),
  MenuSection('todo', 'todo_list', Icons.check_circle_outline, (p) => p.canAccess('dashboard_todo')),
  MenuSection('messages', 'messages', Icons.forum_outlined, (p) => p.canAccess('messages')),
  MenuSection('doctor_dashboard', 'doctor_dashboard', Icons.dashboard_customize, (p) => p.currentUser?.defaultRole == UserRole.doctor),
  MenuSection('ai_assistant', 'ai_assistant_button', Icons.auto_awesome, (p) => p.canAccess('ai_assistant')),
];

/// Which home-screen sections each user chose to see, saved on this device per user. Hiding a
/// section only shortens the home screen: the permission itself is unchanged.
class MenuPrefsProvider extends ChangeNotifier {
  static String _key(String userId) => 'menu_sections_v1_$userId';

  String? _userId;
  Set<String>? _visible; // null = not chosen yet (everything shows)
  bool _loaded = false;

  bool get loaded => _loaded;

  /// The user hasn't picked their sections yet: the setup wizard should show.
  bool get needsSetup => _loaded && _userId != null && _visible == null;

  bool isVisible(String section) => _visible == null || _visible!.contains(section);

  Set<String> get visible => _visible ?? menuSections.map((s) => s.key).toSet();

  Future<void> loadFor(String? userId) async {
    if (userId == _userId && _loaded) return;
    _userId = userId;
    _loaded = false;
    _visible = null;
    if (userId != null) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw != null) {
        try {
          _visible = (jsonDecode(raw) as List).cast<String>().toSet();
        } catch (_) {}
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> save(Set<String> visible) async {
    final id = _userId;
    if (id == null) return;
    _visible = {...visible};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(id), jsonEncode(_visible!.toList()));
    notifyListeners();
  }
}
