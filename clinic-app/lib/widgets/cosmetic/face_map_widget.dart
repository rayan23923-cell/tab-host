import 'package:flutter/material.dart';
import '../../models/drawing_stroke.dart';
import 'anatomy_map_widget.dart';

class FaceMapWidget extends StatelessWidget {
  final List<String> selectedPoints;
  final ValueChanged<List<String>> onPointsChanged;
  final String sex;
  final AnatomyDrawing? drawing;
  final Function(AnatomyDrawing)? onDrawingChanged;

  const FaceMapWidget({
    super.key,
    required this.selectedPoints,
    required this.onPointsChanged,
    this.sex = 'female',
    this.drawing,
    this.onDrawingChanged,
  });

  @override
  Widget build(BuildContext context) {
    return AnatomyMapWidget(
      selectedPoints: selectedPoints,
      onPointsChanged: onPointsChanged,
      sex: sex,
      drawing: drawing ?? AnatomyDrawing(anatomyType: AnatomyType.face),
      onDrawingChanged: onDrawingChanged ?? (_) {},
    );
  }
}
