import 'dart:math' as math;
import 'dart:ui';

/// Recognises the simple shapes a doctor draws over a tooth and maps each one to
/// a dental-chart status:
///
/// * two crossing diagonal strokes (X) -> `missing` (مقلوع)
/// * one long vertical stroke (along the root) -> `root_canal` (حشوة جذر)
/// * one horizontal stroke (across the crown) -> `filled` (حشوة)
/// * a closed loop (circle around the tooth) -> `crowned` (تاج)
/// * a zig-zag / scribble -> `decayed` (تسوس)
/// * one single diagonal stroke -> `to_be_extracted` (يحتاج قلع)
/// * a check mark (✓), alone or inside a circle -> `healthy` (سليم)
///
/// Works on raw pixel points so angles are not distorted by the tooth's tall
/// aspect ratio. Pure Dart so it can be unit tested.
class ToothGestureRecognizer {
  /// Strokes shorter than this (in logical pixels) count as a tap, not a drawing.
  static const double minStrokeLength = 14;

  /// Returns the status key for [strokes], or null when nothing was recognised
  /// (or the input was just a tap).
  static String? recognize(List<List<Offset>> strokes) {
    final real = strokes.where((s) => s.length >= 2 && _length(s) >= minStrokeLength).toList();
    if (real.isEmpty) return null;

    // A circle followed by more strokes: the circle only selects the teeth and
    // the marks drawn over it decide the status (circle + X = extracted,
    // circle + one slanted line = needs extraction, ...).
    if (real.length > 1 && isClosedLoop(real.first)) {
      final rest = recognize(real.sublist(1));
      if (rest != null) return rest;
    }

    if (real.length == 1) return _single(real.first);

    if (real.length == 2) {
      final a = _features(real[0]);
      final b = _features(real[1]);
      if (a.isLine && b.isLine) {
        // X: two diagonal-ish lines with opposite slopes that cross.
        final oppositeSlopes = a.slopeSign != 0 && b.slopeSign != 0 && a.slopeSign != b.slopeSign;
        final bothSlanted = a.angle > 15 && a.angle < 80 && b.angle > 15 && b.angle < 80;
        if (oppositeSlopes && bothSlanted && (_segmentsCross(real[0], real[1]) || _boxesOverlap(a, b))) {
          return 'missing';
        }
        // Two vertical lines = two canals filled.
        if (a.angle >= 60 && b.angle >= 60) return 'root_canal';
        // Two horizontal lines = filling.
        if (a.angle <= 30 && b.angle <= 30) return 'filled';
      }
      if (a.isScribble || b.isScribble) return 'decayed';
      return null;
    }

    // Three or more strokes: hatching / scribbling over the crown.
    final scribbles = real.where((s) => !_features(s).isLine || _features(s).isScribble).length;
    if (scribbles >= 1 || real.length >= 3) return 'decayed';
    return null;
  }

  /// True when [stroke] is a circle / closed loop (used to select several teeth).
  static bool isClosedLoop(List<Offset> stroke) =>
      stroke.length >= 2 && _length(stroke) >= minStrokeLength && _features(stroke).isClosedLoop;

  static String? _single(List<Offset> s) {
    if (isCheckMark(s)) return 'healthy';
    final f = _features(s);
    if (f.isScribble) return 'decayed';
    if (f.isClosedLoop) return 'crowned';
    if (f.isLine) {
      if (f.angle >= 60) return 'root_canal';
      if (f.angle <= 30) return 'filled';
      return 'to_be_extracted';
    }
    return null;
  }

  /// A check mark: goes down to a low point, then up again with a longer arm
  /// (drawn left-to-right or right-to-left).
  static bool isCheckMark(List<Offset> raw) {
    if (raw.length < 3 || _length(raw) < minStrokeLength * 2) return false;
    final pts = _resample(raw, 24);
    var k = 0;
    for (var i = 1; i < pts.length; i++) {
      if (pts[i].dy > pts[k].dy) k = i;
    }
    if (k < 2 || k > pts.length - 3) return false;
    final a = pts.first, v = pts[k], b = pts.last;
    final arm1 = v - a;
    final arm2 = b - v;
    if (arm1.dy <= 0 || arm2.dy >= 0) return false; // down, then up
    if (arm1.dx.sign == 0 || arm1.dx.sign != arm2.dx.sign) return false; // keeps moving the same way sideways
    if (arm2.distance < arm1.distance * 0.9) return false; // second arm is the long one
    if (arm2.dy.abs() < arm1.dy.abs() * 0.8) return false;
    // both arms roughly straight
    double armLen(int from, int to) => _length(pts.sublist(from, to + 1));
    if (armLen(0, k) > arm1.distance * 1.35 || armLen(k, pts.length - 1) > arm2.distance * 1.35) return false;
    final xRev = _reversals(pts.map((p) => p.dx).toList(), 4);
    return xRev == 0;
  }

