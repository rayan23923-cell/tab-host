import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/ortho_record.dart';
import '../dental_chart/realistic_tooth_painter.dart';

/// Groups of items that can be shown or hidden on the chart.
enum OrthoLayer { brackets, wires, chains, elastics, ligatures, tags }

OrthoLayer orthoLayerOf(String type) {
  switch (type) {
    case OrthoItemType.bracket:
    case OrthoItemType.band:
    case OrthoItemType.extraction:
      return OrthoLayer.brackets;
    case OrthoItemType.chain:
    case OrthoItemType.coil:
      return OrthoLayer.chains;
    case OrthoItemType.elastic:
      return OrthoLayer.elastics;
    default:
      return OrthoLayer.ligatures;
  }
}

/// Colours a doctor can pick for chains and elastics, by key.
const Map<String, Color> kOrthoColors = {
  'grey': Color(0xFF8A94A6),
  'clear': Color(0xFFB9D6E3),
  'pink': Color(0xFFE85D9A),
  'red': Color(0xFFD64545),
  'blue': Color(0xFF2F6FDB),
  'green': Color(0xFF2E9E5B),
  'purple': Color(0xFF7E57C2),
  'orange': Color(0xFFE08A1E),
  'black': Color(0xFF333333),
};

Color orthoColor(String? key, {Color fallback = const Color(0xFF8A94A6)}) => kOrthoColors[key] ?? fallback;

Color orthoWireColor(String material) {
  switch (material) {
    case 'ss':
      return const Color(0xFF5E6B7A);
    case 'tma':
    case 'beta_ti':
      return const Color(0xFFA88A4E);
    case 'copper_niti':
      return const Color(0xFFB87333);
    case 'thermal':
      return const Color(0xFF4F7FB0);
    default:
      return const Color(0xFF7D8FA8);
  }
}

/// Where each tooth sits on the orthodontic chart.
class OrthoChartLayout {
  static const double side = 26;
  static const double badgeRow = 34;
  static const double jawGap = 26;
  static const double midGap = 8;
  static const double heightFactor = 0.8;

  final OrthoDentition dentition;
  final Set<String> primaryTeeth;
  final Map<int, Rect> boxes = {};
  late final List<int> upper;
  late final List<int> lower;
  late final Size size;
  late final double occlusalY;
  late final double midlineX;

  OrthoChartLayout(this.dentition, {this.primaryTeeth = const {}}) {
    upper = OrthoTeeth.upper(dentition);
    lower = OrthoTeeth.lower(dentition);
    Size box(int t) {
      final s = toothBoxSize(t % 10, isPrimary: drawnPrimary(t));
      return Size(s.width, s.height * heightFactor);
    }

    double rowWidth(List<int> row) {
      var w = midGap;
      for (final t in row) {
        w += box(t).width;
      }
      return w;
    }

    final width = math.max(rowWidth(upper), rowWidth(lower)) + side * 2;
    final upperH = upper.map((t) => box(t).height).fold<double>(0, math.max);
    final lowerH = lower.map((t) => box(t).height).fold<double>(0, math.max);
    occlusalY = badgeRow + upperH + jawGap / 2;
    midlineX = width / 2;

    void place(List<int> row, bool isUpper) {
      // Each half is laid out outwards from the midline, so both jaws line up at the centre.
      final half = row.length ~/ 2;
      var x = midlineX - midGap / 2;
      for (var i = half - 1; i >= 0; i--) {
        final s = box(row[i]);
        x -= s.width;
        final y = isUpper ? occlusalY - jawGap / 2 - s.height : occlusalY + jawGap / 2;
        boxes[row[i]] = Rect.fromLTWH(x, y, s.width, s.height);
      }
      x = midlineX + midGap / 2;
      for (var i = half; i < row.length; i++) {
        final s = box(row[i]);
        final y = isUpper ? occlusalY - jawGap / 2 - s.height : occlusalY + jawGap / 2;
        boxes[row[i]] = Rect.fromLTWH(x, y, s.width, s.height);
        x += s.width;
      }
    }

    place(upper, true);
    place(lower, false);
    size = Size(width, occlusalY + jawGap / 2 + lowerH + badgeRow);
  }

