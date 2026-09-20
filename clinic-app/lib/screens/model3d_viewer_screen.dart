import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../services/stl/prepared_mesh.dart';
import '../services/stl/stl_parser.dart';
import '../widgets/stl_viewer.dart';

/// Opens one STL model: loads its bytes, prepares the mesh on a background isolate (with a progress
/// indicator, since a scanner file can take a couple of seconds) and shows it in [StlViewer].
class Model3dViewerScreen extends StatefulWidget {
  const Model3dViewerScreen({super.key, required this.title, required this.loadBytes});

  final String title;

  /// Supplies the file's bytes (read from disk or downloaded); injected so the screen is testable.
  final Future<Uint8List> Function() loadBytes;

  @override
  State<Model3dViewerScreen> createState() => _Model3dViewerScreenState();
}

class _Model3dViewerScreenState extends State<Model3dViewerScreen> {
  PreparedModel? _model;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _model = null;
      _error = null;
    });
    try {
      final bytes = await widget.loadBytes();
      final model = await prepareStlBytes(bytes);
      if (mounted) setState(() => _model = model);
    } on StlFormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final model = _model;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, overflow: TextOverflow.ellipsis)),
      backgroundColor: const Color(0xFF15181D),
      body: model != null
          ? StlViewer(model: model)
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, color: Colors.redAccent, size: 48),
                        const SizedBox(height: 12),
                        Text(l10n.translate('models3d_load_failed'), style: const TextStyle(color: Colors.white, fontSize: 16)),
                        const SizedBox(height: 6),
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                        const SizedBox(height: 16),
                        OutlinedButton(onPressed: _load, child: Text(l10n.translate('retry'))),
                      ],
                    ),
                  ),
                )
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(l10n.translate('models3d_loading'), style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
    );
  }
}
