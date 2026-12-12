import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Size of a tooth's drawing box in the chart, by FDI position. Molars are
/// wider than incisors, primary teeth are smaller, like a real arch.
Size toothBoxSize(int position, {required bool isPrimary}) {
  if (isPrimary) {
    const widths = {1: 34.0, 2: 30.0, 3: 34.0, 4: 42.0, 5: 48.0};
    return Size(widths[position] ?? 34, 118);
  }
  const widths = {1: 44.0, 2: 38.0, 3: 42.0, 4: 40.0, 5: 40.0, 6: 56.0, 7: 52.0, 8: 48.0};
  return Size(widths[position] ?? 44, 150);
}

/// Fraction of the box height (from the occlusal end) taken by the crown.
double toothCrownFraction(int position, {required bool isPrimary}) {
  if (isPrimary) return 0.44;
  if (position <= 2) return 0.37;
  if (position == 3) return 0.35;
  if (position <= 5) return 0.33;
  return 0.35;
}

/// Outline of one tooth in a unit box: root(s) at the top, crown at the bottom,
/// mesial side on the right (the drawing is mirrored for the other side of the
/// mouth and flipped for the lower jaw).
class _ToothGeometry {
  final Path crown = Path();
  final List<Path> roots = []; // front-most last
  final List<Path> backRoots = []; // roots seen through the tooth (palatal)
  final List<List<Offset>> canals = []; // centre lines from pulp chamber to apex
  final Path pulp = Path();
  final Path grooves = Path();
  late double cej; // y of the cemento-enamel junction (crown/root border)
}

