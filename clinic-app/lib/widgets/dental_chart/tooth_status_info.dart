import 'package:flutter/material.dart';

/// Arabic labels, colours and icons for the tooth statuses stored in
/// `Patient.dentalChart` (the stored keys stay English so old records and the
/// server keep working).
class ToothStatusInfo {
  final String key;
  final String label;
  final Color color;
  final IconData icon;

  const ToothStatusInfo(this.key, this.label, this.color, this.icon);

  static const List<ToothStatusInfo> all = [
    ToothStatusInfo('healthy', 'سليم', Color(0xFF2E9D6A), Icons.check_circle_outline),
    ToothStatusInfo('decayed', 'تسوس', Color(0xFFD64545), Icons.coronavirus_outlined),
    ToothStatusInfo('filled', 'حشوة', Color(0xFF2F6FDB), Icons.format_paint_outlined),
    ToothStatusInfo('root_canal', 'حشوة جذر', Color(0xFFE0722F), Icons.vertical_align_center),
    ToothStatusInfo('crowned', 'تاج', Color(0xFFC08A12), Icons.workspace_premium_outlined),
    ToothStatusInfo('bridge', 'جسر', Color(0xFFB0651B), Icons.linear_scale),
    ToothStatusInfo('implant', 'زرعة', Color(0xFF0F8C8C), Icons.hardware_outlined),
    ToothStatusInfo('to_be_extracted', 'يحتاج قلع', Color(0xFFE53935), Icons.content_cut),
    ToothStatusInfo('missing', 'مقلوع', Color(0xFF7D8790), Icons.remove_circle_outline),
    ToothStatusInfo('non_vital', 'عصب ميت', Color(0xFF7A6A5C), Icons.heart_broken_outlined),
  ];

  static ToothStatusInfo of(String status) => all.firstWhere((s) => s.key == status, orElse: () => all.first);

  /// Arabic name of a tooth from its FDI number, e.g. 16 -> "الرحى الأولى · علوي يمين".
  static String toothName(String toothId) {
    final id = int.tryParse(toothId) ?? 0;
    final quadrant = id ~/ 10;
    final pos = id % 10;
    final primary = quadrant >= 5;
    final q = primary ? quadrant - 4 : quadrant;
    const permanentNames = {
      1: 'القاطع المركزي',
      2: 'القاطع الجانبي',
      3: 'الناب',
      4: 'الضاحك الأول',
      5: 'الضاحك الثاني',
      6: 'الرحى الأولى',
      7: 'الرحى الثانية',
      8: 'ضرس العقل',
    };
    const primaryNames = {
      1: 'القاطع المركزي اللبني',
      2: 'القاطع الجانبي اللبني',
      3: 'الناب اللبني',
      4: 'الرحى اللبنية الأولى',
      5: 'الرحى اللبنية الثانية',
    };
    final name = (primary ? primaryNames[pos] : permanentNames[pos]) ?? 'سن';
    final side = switch (q) {
      1 => 'علوي يمين',
      2 => 'علوي يسار',
      3 => 'سفلي يسار',
      4 => 'سفلي يمين',
      _ => '',
    };
    return side.isEmpty ? name : '$name · $side';
  }
}

/// The drawing gestures the chart understands, shown in the help card and in the
/// tooth sheet. Each maps a hand-drawn shape to a status.
class ToothGestureHint {
  final String glyph; // x, vertical, horizontal, circle, zigzag, diagonal (drawn by GestureGlyphPainter)
  final String shape;
  final String status;
  const ToothGestureHint(this.glyph, this.shape, this.status);

  static const List<ToothGestureHint> all = [
    ToothGestureHint('x', 'علامة X', 'missing'),
    ToothGestureHint('vertical', 'خط طولي على الجذر', 'root_canal'),
    ToothGestureHint('circle', 'دائرة حول عدة أسنان', 'bridge'),
    ToothGestureHint('circle_x', 'دائرة ثم X فوقها', 'missing'),
    ToothGestureHint('circle_slash', 'دائرة ثم خط مائل', 'to_be_extracted'),
    ToothGestureHint('circle_check', 'دائرة ثم علامة صح', 'healthy'),
    ToothGestureHint('horizontal', 'خط عرضي على التاج', 'filled'),
    ToothGestureHint('circle', 'دائرة حول سن واحد', 'crowned'),
    ToothGestureHint('zigzag', 'خربشة', 'decayed'),
    ToothGestureHint('diagonal', 'خط مائل واحد', 'to_be_extracted'),
  ];
}

/// Draws the little shape icon of a [ToothGestureHint] (fonts may lack the
/// symbols, and the web build has no font fallback offline).
class GestureGlyphPainter extends CustomPainter {
  final String glyph;
  final Color color;
  GestureGlyphPainter(this.glyph, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width, h = size.height;
    switch (glyph) {
      case 'x':
        canvas.drawLine(Offset(w * .2, h * .2), Offset(w * .8, h * .8), p);
        canvas.drawLine(Offset(w * .8, h * .2), Offset(w * .2, h * .8), p);
        break;
      case 'vertical':
        canvas.drawLine(Offset(w * .5, h * .12), Offset(w * .5, h * .88), p);
        break;
      case 'horizontal':
        canvas.drawLine(Offset(w * .12, h * .5), Offset(w * .88, h * .5), p);
        break;
      case 'circle':
        canvas.drawCircle(Offset(w / 2, h / 2), w * .36, p);
        break;
      case 'circle_x':
        canvas.drawCircle(Offset(w / 2, h / 2), w * .42, p..strokeWidth = 1.8);
        canvas.drawLine(Offset(w * .3, h * .3), Offset(w * .7, h * .7), p..strokeWidth = 2.4);
        canvas.drawLine(Offset(w * .7, h * .3), Offset(w * .3, h * .7), p);
        break;
      case 'circle_check':
        canvas.drawCircle(Offset(w / 2, h / 2), w * .42, p..strokeWidth = 1.8);
        canvas.drawPath(
          Path()
            ..moveTo(w * .30, h * .52)
            ..lineTo(w * .45, h * .68)
            ..lineTo(w * .72, h * .34),
          p..strokeWidth = 2.4,
        );
        break;
      case 'circle_slash':
        canvas.drawCircle(Offset(w / 2, h / 2), w * .42, p..strokeWidth = 1.8);
        canvas.drawLine(Offset(w * .28, h * .72), Offset(w * .72, h * .28), p..strokeWidth = 2.4);
        break;
      case 'zigzag':
        final path = Path()..moveTo(w * .1, h * .7);
        for (var i = 1; i <= 5; i++) {
          path.lineTo(w * (.1 + i * .16), i.isOdd ? h * .3 : h * .7);
        }
        canvas.drawPath(path, p);
        break;
      default:
        canvas.drawLine(Offset(w * .2, h * .82), Offset(w * .8, h * .18), p);
    }
  }

  @override
  bool shouldRepaint(covariant GestureGlyphPainter old) => old.glyph != glyph || old.color != color;
}
