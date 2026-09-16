import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../utils/image_utils.dart';

/// Stacks 2+ patient photos (local or already-uploaded, see [ClinicSystemApiService]) into one
/// composed image — pan/zoom each cell, pick an aspect ratio, adjust spacing/corners/borders and
/// background/border color, then flatten the on-screen composition to a single PNG via
/// [RepaintBoundary]. Pops with the saved [File], or null if the user backs out without saving.
class CollageEditorScreen extends StatefulWidget {
  final List<String> imagePaths;

  const CollageEditorScreen({super.key, required this.imagePaths});

  @override
  State<CollageEditorScreen> createState() => _CollageEditorScreenState();
}

class _CollageEditorScreenState extends State<CollageEditorScreen> {
  final GlobalKey _boundaryKey = GlobalKey();
  double _aspectRatio = 1.0;
  double _spacing = 4;
  double _cornerRadius = 0;
  double _borderWidth = 0;
  Color _backgroundColor = Colors.white;
  Color _borderColor = Colors.black;
  bool _isSaving = false;

  static const Map<String, double> _aspectOptions = {
    '1:1': 1.0,
    '16:9': 16 / 9,
    '9:16': 9 / 16,
    '3:4': 3 / 4,
    '4:5': 4 / 5,
  };

  static const List<Color> _colorSwatches = [
    Colors.white,
    Colors.black,
    Colors.grey,
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.amber,
    Colors.pink,
  ];

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      // Let the just-applied layout settle before rasterizing, otherwise the capture below can
      // grab a stale frame from before the last slider/color change.
      await WidgetsBinding.instance.endOfFrame;
      final file = await ImageUtils.captureToImage(
        _boundaryKey,
        fileName: 'collage_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      if (file == null) throw Exception('Failed to capture collage');
      if (mounted) Navigator.of(context).pop(file);
    } catch (e) {
      debugPrint('CollageEditorScreen: save error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _imageCell(String path) {
    Widget child;
    if (ClinicSystemApiService.isRemoteFileRef(path)) {
      final api = ClinicSystemApiService();
      child = Image.network(api.absoluteFileUrl(path), fit: BoxFit.cover, headers: api.fileAuthHeaders);
    } else {
      child = Image.file(File(path), fit: BoxFit.cover);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_cornerRadius),
        border: _borderWidth > 0 ? Border.all(color: _borderColor, width: _borderWidth) : null,
      ),
      // Pan + pinch-to-zoom per cell — two-finger rotation isn't supported by InteractiveViewer,
      // left out here rather than hand-rolling a gesture recognizer for it.
      child: InteractiveViewer(minScale: 1.0, maxScale: 4.0, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(title: Text(l10n.translate('collage_title'))),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: RepaintBoundary(
                  key: _boundaryKey,
                  child: AspectRatio(
                    aspectRatio: _aspectRatio,
                    child: Container(
                      color: _backgroundColor,
                      padding: EdgeInsets.all(_spacing),
                      child: Column(
                        children: [
                          for (int i = 0; i < widget.imagePaths.length; i++) ...[
                            if (i > 0) SizedBox(height: _spacing),
                            Expanded(child: _imageCell(widget.imagePaths[i])),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.translate('aspect_ratio'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: _aspectOptions.entries.map((entry) {
                        return ChoiceChip(
                          label: Text(entry.key),
                          selected: _aspectRatio == entry.value,
                          onSelected: (_) => setState(() => _aspectRatio = entry.value),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    _slider(l10n.translate('spacing'), _spacing, 0, 24, (v) => setState(() => _spacing = v)),
                    _slider(l10n.translate('corners'), _cornerRadius, 0, 40, (v) => setState(() => _cornerRadius = v)),
                    _slider(l10n.translate('borders'), _borderWidth, 0, 12, (v) => setState(() => _borderWidth = v)),
                    const SizedBox(height: 4),
                    _colorRow(l10n.translate('background_color'), _backgroundColor, (c) => setState(() => _backgroundColor = c)),
                    const SizedBox(height: 8),
                    _colorRow(l10n.translate('border_color'), _borderColor, (c) => setState(() => _borderColor = c)),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : _save,
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save, color: Colors.white),
                      label: Text(l10n.translate('save'), style: const TextStyle(color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(width: 72, child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(child: Slider(value: value, min: min, max: max, onChanged: onChanged)),
      ],
    );
  }

  Widget _colorRow(String label, Color selected, ValueChanged<Color> onChanged) {
    return Row(
      children: [
        SizedBox(width: 72, child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(
          child: Wrap(
            spacing: 8,
            children: _colorSwatches.map((c) {
              final isSelected = c == selected;
              return GestureDetector(
                onTap: () => onChanged(c),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: isSelected ? Colors.teal : Colors.grey.shade400, width: isSelected ? 3 : 1),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