_ToothGeometry _buildGeometry(int pos, bool upper, bool primary) {
  final g = _ToothGeometry();
  final c = toothCrownFraction(pos, isPrimary: primary);
  final cej = 1 - c;
  g.cej = cej;
  double cy(double t) => cej + c * t; // t: 0 at cervix, 1 at the biting edge

  // ---------- crown ----------
  if (pos <= 2) {
    // Incisors: shovel shaped, flat incisal edge; laterals have rounder corners.
    final r = pos == 2 ? 0.16 : 0.08;
    final narrow = primary ? 0.18 : 0.22;
    g.crown
      ..moveTo(narrow, cej)
      ..cubicTo(0.12, cy(0.12), 0.05, cy(0.4), 0.07, cy(0.7))
      ..cubicTo(0.08, cy(0.92), 0.10 + r, 1.0, 0.24 + r * 0.6, 1.0)
      ..cubicTo(0.45, 0.99, 0.60, 1.0, 0.86 - r * 0.4, 0.995)
      ..cubicTo(0.94, cy(0.95), 0.96, cy(0.75), 0.95, cy(0.5))
      ..cubicTo(0.93, cy(0.25), 0.88, cy(0.08), 1 - narrow, cej)
      ..quadraticBezierTo(0.5, cej - c * 0.16, narrow, cej)
      ..close();
    g.grooves
      ..moveTo(0.38, cy(0.92))
      ..lineTo(0.40, cy(0.45))
      ..moveTo(0.64, cy(0.92))
      ..lineTo(0.62, cy(0.45));
  } else if (pos == 3) {
    // Canine: one pointed cusp, long mesial slope shorter than distal.
    g.crown
      ..moveTo(0.22, cej)
      ..cubicTo(0.10, cy(0.15), 0.03, cy(0.45), 0.08, cy(0.66))
      ..cubicTo(0.20, cy(0.80), 0.40, cy(0.95), 0.53, 1.0)
      ..cubicTo(0.66, cy(0.94), 0.86, cy(0.82), 0.95, cy(0.62))
      ..cubicTo(0.97, cy(0.40), 0.90, cy(0.12), 0.78, cej)
      ..quadraticBezierTo(0.5, cej - c * 0.2, 0.22, cej)
      ..close();
    g.grooves
      ..moveTo(0.52, cy(0.22))
      ..quadraticBezierTo(0.50, cy(0.6), 0.53, cy(0.93));
  } else if (pos <= 5 && !primary) {
    // Premolars: bulbous crown with one sharp buccal cusp.
    g.crown
      ..moveTo(0.24, cej)
      ..cubicTo(0.10, cy(0.12), 0.02, cy(0.42), 0.07, cy(0.64))
      ..cubicTo(0.18, cy(0.82), 0.36, cy(0.94), 0.51, 1.0)
      ..cubicTo(0.66, cy(0.94), 0.84, cy(0.82), 0.94, cy(0.64))
      ..cubicTo(0.98, cy(0.42), 0.90, cy(0.12), 0.76, cej)
      ..quadraticBezierTo(0.5, cej - c * 0.12, 0.24, cej)
      ..close();
    g.grooves
      ..moveTo(0.50, cy(0.28))
      ..quadraticBezierTo(0.49, cy(0.6), 0.51, cy(0.9));
  } else {
    // Molars (and primary molars): wide crown, two or three buccal cusps.
    final threeCusps = !upper && pos == 6 && !primary;
    final neck = primary ? 0.16 : 0.18;
    g.crown
      ..moveTo(neck, cej)
      ..cubicTo(0.06, cy(0.10), 0.0, cy(0.38), 0.03, cy(0.62))
      ..cubicTo(0.05, cy(0.80), 0.08, cy(0.92), 0.14, cy(0.96));
    if (threeCusps) {
      g.crown
        ..quadraticBezierTo(0.20, 1.01, 0.30, cy(0.95))
        ..quadraticBezierTo(0.35, cy(0.90), 0.40, cy(0.94))
        ..quadraticBezierTo(0.52, 1.02, 0.62, cy(0.95))
        ..quadraticBezierTo(0.67, cy(0.90), 0.72, cy(0.95))
        ..quadraticBezierTo(0.82, 1.01, 0.90, cy(0.95));
      g.grooves
        ..moveTo(0.36, cy(0.91))
        ..lineTo(0.38, cy(0.55))
        ..moveTo(0.68, cy(0.91))
        ..lineTo(0.66, cy(0.48));
    } else {
      g.crown
        ..quadraticBezierTo(0.30, 1.02, 0.46, cy(0.95))
        ..quadraticBezierTo(0.50, cy(0.89), 0.54, cy(0.95))
        ..quadraticBezierTo(0.72, 1.02, 0.88, cy(0.96));
      g.grooves
        ..moveTo(0.50, cy(0.90))
        ..quadraticBezierTo(0.49, cy(0.7), 0.51, cy(0.45));
    }
    g.crown
      ..cubicTo(0.94, cy(0.92), 0.97, cy(0.80), 0.97, cy(0.62))
      ..cubicTo(0.99, cy(0.38), 0.94, cy(0.10), 1 - neck, cej)
      ..quadraticBezierTo(0.5, cej - c * 0.08, neck, cej)
      ..close();
  }

  // ---------- roots ----------
  final base = cej + c * 0.04; // roots start a little inside the crown (hidden behind it)
  final tipShift = primary ? 0.14 : 0.0;
  void root(double xl, double xr, double tipX, double tipY, {bool back = false, double bend = 0}) {
    final w = xr - xl;
    final midY = base - (base - tipY) * 0.5;
    final p = Path()
      ..moveTo(xl, base)
      ..cubicTo(xl - 0.02 + bend, midY + 0.08, tipX - w * 0.32, tipY + 0.10, tipX, tipY)
      ..cubicTo(tipX + w * 0.32, tipY + 0.10, xr + 0.02 + bend, midY + 0.08, xr, base)
      ..close();
    (back ? g.backRoots : g.roots).add(p);
    // canal: from the pulp chamber down the middle of the root to the apex
    final startX = (xl + xr) / 2;
    final pts = <Offset>[];
    for (var i = 0; i <= 12; i++) {
      final t = i / 12;
      final x = startX + (tipX - startX) * math.pow(t, 1.6) + bend * 0.5 * math.sin(t * math.pi);
      final y = cy(0.25) + (tipY + 0.05 - cy(0.25)) * t;
      pts.add(Offset(x, y));
    }
    if (!back) g.canals.add(pts);
  }

  if (primary) {
    if (pos <= 3) {
      root(0.28, 0.72, 0.47, 0.10 + tipShift);
    } else {
      // primary molars: thin roots flaring widely to make room for the successor
      if (upper) root(0.36, 0.64, 0.52, 0.12 + tipShift, back: true);
      root(0.16, 0.38, 0.04, 0.16 + tipShift);
      root(0.62, 0.84, 0.94, 0.14 + tipShift);
    }
  } else if (pos <= 2) {
    root(0.27, 0.73, 0.46, pos == 1 ? 0.04 : 0.06);
  } else if (pos == 3) {
    root(0.25, 0.75, 0.46, 0.0);
  } else if (pos == 4 && upper) {
    root(0.38, 0.74, 0.62, 0.08, back: true); // palatal
    root(0.25, 0.62, 0.38, 0.07); // buccal
  } else if (pos <= 5) {
    root(0.28, 0.72, 0.47, 0.05);
  } else if (pos == 8) {
    // wisdom tooth: short roots fused into one cone
    root(0.18, 0.84, 0.42, 0.18);
    g.grooves
      ..moveTo(0.48, base - 0.04)
      ..quadraticBezierTo(0.46, 0.4, 0.43, 0.24);
  } else if (upper) {
    root(0.32, 0.70, 0.52, 0.04, back: true); // palatal root, seen through
    root(0.10, 0.42, 0.17, 0.12, bend: -0.02); // disto-buccal
    root(0.56, 0.92, 0.80, 0.09, bend: 0.01); // mesio-buccal
  } else {
    // lower molars: mesial and distal roots, curving distally
    root(0.10, 0.44, 0.18, pos == 6 ? 0.08 : 0.10, bend: -0.02);
    root(0.56, 0.92, 0.70, pos == 6 ? 0.05 : 0.08, bend: -0.03);
  }

  // ---------- pulp chamber (seen through the glassy enamel) ----------
  final pulpTop = cy(0.12);
  final pulpBottom = cy(pos <= 3 ? 0.55 : 0.42);
  final pl = pos >= 6 || (primary && pos >= 4) ? 0.30 : 0.38;
  final pr = 1 - pl;
  g.pulp
    ..moveTo(pl, pulpTop)
    ..quadraticBezierTo(pl - 0.04, pulpBottom, 0.5, pulpBottom)
    ..quadraticBezierTo(pr + 0.04, pulpBottom, pr, pulpTop)
    ..quadraticBezierTo(0.5, pulpTop - 0.03, pl, pulpTop)
    ..close();
  return g;
}