  bool drawnPrimary(int tooth) => OrthoTeeth.isPrimary(tooth) || primaryTeeth.contains('$tooth');

  /// Height of the crown/root border inside a tooth's box.
  double cejY(int tooth) {
    final r = boxes[tooth]!;
    return RealisticToothPainter.zones(r.size, tooth % 10, OrthoTeeth.isUpper(tooth), drawnPrimary(tooth)).cejY;
  }

  /// Where the bracket (and the wire) sits on a tooth's crown.
  Offset bracketPoint(int tooth) {
    final r = boxes[tooth];
    if (r == null) return Offset.zero;
    final c = cejY(tooth);
    final y = OrthoTeeth.isUpper(tooth) ? c + (r.height - c) * 0.42 : c * 0.58;
    return Offset(r.center.dx, r.top + y);
  }

  /// Where an elastic hooks on a tooth: a little towards the gum from the bracket.
  Offset hookPoint(int tooth) {
    final p = bracketPoint(tooth);
    return p.translate(0, OrthoTeeth.isUpper(tooth) ? -7 : 7);
  }

  /// Crown rectangle of a tooth.
  Rect crownRect(int tooth) {
    final r = boxes[tooth]!;
    final c = cejY(tooth);
    return OrthoTeeth.isUpper(tooth)
        ? Rect.fromLTRB(r.left, r.top + c, r.right, r.bottom)
        : Rect.fromLTRB(r.left, r.top, r.right, r.top + c);
  }

  /// The tooth under a point, if any (a tap anywhere in a tooth's column of its jaw counts).
  int? toothAt(Offset p) {
    final isUpper = p.dy < occlusalY;
    for (final t in isUpper ? upper : lower) {
      final r = boxes[t]!;
      if (p.dx >= r.left && p.dx < r.right) {
        final top = isUpper ? badgeRow - 4 : occlusalY;
        final bottom = isUpper ? occlusalY : size.height - badgeRow + 4;
        if (p.dy >= top && p.dy <= bottom) return t;
      }
    }
    return null;
  }

  /// Teeth of a jaw row between two teeth, in arch order.
  List<int> span(int from, int to) {
    final row = OrthoTeeth.isUpper(from) ? upper : lower;
    return OrthoTeeth.span(row, from, to);
  }

  /// True when the tooth is on the patient's left (its distal side is to the right on screen).
  bool distalIsRight(int tooth) => OrthoTeeth.isMirrored(tooth);
}

/// The orthodontic chart: both jaws drawn with the realistic teeth of the main dental chart, and
/// on top of them everything on the teeth at one visit.
class OrthoChartView extends StatelessWidget {
  final OrthoVisit visit;
  final Map<String, String> dentalChart;
  final Set<String> primaryTeeth;
  final Set<OrthoLayer> hidden;
  final bool showGrid;
  final Set<int> selected;
  final bool isArabic;
  final void Function(int tooth)? onToothTap;
  final void Function(int tooth)? onToothLongPress;
  final void Function(int from, int to)? onDrag;
  final void Function(bool upper)? onWireTap;

  const OrthoChartView({
    super.key,
    required this.visit,
    this.dentalChart = const {},
    this.primaryTeeth = const {},
    this.hidden = const {},
    this.showGrid = false,
    this.selected = const {},
    this.isArabic = true,
    this.onToothTap,
    this.onToothLongPress,
    this.onDrag,
    this.onWireTap,
  });

