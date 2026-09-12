import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/l10n_provider.dart';
import '../../models/drawing_stroke.dart';
import 'fullscreen_anatomy_map.dart';
import 'drawing_painter.dart';

class AnatomyMapWidget extends StatefulWidget {
  final List<String> selectedPoints;
  final ValueChanged<List<String>> onPointsChanged;
  final String sex; // 'male' or 'female'
  final AnatomyDrawing drawing;
  final Function(AnatomyDrawing) onDrawingChanged;

  const AnatomyMapWidget({
    super.key,
    required this.selectedPoints,
    required this.onPointsChanged,
    this.sex = 'female',
    required this.drawing,
    required this.onDrawingChanged,
  });

  @override
  State<AnatomyMapWidget> createState() => _AnatomyMapWidgetState();
}

class _AnatomyMapWidgetState extends State<AnatomyMapWidget> {


  String _getImagePath() {
    final bool isFace = widget.drawing.anatomyType == AnatomyType.face;
    if (isFace) {
      return widget.sex.toLowerCase() == 'male' 
          ? 'assets/images/cosmetic/male_face_anatomy.png'
          : 'assets/images/cosmetic/female_face_anatomy.png';
    } else {
      final viewStr = widget.drawing.bodyView.name;
      return widget.sex.toLowerCase() == 'male' 
          ? 'assets/images/cosmetic/male_body_$viewStr.png'
          : 'assets/images/cosmetic/female_body_$viewStr.png';
    }
  }

  double _getAspectRatio() {
    return widget.drawing.anatomyType == AnatomyType.face ? 1.0 : 0.5;
  }

  @override
  Widget build(BuildContext context) {

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.teal.shade900.withOpacity(0.05),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
        border: Border.all(color: Colors.teal.shade50),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.drawing.anatomyType == AnatomyType.face ? Provider.of<L10nProvider>(context).translate('view_face_map') : Provider.of<L10nProvider>(context).translate('view_body_map'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.teal),
                    ),
                    Text(
                      '${widget.sex.toUpperCase()} ${widget.drawing.bodyView.name.toUpperCase()} ${Provider.of<L10nProvider>(context).translate("view_label")}',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade500, letterSpacing: 1.2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(8),
                icon: const Icon(Icons.fullscreen, size: 18, color: Colors.teal),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => FullscreenAnatomyMap(
                        sex: widget.sex,
                        drawing: widget.drawing,
                        onDrawingChanged: widget.onDrawingChanged,
                        selectedPoints: widget.selectedPoints,
                        onPointsChanged: widget.onPointsChanged,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          AspectRatio(
            aspectRatio: _getAspectRatio(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        _getImagePath(),
                        fit: BoxFit.contain,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        errorBuilder: (context, error, stackTrace) => Container(
                          color: Colors.grey.shade200,
                          child: const Center(child: Icon(Icons.image_not_supported)),
                        ),
                      ),
                    ),
                      if (widget.drawing.showMarkings) ...[
                        CustomPaint(
                          painter: DrawingPainter(strokes: widget.drawing.strokes[widget.drawing.bodyView] ?? []),
                          size: Size(constraints.maxWidth, constraints.maxHeight),
                        ),
                      ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          if (widget.drawing.anatomyType == AnatomyType.fullBody) ...[
            _buildHorizontalViewSelector(),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }

  Widget _buildHorizontalViewSelector() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: BodyView.values.map((view) {
          final isSelected = widget.drawing.bodyView == view;
          return Expanded(
            child: GestureDetector(
              onTap: () => widget.onDrawingChanged(widget.drawing.copyWith(bodyView: view)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? Colors.teal : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: isSelected ? [
                    BoxShadow(color: Colors.teal.withOpacity(0.3), blurRadius: 4, offset: const Offset(0, 2))
                  ] : null,
                ),
                child: Center(
                  child: Text(
                    view.name.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? Colors.white : Colors.grey.shade600,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }


}