/// Paints an anatomically shaped tooth with a glassy (enamel-like) look and the
/// tooth's clinical status drawn on it.
class RealisticToothPainter extends CustomPainter {
  /// Blur is costly in the browser renderer, where every tooth repaints it;
  /// there the soft edges are dropped and the shapes stay the same.
  static MaskFilter? _blur(double sigma) => kIsWeb ? null : MaskFilter.blur(BlurStyle.normal, sigma);

  final int position; // FDI position 1..8
  final bool isUpper;
  final bool isPrimary;
  final bool mirror; // true for the patient's left side
  final String status;
  final bool highlight;
  final bool showGum;

  RealisticToothPainter({
    required this.position,
    required this.isUpper,
    required this.isPrimary,
    required this.mirror,
    required this.status,
    this.highlight = false,
    this.showGum = true,
  });

  static final Map<String, _ToothGeometry> _cache = {};

  _ToothGeometry get _geometry =>
      _cache.putIfAbsent('$position-$isUpper-$isPrimary', () => _buildGeometry(position, isUpper, isPrimary));

  /// Maps unit coordinates (root up, mesial right) to the box.
  Matrix4 _transform(Size size) {
    final m = Matrix4.identity();
    m.translate(mirror ? size.width : 0.0, isUpper ? 0.0 : size.height);
    m.scale(mirror ? -size.width : size.width, isUpper ? size.height : -size.height);
    return m;
  }

