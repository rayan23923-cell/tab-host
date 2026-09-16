import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/photo_template.dart';
import '../providers/l10n_provider.dart';

const _kSelectedTemplatesKey = 'guided_capture_selected_templates';
const _kShowEveryTimeKey = 'guided_capture_show_every_time';

/// Reads the saved shot selection without showing the picker — used to skip straight to the
/// camera when the user has turned off "show this every time I take photos".
Future<List<PhotoTemplate>> loadSavedPhotoTemplateSelection() async {
  final prefs = await SharedPreferences.getInstance();
  final savedIds = prefs.getStringList(_kSelectedTemplatesKey);
  if (savedIds == null) return List.of(kPhotoTemplates);
  final selected = kPhotoTemplates.where((t) => savedIds.contains(t.id)).toList();
  return selected.isEmpty ? List.of(kPhotoTemplates) : selected;
}

Future<bool> shouldPromptForPhotoTemplates() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kShowEveryTimeKey) ?? true;
}

/// The "templates" picker shown before a guided capture session — one toggle per shot type,
/// plus a "show this every time" switch that, once turned off, lets future sessions skip
/// straight to the camera with the same selection (see [shouldPromptForPhotoTemplates]).
/// Returns the selected templates in [kPhotoTemplates] order, or null if cancelled.
class PhotoTemplateSettingsSheet extends StatefulWidget {
  const PhotoTemplateSettingsSheet({super.key});

  @override
  State<PhotoTemplateSettingsSheet> createState() => _PhotoTemplateSettingsSheetState();

  static Future<List<PhotoTemplate>?> show(BuildContext context) {
    return Navigator.of(context).push<List<PhotoTemplate>>(
      MaterialPageRoute(builder: (_) => const PhotoTemplateSettingsSheet(), fullscreenDialog: true),
    );
  }
}

class _PhotoTemplateSettingsSheetState extends State<PhotoTemplateSettingsSheet> {
  late Set<String> _selectedIds;
  bool _showEveryTime = true;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _selectedIds = kPhotoTemplates.map((t) => t.id).toSet();
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(_kSelectedTemplatesKey);
    setState(() {
      if (savedIds != null && savedIds.isNotEmpty) _selectedIds = savedIds.toSet();
      _showEveryTime = prefs.getBool(_kShowEveryTimeKey) ?? true;
      _loaded = true;
    });
  }

  Future<void> _continue() async {
    final l10n = context.read<L10nProvider>();
    if (_selectedIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.translate('select_at_least_one_shot'))),
      );
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSelectedTemplatesKey, _selectedIds.toList());
    await prefs.setBool(_kShowEveryTimeKey, _showEveryTime);
    if (!mounted) return;
    final selected = kPhotoTemplates.where((t) => _selectedIds.contains(t.id)).toList();
    Navigator.of(context).pop(selected);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      backgroundColor: const Color(0xFFF7F5F0),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF7F5F0),
        elevation: 0,
        foregroundColor: Colors.black87,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.translate('cancel')),
        ),
        leadingWidth: 90,
        centerTitle: true,
        title: Text(l10n.translate('templates_title'), style: const TextStyle(fontStyle: FontStyle.italic)),
        actions: [
          TextButton(onPressed: _loaded ? _continue : null, child: Text(l10n.translate('continue_button'))),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(l10n.translate('select_shots_subtitle'), style: TextStyle(color: Colors.grey.shade600)),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 3.4,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 8,
                  children: kPhotoTemplates
                      .where((t) => t.id != 'freestyle')
                      .map((t) => _templateToggle(t))
                      .toList(),
                ),
                const SizedBox(height: 8),
                _templateToggle(kPhotoTemplates.last), // Freestyle, full width
                const Divider(height: 40),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.translate('show_templates_every_time')),
                  value: _showEveryTime,
                  onChanged: (v) => setState(() => _showEveryTime = v),
                ),
              ],
            ),
    );
  }

  Widget _templateToggle(PhotoTemplate template) {
    final isOn = _selectedIds.contains(template.id);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(template.label, style: const TextStyle(fontSize: 15))),
        Switch(
          value: isOn,
          onChanged: (v) => setState(() {
            if (v) {
              _selectedIds.add(template.id);
            } else {
              _selectedIds.remove(template.id);
            }
          }),
        ),
      ],
    );
  }
}