  String _t(String ar, String en) => isArabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final layout = OrthoChartLayout(visit.dentition, primaryTeeth: primaryTeeth);
    int? dragFrom;
    Offset? dragNow;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        width: layout.size.width,
        height: layout.size.height,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.86),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x22000000)),
        ),
        child: StatefulBuilder(
          builder: (context, setLocal) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: onToothTap == null
                  ? null
                  : (d) {
                      final t = layout.toothAt(d.localPosition);
                      if (t != null) onToothTap!(t);
                    },
              onLongPressStart: onToothLongPress == null
                  ? null
                  : (d) {
                      final t = layout.toothAt(d.localPosition);
                      if (t != null) onToothLongPress!(t);
                    },
              onPanStart: onDrag == null
                  ? null
                  : (d) => setLocal(() {
                        dragFrom = layout.toothAt(d.localPosition);
                        dragNow = d.localPosition;
                      }),
              onPanUpdate: onDrag == null ? null : (d) => setLocal(() => dragNow = d.localPosition),
              onPanEnd: onDrag == null
                  ? null
                  : (_) {
                      final from = dragFrom;
                      final end = dragNow;
                      setLocal(() {
                        dragFrom = null;
                        dragNow = null;
                      });
                      if (from == null || end == null) return;
                      final to = layout.toothAt(end);
                      if (to != null) onDrag!(from, to);
                    },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (showGrid) Positioned.fill(child: CustomPaint(painter: _GridPainter(layout))),
                  for (final t in [...layout.upper, ...layout.lower]) _tooth(layout, t),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: OrthoOverlayPainter(
                          layout: layout,
                          visit: visit,
                          hidden: hidden,
                          dragFrom: dragFrom,
                          dragTo: dragNow,
                        ),
                      ),
                    ),
                  ),
                  _wireBadge(context, layout, true),
                  _wireBadge(context, layout, false),
                  // Quadrant names, from the dentist's view.
                  _corner(layout, _t('أيمن علوي', 'Upper right'), top: true, left: true),
                  _corner(layout, _t('أيسر علوي', 'Upper left'), top: true, left: false),
                  _corner(layout, _t('أيمن سفلي', 'Lower right'), top: false, left: true),
                  _corner(layout, _t('أيسر سفلي', 'Lower left'), top: false, left: false),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _tooth(OrthoChartLayout layout, int t) {
    final r = layout.boxes[t]!;
    final isUpper = OrthoTeeth.isUpper(t);
    final status = dentalChart['$t'] ?? 'healthy';
    return Positioned(
      left: r.left,
      top: r.top,
      width: r.width,
      height: r.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              key: ValueKey('ortho-tooth-$t'),
              painter: RealisticToothPainter(
                position: t % 10,
                isUpper: isUpper,
                isPrimary: layout.drawnPrimary(t),
                mirror: OrthoTeeth.isMirrored(t),
                status: status == 'missing' || status == 'implant' ? status : 'healthy',
                highlight: selected.contains(t),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: isUpper ? 2 : null,
            bottom: isUpper ? null : 2,
            child: Text(
              '$t',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: selected.contains(t) ? const Color(0xFF7E57C2) : const Color(0xFF6B7A8C),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _corner(OrthoChartLayout layout, String text, {required bool top, required bool left}) {
    return Positioned(
      top: top ? 6 : null,
      bottom: top ? null : 6,
      left: left ? 8 : null,
      right: left ? null : 8,
      child: Text(text, style: const TextStyle(fontSize: 10, color: Color(0xFF8A94A6), fontWeight: FontWeight.w700)),
    );
  }

  Widget _wireBadge(BuildContext context, OrthoChartLayout layout, bool upper) {
    final wire = visit.wire(upper);
    final hiddenWire = hidden.contains(OrthoLayer.wires);
    final text = wire == null
        ? _t(upper ? 'بلا سلك علوي' : 'بلا سلك سفلي', upper ? 'No upper wire' : 'No lower wire')
        : orthoWireName(wire, isArabic: isArabic);
    return Positioned(
      left: 0,
      right: 0,
      top: upper ? 6 : null,
      bottom: upper ? null : 6,
      child: Center(
        child: Opacity(
          opacity: hiddenWire ? 0.4 : 1,
          child: InkWell(
            key: ValueKey('ortho-wire-badge-${upper ? 'upper' : 'lower'}'),
            borderRadius: BorderRadius.circular(20),
            onTap: onWireTap == null ? null : () => onWireTap!(upper),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: wire == null ? const Color(0x11000000) : orthoWireColor(wire.material).withOpacity(0.14),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: wire == null ? const Color(0x22000000) : orthoWireColor(wire.material)),
              ),
              child: Directionality(
                textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: wire == null ? const Color(0xFF8A94A6) : orthoWireColor(wire.material),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String orthoWireMaterialName(String m, {bool isArabic = true}) {
  String t(String ar, String en) => isArabic ? ar : en;
  switch (m) {
    case 'ss':
      return t('ستانلس ستيل', 'Stainless steel');
    case 'tma':
      return t('تيتانيوم موليبدنيوم', 'TMA');
    case 'beta_ti':
      return t('بيتا تيتانيوم', 'Beta titanium');
    case 'thermal':
      return t('نيكل تيتانيوم حراري', 'Heat-activated NiTi');
    case 'copper_niti':
      return t('نيكل تيتانيوم نحاسي', 'Copper NiTi');
    default:
      return t('نيكل تيتانيوم', 'NiTi');
  }
}

String orthoWireSectionName(String s, {bool isArabic = true}) {
  String t(String ar, String en) => isArabic ? ar : en;
  switch (s) {
    case 'rect':
      return t('مستطيل', 'rectangular');
    case 'square':
      return t('مربع', 'square');
    default:
      return t('دائري', 'round');
  }
}

/// "سلك نيكل تيتانيوم دائري 0.016"
String orthoWireName(OrthoWire w, {bool isArabic = true}) => isArabic
    ? 'سلك ${orthoWireMaterialName(w.material)} ${orthoWireSectionName(w.section)} ${w.size}'
    : '${orthoWireMaterialName(w.material, isArabic: false)} ${orthoWireSectionName(w.section, isArabic: false)} ${w.size} wire';

class _GridPainter extends CustomPainter {
  final OrthoChartLayout layout;
  _GridPainter(this.layout);

  @override
  void paint(Canvas canvas, Size size) {
    final minor = Paint()
      ..color = const Color(0x147E57C2)
      ..strokeWidth = 1;
    final major = Paint()
      ..color = const Color(0x267E57C2)
      ..strokeWidth = 1;
    // One square is about a millimetre at the size the teeth are drawn (a molar crown ~ 10 mm).
    const step = 5.0;
    var i = 0;
    for (var x = layout.midlineX; x < size.width; x += step, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), i % 5 == 0 ? major : minor);
    }
    i = 1;
    for (var x = layout.midlineX - step; x > 0; x -= step, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), i % 5 == 0 ? major : minor);
    }
    i = 0;
    for (var y = layout.occlusalY; y < size.height; y += step, i++) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), i % 5 == 0 ? major : minor);
    }
    i = 1;
    for (var y = layout.occlusalY - step; y > 0; y -= step, i++) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), i % 5 == 0 ? major : minor);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) => old.layout.dentition != layout.dentition;
}

