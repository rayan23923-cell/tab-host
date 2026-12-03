import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../providers/menu_prefs_provider.dart';
import '../providers/permission_provider.dart';

/// Lets the user pick which sections their home screen shows. Shown once after the first login,
/// and from Settings > Home screen sections at any time.
class MenuSetupScreen extends StatefulWidget {
  /// First-login wizard (true) or opened from settings (false).
  final bool firstRun;
  const MenuSetupScreen({super.key, this.firstRun = false});

  @override
  State<MenuSetupScreen> createState() => _MenuSetupScreenState();
}

class _MenuSetupScreenState extends State<MenuSetupScreen> {
  late Set<String> _picked;

  @override
  void initState() {
    super.initState();
    _picked = {...context.read<MenuPrefsProvider>().visible};
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final ar = l10n.isArabic;
    final permissions = context.watch<PermissionProvider>();
    final sections = menuSections.where((s) => s.allowed(permissions)).toList();
    final shownCount = sections.where((s) => _picked.contains(s.key)).length;

    return PopScope(
      canPop: !widget.firstRun,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.firstRun,
          title: Text(ar ? 'أقسام الشاشة الرئيسية' : 'Home screen sections'),
          actions: [
            TextButton(
              onPressed: () => setState(() {
                final all = sections.every((s) => _picked.contains(s.key));
                for (final s in sections) {
                  all ? _picked.remove(s.key) : _picked.add(s.key);
                }
              }),
              child: Text(sections.every((s) => _picked.contains(s.key)) ? (ar ? 'إلغاء الكل' : 'None') : (ar ? 'الكل' : 'All')),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 100),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                ar
                    ? 'اختر الأقسام التي تريد رؤيتها في الشاشة الرئيسية. الأقسام التي تخفيها تبقى صلاحياتها كما هي، وتستطيع إظهارها لاحقًا من الإعدادات.'
                    : "Pick the sections you want on your home screen. Hidden sections keep their permissions, and you can show them again from Settings.",
                style: TextStyle(color: Colors.grey.shade700),
              ),
            ),
            for (final s in sections)
              CheckboxListTile(
                value: _picked.contains(s.key),
                onChanged: (v) => setState(() => v == true ? _picked.add(s.key) : _picked.remove(s.key)),
                secondary: Icon(s.icon, color: Theme.of(context).colorScheme.primary),
                title: Text(l10n.translate(s.label)),
              ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              icon: const Icon(Icons.check),
              label: Text(ar ? 'حفظ ($shownCount قسم)' : 'Save ($shownCount sections)'),
              onPressed: () async {
                // Sections this user can't open stay in the set, so a later permission shows them.
                final hiddenAllowed = sections.where((s) => !_picked.contains(s.key)).map((s) => s.key).toSet();
                final visible = menuSections.map((s) => s.key).toSet().difference(hiddenAllowed);
                await context.read<MenuPrefsProvider>().save(visible);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ),
        ),
      ),
    );
  }
}