  static _StrokeFeatures _features(List<Offset> raw) {
    final pts = _resample(raw, 32);
    final len = _length(raw);
    final chord = (raw.last - raw.first).distance;
    double minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
    for (final p in raw) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    final w = maxX - minX;
    final h = maxY - minY;
    final dx = raw.last.dx - raw.first.dx;
    final dy = raw.last.dy - raw.first.dy;
    final angle = math.atan2(dy.abs(), dx.abs()) * 180 / math.pi; // 0 = horizontal, 90 = vertical
    // Screen y grows downward: "/" has dx and dy of opposite signs.
    final slopeSign = (dx == 0 || dy == 0) ? 0 : ((dx > 0) == (dy > 0) ? 1 : -1);

    final revX = _reversals(pts.map((p) => p.dx).toList(), math.max(3.0, w * 0.12));
    final revY = _reversals(pts.map((p) => p.dy).toList(), math.max(3.0, h * 0.12));

    final straightness = len == 0 ? 0.0 : chord / len;
    final isLine = straightness >= 0.82;
    final isScribble = !isLine && math.max(revX, revY) >= 3 && len > 2.6 * math.max(w, h);
    final minSide = math.min(w, h);
    final maxSide = math.max(w, h);
    final isClosedLoop =
        !isScribble && chord <= 0.3 * len && maxSide > 0 && minSide / maxSide >= 0.3 && len >= 2.2 * maxSide;

    return _StrokeFeatures(
      angle: angle,
      slopeSign: slopeSign,
      isLine: isLine,
      isScribble: isScribble,
      isClosedLoop: isClosedLoop,
      box: Rect.fromLTRB(minX, minY, maxX, maxY),
    );
  }

  /// Counts direction changes along one axis, ignoring jitter below [minMove].
  static int _reversals(List<double> values, double minMove) {
    int count = 0;
    int dir = 0;
    double anchor = values.first;
    for (final v in values.skip(1)) {
      final d = v - anchor;
      if (d.abs() < minMove) continue;
      final nd = d > 0 ? 1 : -1;
      if (dir != 0 && nd != dir) count++;
      dir = nd;
      anchor = v;
    }
    return count;
  }

  static double _length(List<Offset> s) {
    double l = 0;
    for (var i = 1; i < s.length; i++) {
      l += (s[i] - s[i - 1]).distance;
    }
    return l;
  }

  static List<Offset> _resample(List<Offset> s, int n) {
    final total = _length(s);
    if (total == 0 || s.length < 2) return List.of(s);
    final step = total / (n - 1);
    final out = <Offset>[s.first];
    double acc = 0;
    var prev = s.first;
    for (var i = 1; i < s.length; i++) {
      var cur = s[i];
      var d = (cur - prev).distance;
      while (acc + d >= step && d > 0) {
        final t = (step - acc) / d;
        final q = Offset(prev.dx + (cur.dx - prev.dx) * t, prev.dy + (cur.dy - prev.dy) * t);
        out.add(q);
        prev = q;
        d = (cur - prev).distance;
        acc = 0;
      }
      acc += d;
      prev = cur;
    }
    if (out.length < n) out.add(s.last);
    return out;
  }

  static bool _segmentsCross(List<Offset> a, List<Offset> b) {
    final p1 = a.first, p2 = a.last, p3 = b.first, p4 = b.last;
    double cross(Offset o, Offset x, Offset y) => (x.dx - o.dx) * (y.dy - o.dy) - (x.dy - o.dy) * (y.dx - o.dx);
    final d1 = cross(p3, p4, p1);
    final d2 = cross(p3, p4, p2);
    final d3 = cross(p1, p2, p3);
    final d4 = cross(p1, p2, p4);
    return ((d1 > 0) != (d2 > 0)) && ((d3 > 0) != (d4 > 0));
  }

  static bool _boxesOverlap(_StrokeFeatures a, _StrokeFeatures b) {
    final i = a.box.intersect(b.box);
    if (i.width <= 0 || i.height <= 0) return false;
    final smaller = math.min(a.box.width * a.box.height, b.box.width * b.box.height);
    return smaller > 0 && (i.width * i.height) / smaller > 0.4;
  }
}

class _StrokeFeatures {
  final double angle;
  final int slopeSign;
  final bool isLine;
  final bool isScribble;
  final bool isClosedLoop;
  final Rect box;
  const _StrokeFeatures({
    required this.angle,
    required this.slopeSign,
    required this.isLine,
    required this.isScribble,
    required this.isClosedLoop,
    required this.box,
  });
}