/// Draws the midline, the brackets, bands, wires, chains, springs, elastics, ties, planned
/// extractions and # tags of one visit over the teeth.
class OrthoOverlayPainter extends CustomPainter {
  final OrthoChartLayout layout;
  final OrthoVisit visit;
  final Set<OrthoLayer> hidden;
  final int? dragFrom;
  final Offset? dragTo;

  OrthoOverlayPainter({required this.layout, required this.visit, this.hidden = const {}, this.dragFrom, this.dragTo});

  bool _has(int t) => layout.boxes.containsKey(t);

  @override
  void paint(Canvas canvas, Size size) {
    // Midline and occlusal plane.
    final guide = Paint()
      ..color = const Color(0x337E57C2)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(layout.midlineX, OrthoChartLayout.badgeRow), Offset(layout.midlineX, size.height - OrthoChartLayout.badgeRow), guide);
    canvas.drawLine(Offset(OrthoChartLayout.side / 2, layout.occlusalY), Offset(size.width - OrthoChartLayout.side / 2, layout.occlusalY), guide);

    final items = visit.items.where((i) => !hidden.contains(orthoLayerOf(i.type)) && i.teeth.every(_has)).toList();

    for (final i in items.where((i) => i.type == OrthoItemType.extraction)) {
      _extraction(canvas, i.teeth.first);
    }
    if (!hidden.contains(OrthoLayer.wires)) {
      for (final upper in [true, false]) {
        final w = visit.wire(upper);
        if (w != null && _has(w.from) && _has(w.to)) _wire(canvas, w);
      }
    }
    for (final i in items.where((i) => i.type == OrthoItemType.ligature)) {
      _ligature(canvas, i);
    }
    for (final i in items.where((i) => i.type == OrthoItemType.band)) {
      _band(canvas, i);
    }
    for (final i in items.where((i) => i.type == OrthoItemType.bracket)) {
      _bracket(canvas, i);
    }
    for (final i in items.where((i) => i.type == OrthoItemType.chain)) {
      _chain(canvas, i);
    }
    for (final i in items.where((i) => i.type == OrthoItemType.coil)) {
      _coil(canvas, i);
    }
    for (final i in items.where((i) => i.type == OrthoItemType.elastic)) {
      _elastic(canvas, i);
    }
    if (!hidden.contains(OrthoLayer.tags)) {
      for (final t in visit.taggedTeeth.where(_has)) {
        _tag(canvas, t);
      }
    }

