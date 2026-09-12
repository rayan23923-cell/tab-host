import 'package:flutter/material.dart';

class DrawnPathData {
  final List<Offset?> points;
  final int colorValue;
  final double width;

  DrawnPathData({
    required this.points,
    required this.colorValue,
    required this.width,
  });

  Map<String, dynamic> toJson() => {
        'points': points.map((p) => p != null ? {'dx': p.dx, 'dy': p.dy} : null).toList(),
        'colorValue': colorValue,
        'width': width,
      };

  factory DrawnPathData.fromJson(Map<String, dynamic> json) => DrawnPathData(
        points: (json['points'] as List<dynamic>)
            .map((p) => p != null ? Offset(p['dx'], p['dy']) : null)
            .toList(),
        colorValue: json['colorValue'],
        width: (json['width'] as num).toDouble(),
      );
}

class ImageLabelData {
  Offset anchor;
  Offset labelPosition;
  String text;

  ImageLabelData({
    required this.anchor,
    required this.labelPosition,
    required this.text,
  });

  Map<String, dynamic> toJson() => {
        'anchor': {'dx': anchor.dx, 'dy': anchor.dy},
        'labelPosition': {'dx': labelPosition.dx, 'dy': labelPosition.dy},
        'text': text,
      };

  factory ImageLabelData.fromJson(Map<String, dynamic> json) => ImageLabelData(
        anchor: Offset(json['anchor']['dx'], json['anchor']['dy']),
        labelPosition: Offset(json['labelPosition']['dx'], json['labelPosition']['dy']),
        text: json['text'],
      );
}

class ImageMarkupData {
  final List<DrawnPathData> paths;
  final List<ImageLabelData> labels;
  final int rotationQuarter;

  ImageMarkupData({
    required this.paths,
    required this.labels,
    required this.rotationQuarter,
  });

  Map<String, dynamic> toJson() => {
        'paths': paths.map((p) => p.toJson()).toList(),
        'labels': labels.map((l) => l.toJson()).toList(),
        'rotationQuarter': rotationQuarter,
      };

  factory ImageMarkupData.fromJson(Map<String, dynamic> json) => ImageMarkupData(
        paths: (json['paths'] as List<dynamic>)
            .map((p) => DrawnPathData.fromJson(p))
            .toList(),
        labels: (json['labels'] as List<dynamic>)
            .map((l) => ImageLabelData.fromJson(l))
            .toList(),
        rotationQuarter: json['rotationQuarter'] ?? 0,
      );
}
