import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/drawing_stroke.dart';
import '../../providers/l10n_provider.dart';
import '../../services/clinic_system_api_service.dart';

/// Renders a before/after photo whether [path] is still only on local device storage or has
/// been uploaded to clinic-system — mirrors `_patientFileImage` in patient_details_screen.dart.
Widget _comparisonImage(String path, {double? width, double? height, BoxFit? fit}) {
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return Image.network(api.absoluteFileUrl(path), width: width, height: height, fit: fit, headers: api.fileAuthHeaders);
  }
  return Image.file(File(path), width: width, height: height, fit: fit);
}

class CosmeticImageComparison extends StatefulWidget {
  final List<String> beforeImages;
  final List<String> afterImages;
  final String title;

  const CosmeticImageComparison({
    super.key,
    required this.beforeImages,
    required this.afterImages,
    this.title = 'Result Comparison',
  });

  @override
  State<CosmeticImageComparison> createState() => _CosmeticImageComparisonState();
}

class _CosmeticImageComparisonState extends State<CosmeticImageComparison> {
  int _beforeIndex = 0;
  int _afterIndex = 0;
  final TransformationController _beforeController = TransformationController();
  final TransformationController _afterController = TransformationController();
  bool _syncZoom = true;
  bool _drawMode = false;
  final List<DrawingStroke> _beforeStrokes = [];
  final List<DrawingStroke> _afterStrokes = [];
  Color _drawColor = Colors.red;

  @override
  void initState() {
    super.initState();
    if (_syncZoom) {
      _beforeController.addListener(() {
        if (_syncZoom && _beforeController.value != _afterController.value) {
          _afterController.value = _beforeController.value;
        }
      });
      _afterController.addListener(() {
        if (_syncZoom && _afterController.value != _beforeController.value) {
          _beforeController.value = _afterController.value;
        }
      });
    }
  }

  @override
  void dispose() {
    _beforeController.dispose();
    _afterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title == 'Result Comparison' ? l10n.translate('result_comparison') : widget.title),
        actions: [
          IconButton(
            icon: Icon(Icons.edit, color: _drawMode ? Colors.teal : Colors.white),
            onPressed: () => setState(() => _drawMode = !_drawMode),
            tooltip: l10n.translate('draw_mode'),
          ),
          if (_drawMode) ...[
            _buildColorDot(Colors.red),
            _buildColorDot(Colors.yellow),
            _buildColorDot(Colors.green),
            IconButton(
              icon: const Icon(Icons.undo),
              onPressed: () => setState(() {
                if (_beforeStrokes.isNotEmpty) _beforeStrokes.removeLast();
                if (_afterStrokes.isNotEmpty) _afterStrokes.removeLast();
              }),
            ),
          ],
          const VerticalDivider(color: Colors.white24, indent: 12, endIndent: 12),
          Row(
            children: [
              Text(l10n.translate('sync'), style: const TextStyle(fontSize: 10)),
              Switch(
                value: _syncZoom,
                onChanged: (v) => setState(() => _syncZoom = v),
                activeColor: Colors.teal,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _beforeController.value = Matrix4.identity();
              _afterController.value = Matrix4.identity();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _buildImageTile(
                    l10n.translate('before'), 
                    widget.beforeImages, 
                    _beforeIndex, 
                    _beforeController,
                    _beforeStrokes,
                    (idx) => setState(() => _beforeIndex = idx),
                    l10n,
                  ),
                ),
                Container(width: 2, color: Colors.grey.shade900),
                Expanded(
                  child: _buildImageTile(
                    l10n.translate('after'), 
                    widget.afterImages, 
                    _afterIndex, 
                    _afterController,
                    _afterStrokes,
                    (idx) => setState(() => _afterIndex = idx),
                    l10n,
                  ),
                ),
              ],
            ),
          ),
          _buildThumbnails(),
        ],
      ),
    );
  }

  Widget _buildColorDot(Color color) {
    return GestureDetector(
      onTap: () => setState(() => _drawColor = color),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: _drawColor == color ? Border.all(color: Colors.white, width: 2) : null,
        ),
      ),
    );
  }

  Widget _buildImageTile(String label, List<String> images, int index, TransformationController controller, List<DrawingStroke> strokes, Function(int) onIndexChanged, L10nProvider l10n) {
    if (images.isEmpty) {
      return Center(child: Text('${l10n.translate('no_images_label')} ($label)', style: const TextStyle(color: Colors.white54)));
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          child: Text(label, style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.bold, fontSize: 10, letterSpacing: 1.2)),
        ),
        Expanded(
          child: ClipRect(
            child: GestureDetector(
              onPanStart: _drawMode ? (details) {
                setState(() {
                  strokes.add(DrawingStroke(
                    points: [controller.toScene(details.localPosition)],
                    color: _drawColor,
                    strokeWidth: 3,
                  ));
                });
              } : null,
              onPanUpdate: _drawMode ? (details) {
                setState(() {
                  strokes.last.points.add(controller.toScene(details.localPosition));
                });
              } : null,
              child: InteractiveViewer(
                transformationController: controller,
                minScale: 0.5,
                maxScale: 10.0,
                panEnabled: !_drawMode,
                scaleEnabled: !_drawMode,
                child: Stack(
                  children: [
                    _comparisonImage(
                      images[index],
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                    CustomPaint(
                      painter: ComparisonPainter(strokes: strokes),
                      size: Size.infinite,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (images.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_left, color: Colors.white, size: 20),
                  onPressed: index > 0 ? () => onIndexChanged(index - 1) : null,
                ),
                Text('${index + 1}/${images.length}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                IconButton(
                  icon: const Icon(Icons.arrow_right, color: Colors.white, size: 20),
                  onPressed: index < images.length - 1 ? () => onIndexChanged(index + 1) : null,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildThumbnails() {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(vertical: 8),
      color: Colors.grey.shade900,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          const SizedBox(width: 8),
          ...widget.beforeImages.map((path) => _buildSmallThumb(path, true)),
          const VerticalDivider(color: Colors.white24),
          ...widget.afterImages.map((path) => _buildSmallThumb(path, false)),
        ],
      ),
    );
  }

  Widget _buildSmallThumb(String path, bool isBefore) {
    final bool isSelected = isBefore ? widget.beforeImages[_beforeIndex] == path : widget.afterImages[_afterIndex] == path;
    return GestureDetector(
      onTap: () {
        if (isBefore) {
          setState(() => _beforeIndex = widget.beforeImages.indexOf(path));
        } else {
          setState(() => _afterIndex = widget.afterImages.indexOf(path));
        }
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        width: 44,
        decoration: BoxDecoration(
          border: isSelected ? Border.all(color: Colors.teal, width: 2) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: _comparisonImage(path, fit: BoxFit.cover),
        ),
      ),
    );
  }
}

class ComparisonPainter extends CustomPainter {
  final List<DrawingStroke> strokes;
  ComparisonPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (var stroke in strokes) {
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length > 1) {
        final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
        for (var i = 1; i < stroke.points.length; i++) {
          path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(ComparisonPainter oldDelegate) => true;
}
