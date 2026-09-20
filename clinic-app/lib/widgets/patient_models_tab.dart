import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../screens/model3d_viewer_screen.dart';
import '../services/clinic_system_api_service.dart';
import '../services/stl/stl_parser.dart';

/// The patient's 3D models (STL scans): add one from a file, open it in the 3D viewer, delete it.
class PatientModelsTab extends StatefulWidget {
  const PatientModelsTab({super.key, required this.patientId, this.pickFile});

  final String patientId;

  /// Replaces the system file picker (tests). Returns the chosen file, or null if cancelled.
  final Future<File?> Function()? pickFile;

  /// Larger than any realistic intraoral scan; guards against picking something huge by mistake.
  static const maxBytes = 200 * 1024 * 1024;

  @override
  State<PatientModelsTab> createState() => _PatientModelsTabState();
}

class _PatientModelsTabState extends State<PatientModelsTab> {
  bool _adding = false;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<File?> _pick() async {
    final custom = widget.pickFile;
    if (custom != null) return custom();
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['stl']);
    final path = result?.files.single.path;
    return path == null ? null : File(path);
  }

  Future<void> _add() async {
    final l10n = context.read<L10nProvider>();
    final provider = context.read<PatientProvider>();
    final file = await _pick();
    if (file == null || !mounted) return;

    setState(() => _adding = true);
    try {
      final size = await file.length();
      if (size > PatientModelsTab.maxBytes) {
        _toast(l10n.translate('models3d_too_large'));
        return;
      }
      // Refuse anything that is not really an STL before it becomes part of a medical record.
      final bytes = await file.readAsBytes();
      try {
        await _validateStl(bytes);
      } on StlFormatException {
        _toast(l10n.translate('models3d_invalid'));
        return;
      }
      final uploaded = await provider.addModel3d(widget.patientId, file, displayName: file.uri.pathSegments.last);
      _toast(l10n.translate(uploaded ? 'models3d_added' : 'models3d_added_local'));
    } catch (e) {
      debugPrint('PatientModelsTab: add failed: $e');
      _toast(l10n.translate('models3d_add_failed'));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _delete(String path, String name) async {
    final l10n = context.read<L10nProvider>();
    final provider = context.read<PatientProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.translate('models3d_delete_title')),
        content: Text(name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok == true) await provider.deleteModel3d(widget.patientId, path);
  }

  void _open(String path, String name) {
    final provider = context.read<PatientProvider>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Model3dViewerScreen(title: name, loadBytes: () => provider.loadModel3dBytes(path)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final canModify = context.watch<PermissionProvider>().canModifyData;
    final patient = context.watch<PatientProvider>().getPatientById(widget.patientId);
    final paths = patient?.modelPaths ?? const <String>[];
    final names = patient?.modelNames ?? const <String, String>{};

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(child: Text(l10n.translate('models3d_hint'), style: const TextStyle(fontSize: 12, color: Colors.black54))),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: canModify && !_adding ? _add : null,
                icon: _adding
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.add),
                label: Text(l10n.translate('models3d_add')),
              ),
            ],
          ),
        ),
        Expanded(
          child: paths.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.view_in_ar_outlined, size: 56, color: Colors.black26),
                      const SizedBox(height: 8),
                      Text(l10n.translate('models3d_empty'), style: const TextStyle(color: Colors.black45)),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: paths.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final path = paths[i];
                    final name = names[path] ?? path.split('/').last;
                    final remote = ClinicSystemApiService.isRemoteFileRef(path);
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.view_in_ar)),
                      title: Text(name, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        l10n.translate(remote ? 'models3d_on_server' : 'models3d_local_only'),
                        style: TextStyle(fontSize: 12, color: remote ? Colors.green.shade700 : Colors.orange.shade800),
                      ),
                      onTap: () => _open(path, name),
                      trailing: canModify
                          ? IconButton(
                              tooltip: l10n.translate('delete'),
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              onPressed: () => _delete(path, name),
                            )
                          : null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Parses [bytes] on a background isolate. Kept outside the widget state so the isolate closure captures
/// only the bytes (a closure created inside a State method would drag the whole widget tree along and
/// fail to send).
Future<int> _validateStl(Uint8List bytes) => Isolate.run(() => parseStl(bytes).triangleCount);