    // Line being dragged.
    if (dragFrom != null && dragTo != null && _has(dragFrom!)) {
      canvas.drawLine(
        layout.bracketPoint(dragFrom!),
        dragTo!,
        Paint()
          ..color = const Color(0xAA7E57C2)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  List<Offset> _spanPoints(int from, int to, {double dy = 0}) =>
      [for (final t in layout.span(from, to)) layout.bracketPoint(t).translate(0, dy)];

  Path _smooth(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) return path;
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      path.quadraticBezierTo(a.dx, a.dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  void _wire(Canvas canvas, OrthoWire w) {
    final pts = _spanPoints(w.from, w.to);
    if (pts.length < 2) return;
    final color = orthoWireColor(w.material);
    final width = w.section == 'round' ? 1.8 : 2.8;
    final path = _smooth(pts);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withOpacity(0.8)
        ..strokeWidth = width + 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  void _bracket(Canvas canvas, OrthoItem i) {
    final t = i.teeth.first;
    final p = layout.bracketPoint(t);
    final w = math.min(layout.boxes[t]!.width * 0.42, 17.0);
    final h = w * 0.82;
    final rect = Rect.fromCenter(center: p, width: w, height: h);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.18));
    final material = i.prop('material') ?? 'metal';
    final fill = material == 'ceramic' ? const Color(0xFFF4F1EA) : const Color(0xFFA9B4C2);
    final edge = material == 'ceramic' ? const Color(0xFFB8B0A0) : const Color(0xFF5E6B7A);
    canvas.drawRRect(rr, Paint()..color = fill);
    canvas.drawRRect(
      rr,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    // Wings and the slot the wire runs in.
    final wing = Paint()
      ..color = edge
      ..strokeWidth = 1;
    canvas.drawLine(Offset(rect.center.dx, rect.top), Offset(rect.center.dx, rect.bottom), wing);
    canvas.drawRect(
      Rect.fromCenter(center: p, width: w, height: h * 0.22),
      Paint()..color = material == 'ceramic' ? const Color(0xFFD9D2C3) : const Color(0xFF6E7B8B),
    );
    if (material == 'self_ligating') {
      // The sliding door over the slot.
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: p, width: w * 0.8, height: h * 0.42), const Radius.circular(2)),
        Paint()
          ..color = const Color(0xFF2F6FDB)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3,
      );
    }
    if (i.prop('hook') == 'yes') {
      final up = OrthoTeeth.isUpper(t);
      canvas.drawLine(
        Offset(rect.right - 2, up ? rect.top : rect.bottom),
        Offset(rect.right + 2, up ? rect.top - 5 : rect.bottom + 5),
        Paint()
          ..color = edge
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _band(Canvas canvas, OrthoItem i) {
    final t = i.teeth.first;
    final crown = layout.crownRect(t);
    final p = layout.bracketPoint(t);
    final rect = Rect.fromCenter(center: p, width: crown.width * 0.86, height: crown.height * 0.62);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(5));
    canvas.drawRRect(rr, Paint()..color = const Color(0x33A9B4C2));
    canvas.drawRRect(
      rr,
      Paint()
        ..color = const Color(0xFF6E7B8B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    // Buccal tube, shown as a green dot on the far (distal) side.
    final right = layout.distalIsRight(t);
    final tube = Offset(right ? rect.right - 6 : rect.left + 6, p.dy);
    canvas.drawCircle(tube, 4.2, Paint()..color = const Color(0xFF2E9E5B));
    canvas.drawCircle(
      tube,
      4.2,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _chain(Canvas canvas, OrthoItem i) {
    if (i.teeth.length < 2) return;
    final up = OrthoTeeth.isUpper(i.teeth.first);
    final pts = _spanPoints(i.teeth.first, i.teeth.last, dy: up ? -3 : 3);
    if (pts.length < 2) return;
    final color = orthoColor(i.prop('color'), fallback: const Color(0xFF8A94A6));
    final path = _smooth(pts);
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d <= metric.length; d += 7) {
        final pos = metric.getTangentForOffset(d)?.position;
        if (pos != null) canvas.drawCircle(pos, 2.8, ring);
      }
    }
  }

  void _coil(Canvas canvas, OrthoItem i) {
    if (i.teeth.length < 2) return;
    final a = layout.bracketPoint(i.teeth.first);
    final b = layout.bracketPoint(i.teeth.last);
    final open = i.prop('kind') != 'closed';
    final len = (b - a).distance;
    if (len < 4) return;
    final dir = (b - a) / len;
    final normal = Offset(-dir.dy, dir.dx);
    final pitch = open ? 4.5 : 2.4;
    final amp = open ? 5.0 : 4.0;
    final path = Path()..moveTo(a.dx, a.dy);
    var s = 0.0;
    var k = 0;
    while (s < len) {
      final p = a + dir * s + normal * (k.isEven ? amp : -amp);
      path.lineTo(p.dx, p.dy);
      s += pitch / 2;
      k++;
    }
    path.lineTo(b.dx, b.dy);
    canvas.drawPath(
      path,
      Paint()
        ..color = open ? const Color(0xFF4F7FB0) : const Color(0xFF7E57C2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  void _elastic(Canvas canvas, OrthoItem i) {
    final pts = [for (final t in i.teeth) layout.hookPoint(t)];
    if (pts.length < 2) return;
    final kind = i.prop('kind') ?? OrthoElastic.class2;
    final closed = kind == OrthoElastic.box || kind == OrthoElastic.triangle;
    final path = Path()..addPolygon(pts, closed);
    final color = orthoColor(i.prop('color'), fallback: const Color(0xFFE08A1E));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (final p in pts) {
      canvas.drawCircle(p, 2.6, Paint()..color = color);
    }
  }

  void _ligature(Canvas canvas, OrthoItem i) {
    if (i.teeth.length < 2) return;
    final pts = _spanPoints(i.teeth.first, i.teeth.last);
    if (pts.length < 2) return;
    final paint = Paint()
      ..color = const Color(0xFF4A5563)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    // A figure-of-eight tie: two waves crossing between neighbouring teeth.
    for (var k = 0; k < pts.length - 1; k++) {
      final a = pts[k];
      final b = pts[k + 1];
      for (final sign in [1.0, -1.0]) {
        final path = Path()..moveTo(a.dx, a.dy);
        final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
        path.quadraticBezierTo((a.dx + mid.dx) / 2, a.dy + 6 * sign, mid.dx, mid.dy);
        path.quadraticBezierTo((mid.dx + b.dx) / 2, b.dy - 6 * sign, b.dx, b.dy);
        canvas.drawPath(path, paint);
      }
    }
  }

  void _extraction(Canvas canvas, int t) {
    final r = layout.boxes[t]!.deflate(4);
    final paint = Paint()
      ..color = const Color(0xCCE08A1E)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawRect(r, Paint()..color = const Color(0x22FFFFFF));
    canvas.drawLine(r.topLeft, r.bottomRight, paint);
    canvas.drawLine(r.topRight, r.bottomLeft, paint);
  }

  void _tag(Canvas canvas, int t) {
    final r = layout.boxes[t]!;
    final up = OrthoTeeth.isUpper(t);
    final c = Offset(r.center.dx, up ? r.top + 20 : r.bottom - 20);
    canvas.drawCircle(c, 7, Paint()..color = const Color(0xFFF5C518));
    final tp = TextPainter(
      text: const TextSpan(text: '#', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF5A4500))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant OrthoOverlayPainter old) =>
      old.visit != visit ||
      old.hidden != hidden ||
      old.dragFrom != dragFrom ||
      old.dragTo != dragTo ||
      old.layout.dentition != layout.dentition;
}
