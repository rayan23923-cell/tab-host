import 'package:flutter/material.dart';

enum StrokeType { freehand, zone, warning }

class DrawingStroke {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final StrokeType type;

  DrawingStroke({
    required this.points,
    required this.color,
    required this.strokeWidth,
    this.type = StrokeType.freehand,
  });

  Map<String, dynamic> toJson() => {
    'points': points.map((p) => {'dx': p.dx, 'dy': p.dy}).toList(),
    'color': color.value,
    'strokeWidth': strokeWidth,
    'type': type.name,
  };

  factory DrawingStroke.fromJson(Map<String, dynamic> json) => DrawingStroke(
    points: (json['points'] as List)
        .map((p) => Offset(p['dx'], p['dy']))
        .toList(),
    color: Color(json['color']),
    strokeWidth: json['strokeWidth'].toDouble(),
    type: StrokeType.values.byName(json['type']),
  );
}

class MapLabel {
  final Offset position;
  final String text;
  final Color color;
  final double fontSize;

  MapLabel({
    required this.position,
    required this.text,
    this.color = Colors.teal,
    this.fontSize = 14.0,
  });

  Map<String, dynamic> toJson() => {
    'position': {'dx': position.dx, 'dy': position.dy},
    'text': text,
    'color': color.value,
    'fontSize': fontSize,
  };

  factory MapLabel.fromJson(Map<String, dynamic> json) => MapLabel(
    position: Offset(json['position']['dx'], json['position']['dy']),
    text: json['text'],
    color: Color(json['color']),
    fontSize: (json['fontSize'] ?? 14.0).toDouble(),
  );
}

enum AnatomyType { face, fullBody, bodyPart }

enum BodyView { front, back, left, right }

class AnatomyDrawing {
  final Map<BodyView, List<DrawingStroke>> strokes;
  final Map<BodyView, List<MapLabel>> labels;
  final List<String> selectedZones;
  final AnatomyType anatomyType;
  final String? imageData; 
  final BodyView bodyView; 
  final bool showMarkings;

  AnatomyDrawing({
    Map<BodyView, List<DrawingStroke>>? strokes,
    Map<BodyView, List<MapLabel>>? labels,
    this.selectedZones = const [],
    required this.anatomyType,
    this.imageData,
    this.bodyView = BodyView.front,
    this.showMarkings = true,
  }) : strokes = strokes ?? { for (var v in BodyView.values) v: [] },
       labels = labels ?? { for (var v in BodyView.values) v: [] };

  Map<String, dynamic> toJson() => {
    'strokes_map': strokes.map((k, v) => MapEntry(k.name, v.map((s) => s.toJson()).toList())),
    'labels_map': labels.map((k, v) => MapEntry(k.name, v.map((l) => l.toJson()).toList())),
    'selectedZones': selectedZones,
    'anatomyType': anatomyType.name,
    'imageData': imageData,
    'bodyView': bodyView.name,
    'showMarkings': showMarkings,
  };

  factory AnatomyDrawing.fromJson(Map<String, dynamic> json) {
    // Migration logic for old single-list format
    Map<BodyView, List<DrawingStroke>> strokesMap = {};
    Map<BodyView, List<MapLabel>> labelsMap = {};

    if (json.containsKey('strokes_map')) {
      final sMap = json['strokes_map'] as Map;
      for (var v in BodyView.values) {
        if (sMap.containsKey(v.name)) {
          strokesMap[v] = (sMap[v.name] as List).map((s) => DrawingStroke.fromJson(s)).toList();
        } else {
          strokesMap[v] = [];
        }
      }
    } else {
      // Old format: put everything into the current bodyView (or front as default)
      final currentView = BodyView.values.byName(json['bodyView'] ?? 'front');
      final oldStrokes = (json['strokes'] as List?)?.map((s) => DrawingStroke.fromJson(s)).toList() ?? [];
      strokesMap = { for (var v in BodyView.values) v: v == currentView ? oldStrokes : [] };
    }

    if (json.containsKey('labels_map')) {
      final lMap = json['labels_map'] as Map;
      for (var v in BodyView.values) {
        if (lMap.containsKey(v.name)) {
          labelsMap[v] = (lMap[v.name] as List).map((l) => MapLabel.fromJson(l)).toList();
        } else {
          labelsMap[v] = [];
        }
      }
    } else {
      final currentView = BodyView.values.byName(json['bodyView'] ?? 'front');
      final oldLabels = (json['labels'] as List?)?.map((l) => MapLabel.fromJson(l)).toList() ?? [];
      labelsMap = { for (var v in BodyView.values) v: v == currentView ? oldLabels : [] };
    }

    return AnatomyDrawing(
      strokes: strokesMap,
      labels: labelsMap,
      selectedZones: List<String>.from(json['selectedZones'] ?? []),
      anatomyType: AnatomyType.values.byName(json['anatomyType']),
      imageData: json['imageData'],
      bodyView: BodyView.values.byName(json['bodyView'] ?? 'front'),
      showMarkings: json['showMarkings'] ?? true,
    );
  }

  AnatomyDrawing copyWith({
    Map<BodyView, List<DrawingStroke>>? strokes,
    Map<BodyView, List<MapLabel>>? labels,
    List<String>? selectedZones,
    AnatomyType? anatomyType,
    String? imageData,
    BodyView? bodyView,
    bool? showMarkings,
  }) => AnatomyDrawing(
    strokes: strokes ?? this.strokes,
    labels: labels ?? this.labels,
    selectedZones: selectedZones ?? this.selectedZones,
    anatomyType: anatomyType ?? this.anatomyType,
    imageData: imageData ?? this.imageData,
    bodyView: bodyView ?? this.bodyView,
    showMarkings: showMarkings ?? this.showMarkings,
  );
}