  /// Rect (in box pixels) of the crown and root areas, used by the gesture code.
  static ({double cejY, bool rootOnTop}) zones(Size size, int position, bool isUpper, bool isPrimary) {
    final c = toothCrownFraction(position, isPrimary: isPrimary);
    final cej = (1 - c) * size.height;
    return (cejY: isUpper ? cej : size.height - cej, rootOnTop: isUpper);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = _geometry;
    final m = _transform(size).storage;
    Path t(Path p) => p.transform(m);
    Offset tp(Offset o) {
      final x = mirror ? size.width - o.dx * size.width : o.dx * size.width;
      final y = isUpper ? o.dy * size.height : size.height - o.dy * size.height;
      return Offset(x, y);
    }

    final crown = t(g.crown);
    final crownBounds = crown.getBounds();
    final cejY = isUpper ? g.cej * size.height : size.height - g.cej * size.height;
    final missing = status == 'missing';
    final implant = status == 'implant';

    // ---- gum (translucent pink band around the neck) ----
    if (showGum) {
      final gumTop = isUpper ? cejY - size.height * 0.16 : cejY - size.height * 0.015;
      final gumBottom = isUpper ? cejY + size.height * 0.015 : cejY + size.height * 0.16;
      final gumRect = Rect.fromLTRB(-1, gumTop, size.width + 1, gumBottom);
      canvas.drawRect(
        gumRect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, isUpper ? gumTop : gumBottom),
            Offset(0, isUpper ? gumBottom : gumTop),
            [const Color(0x00F3A3B5), const Color(0x55EE8FA6), const Color(0x80E77D97)],
            [0, 0.6, 1],
          ),
      );
    }

    if (missing) {
      _paintGhost(canvas, size, g, t);
      return;
    }

    if (highlight) {
      canvas.drawPath(
        crown,
        Paint()
          ..color = const Color(0x553B82F6)
          ..maskFilter = _blur(6),
      );
    }

    // ---- roots ----
    if (implant) {
      _paintImplant(canvas, size, cejY, tp);
    } else {
      final nonVital = status == 'non_vital';
      for (final r in g.backRoots) {
        final p = t(r);
        canvas.drawPath(p, Paint()..color = const Color(0x40E9D8B4));
        canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8
            ..color = const Color(0x55B39B72),
        );
      }
      for (final r in g.roots) {
        final p = t(r);
        final b = p.getBounds();
        canvas.drawPath(
          p,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(b.left, 0),
              Offset(b.right, 0),
              nonVital
                  ? [const Color(0xCCC9B9A3), const Color(0xCCE4D8C6), const Color(0xCCB3A08A)]
                  : [const Color(0xCCE4D0A8), const Color(0xCCFBF3E2), const Color(0xCCD9C29A)],
              [0, 0.45, 1],
            ),
        );
        canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..color = const Color(0xAA9E855C),
        );
      }
      // canals, faintly visible through the root
      final canalPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.3
        ..color = const Color(0x40C0606E);
      for (final canal in g.canals) {
        canvas.drawPath(_polyline(canal.map(tp).toList()), canalPaint);
      }
    }

    // ---- crown (glass enamel) ----
    final crowned = status == 'crowned' || status == 'bridge';
    List<Color> crownColors;
    Color outline;
    if (crowned) {
      crownColors = status == 'bridge'
          ? [const Color(0xFFF7D9A6), const Color(0xFFFFF4DC), const Color(0xFFD9A35A)]
          : [const Color(0xFFF4C95D), const Color(0xFFFFF1C1), const Color(0xFFC9921E)];
      outline = status == 'bridge' ? const Color(0xFFA0601C) : const Color(0xFF9C6B12);
    } else if (status == 'non_vital') {
      crownColors = [const Color(0xF0C8BDB1), const Color(0xF0E7DFD5), const Color(0xF0AFA293)];
      outline = const Color(0xFF7A6A5C);
    } else {
      crownColors = [const Color(0xEED6E6EE), const Color(0xF5FFFFFF), const Color(0xEEC3D5E0)];
      outline = switch (status) {
        'decayed' => const Color(0xFFD64545),
        'filled' => const Color(0xFF2F6FDB),
        'root_canal' => const Color(0xFFE0722F),
        'to_be_extracted' => const Color(0xFFE53935),
        _ => const Color(0xFF7F9AAB),
      };
    }

    // soft drop shadow for depth
    canvas.drawPath(
      crown.shift(const Offset(0, 1.5)),
      Paint()
        ..color = const Color(0x22000000)
        ..maskFilter = _blur(2.5),
    );
    canvas.drawPath(
      crown,
      Paint()
        ..shader = ui.Gradient.linear(Offset(crownBounds.left, 0), Offset(crownBounds.right, 0), crownColors, [
          0,
          0.4,
          1,
        ]),
    );
    // vertical shading: darker at the neck, lighter at the biting edge (translucent enamel)
    canvas.drawPath(
      crown,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, cejY),
          Offset(0, isUpper ? crownBounds.bottom : crownBounds.top),
          crowned
              ? [const Color(0x30FFFFFF), const Color(0x00FFFFFF)]
              : [const Color(0x30E9D7B0), const Color(0x00FFFFFF), const Color(0x308FC3E0)],
          crowned ? [0, 1] : [0, 0.6, 1],
        ),
    );

    if (!crowned) {
      // pulp chamber seen through the glass
      canvas.drawPath(t(g.pulp), Paint()..color = const Color(0x22D06070));
      canvas.drawPath(
        t(g.grooves),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..strokeCap = StrokeCap.round
          ..color = const Color(0x407F9AAB),
      );
    }

    _paintStatus(canvas, size, g, crown, crownBounds, cejY, tp);

    // glass highlight: a soft glossy streak on the mesial third + a specular dot
    canvas.save();
    canvas.clipPath(crown);
    final hx = mirror ? crownBounds.left + crownBounds.width * 0.30 : crownBounds.right - crownBounds.width * 0.30;
    final highlightRect = Rect.fromCenter(
      center: Offset(hx, crownBounds.center.dy),
      width: crownBounds.width * 0.22,
      height: crownBounds.height * 0.78,
    );
    canvas.drawOval(
      highlightRect,
      Paint()
        ..shader = ui.Gradient.radial(highlightRect.center, highlightRect.height / 2, [
          const Color(0xAAFFFFFF),
          const Color(0x00FFFFFF),
        ]),
    );
    canvas.drawCircle(
      Offset(hx, crownBounds.top + crownBounds.height * (isUpper ? 0.38 : 0.62)),
      math.max(1.4, crownBounds.width * 0.05),
      Paint()..color = const Color(0xCCFFFFFF),
    );
    canvas.restore();

    canvas.drawPath(
      crown,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = status == 'healthy' ? 1.2 : 1.8
        ..color = outline,
    );

    if (status == 'to_be_extracted') _paintBigX(canvas, size, const Color(0xFFE53935));
  }

  void _paintStatus(
    Canvas canvas,
    Size size,
    _ToothGeometry g,
    Path crown,
    Rect cb,
    double cejY,
    Offset Function(Offset) tp,
  ) {
    switch (status) {
      case 'decayed':
        canvas.save();
        canvas.clipPath(crown);
        final c = Offset(
          cb.center.dx + (mirror ? -1 : 1) * cb.width * 0.08,
          isUpper ? cb.top + cb.height * 0.68 : cb.bottom - cb.height * 0.68,
        );
        final r = cb.width * 0.24;
        canvas.drawOval(
          Rect.fromCenter(center: c, width: r * 2.1, height: r * 1.6),
          Paint()
            ..shader = ui.Gradient.radial(
              c,
              r * 1.1,
              [const Color(0xFF3B2414), const Color(0xCC6B3F1F), const Color(0x00A0622D)],
              [0, 0.55, 1],
            ),
        );
        canvas.restore();
        break;
      case 'filled':
        final rect = Rect.fromCenter(
          center: Offset(cb.center.dx, isUpper ? cb.top + cb.height * 0.62 : cb.bottom - cb.height * 0.62),
          width: cb.width * 0.52,
          height: cb.height * 0.34,
        );
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(rect.height * 0.45));
        canvas.drawRRect(
          rr,
          Paint()
            ..shader = ui.Gradient.linear(
              rect.topLeft,
              rect.bottomRight,
              [const Color(0xFF8FB4F5), const Color(0xFF2F6FDB), const Color(0xFF7AA3EE)],
              [0, 0.5, 1],
            ),
        );
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color(0xFF1E4FA8),
        );
        break;
      case 'root_canal':
        final gp = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(2.6, size.width * 0.07)
          ..color = const Color(0xFFE0722F);
        for (final canal in g.canals) {
          canvas.drawPath(_polyline(canal.map(tp).toList()), gp);
        }
        // access cavity filling on the crown
        final rect = Rect.fromCenter(
          center: Offset(cb.center.dx, isUpper ? cb.top + cb.height * 0.4 : cb.bottom - cb.height * 0.4),
          width: cb.width * 0.36,
          height: cb.height * 0.32,
        );
        canvas.drawOval(rect, Paint()..color = const Color(0xFF9AA4AD));
        break;
      case 'non_vital':
        final lesion = Paint()
          ..shader = null
          ..color = const Color(0x66E53935)
          ..maskFilter = _blur(2);
        for (final canal in g.canals) {
          canvas.drawCircle(tp(canal.last), math.max(3.5, size.width * 0.09), lesion);
        }
        final dark = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6
          ..color = const Color(0x995D4A3A);
        for (final canal in g.canals) {
          canvas.drawPath(_polyline(canal.map(tp).toList()), dark);
        }
        break;
      case 'bridge':
        final y = isUpper ? cb.top + cb.height * 0.5 : cb.bottom - cb.height * 0.5;
        final bar = Paint()
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFA0601C);
        canvas.drawLine(Offset(-2, y), Offset(cb.left + 2, y), bar);
        canvas.drawLine(Offset(cb.right - 2, y), Offset(size.width + 2, y), bar);
        break;
    }
  }

  void _paintImplant(Canvas canvas, Size size, double cejY, Offset Function(Offset) tp) {
    final dir = isUpper ? -1.0 : 1.0;
    final cx = size.width / 2;
    final top = cejY + dir * 2;
    final len = (isUpper ? cejY : size.height - cejY) * 0.82;
    final w = math.min(size.width * 0.34, 16.0);
    // abutment
    final abut = Rect.fromCenter(center: Offset(cx, cejY + dir * 3), width: w * 0.8, height: 7);
    canvas.drawRect(abut, Paint()..color = const Color(0xFFB8C2C9));
    // threaded body
    final body = Path();
    final steps = (len / 6).floor();
    final left = <Offset>[];
    final right = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final y = top + dir * i * 6;
      final taper = 1 - (i / steps) * 0.35;
      left.add(Offset(cx - w / 2 * taper - (i.isOdd ? 2 : 0), y));
      right.add(Offset(cx + w / 2 * taper + (i.isOdd ? 2 : 0), y));
    }
    body.moveTo(left.first.dx, left.first.dy);
    for (final p in left.skip(1)) {
      body.lineTo(p.dx, p.dy);
    }
    body.quadraticBezierTo(cx, top + dir * (len + 4), right.last.dx, right.last.dy);
    for (final p in right.reversed.skip(1)) {
      body.lineTo(p.dx, p.dy);
    }
    body.close();
    final b = body.getBounds();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(b.left, 0),
          Offset(b.right, 0),
          [const Color(0xFF7D8A93), const Color(0xFFE8EDF0), const Color(0xFF6B7780)],
          [0, 0.45, 1],
        ),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0xFF46535C),
    );
  }

  void _paintGhost(Canvas canvas, Size size, _ToothGeometry g, Path Function(Path) t) {
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0x667D8790);
    for (final p in [...g.roots.map(t), t(g.crown)]) {
      canvas.drawPath(_dashed(p, 4, 3), dash);
    }
    canvas.drawPath(t(g.crown), Paint()..color = const Color(0x14000000));
  }

  void _paintBigX(Canvas canvas, Size size, Color color) {
    final p = Paint()
      ..strokeWidth = math.max(3.0, size.width * 0.08)
      ..strokeCap = StrokeCap.round
      ..color = color.withOpacity(0.85);
    final inset = size.width * 0.12;
    canvas.drawLine(Offset(inset, size.height * 0.1), Offset(size.width - inset, size.height * 0.9), p);
    canvas.drawLine(Offset(size.width - inset, size.height * 0.1), Offset(inset, size.height * 0.9), p);
  }

  static Path _polyline(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    return p;
  }

  static Path _dashed(Path source, double dash, double gap) {
    final out = Path();
    for (final metric in source.computeMetrics()) {
      double d = 0;
      while (d < metric.length) {
        out.addPath(metric.extractPath(d, math.min(d + dash, metric.length)), Offset.zero);
        d += dash + gap;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant RealisticToothPainter old) =>
      old.status != status ||
      old.position != position ||
      old.isUpper != isUpper ||
      old.isPrimary != isPrimary ||
      old.mirror != mirror ||
      old.highlight != highlight ||
      old.showGum != showGum;
}
