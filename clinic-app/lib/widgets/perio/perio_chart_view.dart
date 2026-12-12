import 'package:flutter/material.dart';

import '../../models/perio_exam.dart';
import '../dental_chart/realistic_tooth_painter.dart';

/// What the doctor is entering on the periodontal chart.
enum PerioMode { probing, bleeding, margin, furcation, mucogingival, suppuration, mobility, attachment, plaque }

/// The rows of numbers under (or over) each tooth.
enum PerioRow { probing, margin, attachment, marks, furcation, mucogingival, mobility }

PerioRow perioRowOf(PerioMode mode) {
  switch (mode) {
    case PerioMode.probing:
      return PerioRow.probing;
    case PerioMode.margin:
      return PerioRow.margin;
    case PerioMode.attachment:
      return PerioRow.attachment;
    case PerioMode.bleeding:
    case PerioMode.suppuration:
    case PerioMode.plaque:
      return PerioRow.marks;
    case PerioMode.furcation:
      return PerioRow.furcation;
    case PerioMode.mucogingival:
      return PerioRow.mucogingival;
    case PerioMode.mobility:
      return PerioRow.mobility;
  }
}

/// One place on the chart: a tooth, a side (B or L) and a point (D, C or M).
@immutable
class PerioCursor {
  final int tooth;
  final String side;
  final String point;
  const PerioCursor(this.tooth, this.side, this.point);

  String get site => '$side$point';

  @override
  bool operator ==(Object other) =>
      other is PerioCursor && other.tooth == tooth && other.side == side && other.point == point;

  @override
  int get hashCode => Object.hash(tooth, side, point);
}

const Color kPerioMargin = Color(0xFFD64545);
const Color kPerioPocket = Color(0xFF2F6FDB);
const Color kPerioMgj = Color(0xFF16A34A);
const Color kPerioPus = Color(0xFFE0A100);
const Color kPerioPlaque = Color(0xFF7C3AED);

/// The periodontal chart: the upper arch seen from the cheek and from the palate, and the lower
/// arch seen from the tongue and from the cheek, each tooth drawn with the same realistic tooth
/// as the main dental chart, the gum line and pocket depth drawn on it, and the numbers in rows
/// beside it. Always laid out from the dentist's view (patient's right on the left).
class PerioChartView extends StatelessWidget {
  final PerioExam exam;

  /// Main dental chart statuses (tooth id -> status), to draw missing teeth and implants.
  final Map<String, String> dentalChart;
  final PerioMode mode;
  final PerioCursor? cursor;

  /// The exam to compare with: its pocket line is drawn dashed and depth changes are colored.
  final PerioExam? compareWith;
  final PerioComparison? comparison;
  final bool isArabic;
  final void Function(PerioCursor cursor, PerioRow row)? onCellTap;
  final void Function(int tooth, String side)? onToothTap;
  final void Function(int tooth)? onToothLongPress;

  const PerioChartView({
    super.key,
    required this.exam,
    required this.dentalChart,
    required this.mode,
    this.cursor,
    this.compareWith,
    this.comparison,
    this.isArabic = true,
    this.onCellTap,
    this.onToothTap,
    this.onToothLongPress,
    this.showUpper = true,
    this.showLower = true,
  });

  /// Which jaws are drawn (full screen can show one jaw at a time).
  final bool showUpper;
  final bool showLower;

  static const double cellHeight = 15;
  static const double labelWidth = 74;
  static const double toothHeightFactor = 0.78;

  String _t(String ar, String en) => isArabic ? ar : en;

  bool isMissing(int tooth) => exam.tooth(tooth).missing || dentalChart['$tooth'] == 'missing';

  List<PerioRow> _rows(String side) => [
    PerioRow.probing,
    PerioRow.margin,
    PerioRow.attachment,
    PerioRow.marks,
    PerioRow.furcation,
    PerioRow.mucogingival,
    if (side == 'B') PerioRow.mobility,
  ];

  String _rowLabel(PerioRow row) {
    switch (row) {
      case PerioRow.probing:
        return _t('عمق الجيب', 'Probing');
      case PerioRow.margin:
        return _t('حافة اللثة', 'Gum margin');
      case PerioRow.attachment:
        return _t('الارتباط', 'CAL');
      case PerioRow.marks:
        return _t('نزف/قيح/لويحة', 'BOP/Pus/Plq');
      case PerioRow.furcation:
        return _t('الانشعاب', 'Furcation');
      case PerioRow.mucogingival:
        return _t('الملتقى المخاطي', 'MGJ');
      case PerioRow.mobility:
        return _t('الحركة', 'Mobility');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? const [Color(0xFF1F2A33), Color(0xFF26323C), Color(0xFF1F2A33)]
                : const [Color(0xFFEFF6FB), Color(0xFFFFFFFF), Color(0xFFEFF6FB)],
          ),
          border: Border.all(color: const Color(0xFFDCE8F1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sideLabels(context),
            if (showUpper) ...[
              _archSide(context, upper: true, side: 'B'),
              const SizedBox(height: 6),
              _archSide(context, upper: true, side: 'L'),
            ],
            if (showUpper && showLower) _jawDivider(context),
            if (showLower) ...[
              _archSide(context, upper: false, side: 'L'),
              const SizedBox(height: 6),
              _archSide(context, upper: false, side: 'B'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sideLabels(BuildContext context) {
    final style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.blueGrey.shade400);
    return Padding(
      padding: const EdgeInsets.only(left: labelWidth, bottom: 2),
      child: SizedBox(
        width: _archWidth(),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_t('يمين المريض', "Patient's right"), style: style),
            Text(_t('يسار المريض', "Patient's left"), style: style),
          ],
        ),
      ),
    );
  }

  Widget _jawDivider(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(width: labelWidth),
          Container(width: _archWidth(), height: 1.2, color: Colors.blueGrey.withOpacity(0.25)),
        ],
      ),
    );
  }

  static double _toothWidth(int tooth) => toothBoxSize(tooth % 10, isPrimary: false).width;

  double _archWidth() {
    var w = 8.0; // midline gap
    for (final t in PerioSites.upperTeeth) {
      w += _toothWidth(t);
    }
    return w;
  }

  String _sideName(bool upper, String side) {
    if (side == 'B') return _t('الجهة الخدية', 'Buccal');
    return upper ? _t('الجهة الحنكية', 'Palatal') : _t('الجهة اللسانية', 'Lingual');
  }

  Widget _archSide(BuildContext context, {required bool upper, required String side}) {
    final teeth = upper ? PerioSites.upperTeeth : PerioSites.lowerTeeth;
    final rows = _rows(side);
    // The numbers sit on the outer side of each pair: above the upper buccal view and below the
    // lower buccal view, between the two views of each jaw for the palatal and lingual ones.
    final stripOnTop = upper == (side == 'B');
    final toothSize = (int t) => Size(_toothWidth(t), toothBoxSize(t % 10, isPrimary: false).height * toothHeightFactor);
    final toothH = toothSize(11).height;

    final labelColumn = SizedBox(
      width: labelWidth,
      child: Column(
        children: [
          if (!stripOnTop) _toothAreaLabel(context, upper, side, toothH),
          for (final r in rows)
            Container(
              height: cellHeight,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 4),
              color: perioRowOf(mode) == r ? kPerioPocket.withOpacity(0.10) : null,
              child: Text(
                _rowLabel(r),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: perioRowOf(mode) == r ? FontWeight.w800 : FontWeight.w600,
                  color: Colors.blueGrey.shade600,
                ),
              ),
            ),
          if (stripOnTop) _toothAreaLabel(context, upper, side, toothH),
        ],
      ),
    );

    final columns = <Widget>[];
    for (var i = 0; i < teeth.length; i++) {
      if (i == 8) {
        columns.add(SizedBox(
          width: 8,
          height: toothH + rows.length * cellHeight,
          child: Center(child: Container(width: 1.4, color: Colors.blueGrey.withOpacity(0.35))),
        ));
      }
      final t = teeth[i];
      columns.add(_toothColumn(context, t, upper, side, rows, stripOnTop, toothSize(t)));
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [labelColumn, ...columns],
    );
  }

  Widget _toothAreaLabel(BuildContext context, bool upper, String side, double height) {
    return SizedBox(
      height: height,
      child: Center(
        child: Text(
          _sideName(upper, side),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.teal.shade700),
        ),
      ),
    );
  }

  Widget _toothColumn(
    BuildContext context,
    int tooth,
    bool upper,
    String side,
    List<PerioRow> rows,
    bool stripOnTop,
    Size size,
  ) {
    final missing = isMissing(tooth);
    final data = exam.tooth(tooth);
    final status = missing ? 'missing' : (dentalChart['$tooth'] ?? 'healthy');
    final mirror = PerioSites.isMirrored(tooth);
    final selectedTooth = cursor != null && cursor!.tooth == tooth && cursor!.side == side;

    final drawing = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToothTap == null ? null : () => onToothTap!(tooth, side),
      onLongPress: onToothLongPress == null ? null : () => onToothLongPress!(tooth),
      child: Container(
        decoration: selectedTooth
            ? BoxDecoration(
                color: kPerioPocket.withOpacity(0.07),
                borderRadius: BorderRadius.circular(8),
              )
            : null,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: RealisticToothPainter(
                    position: tooth % 10,
                    isUpper: upper,
                    isPrimary: false,
                    mirror: mirror,
                    status: status,
                  ),
                ),
              ),
              if (!missing)
                Positioned.fill(
                  child: CustomPaint(
                    painter: PerioToothOverlayPainter(
                      tooth: tooth,
                      side: side,
                      upper: upper,
                      data: data,
                      previous: compareWith?.tooth(tooth),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: upper ? null : 1,
                bottom: upper ? 1 : null,
                child: Text(
                  '$tooth',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: missing ? Colors.grey : Colors.blueGrey.shade700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final strip = Column(
      mainAxisSize: MainAxisSize.min,
      children: [for (final r in rows) _stripRow(context, tooth, side, r, size.width, missing, data)],
    );

    return SizedBox(
      width: size.width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: stripOnTop ? [strip, drawing] : [drawing, strip],
      ),
    );
  }

  Widget _stripRow(BuildContext context, int tooth, String side, PerioRow row, double width, bool missing, PerioTooth data) {
    final active = perioRowOf(mode) == row;
    final rowBg = active ? kPerioPocket.withOpacity(0.10) : null;
    if (missing) {
      return Container(height: cellHeight, width: width, color: rowBg);
    }

    switch (row) {
      case PerioRow.probing:
      case PerioRow.margin:
      case PerioRow.attachment:
      case PerioRow.marks:
        final points = PerioSites.pointsLeftToRight(tooth);
        return Container(
          color: rowBg,
          child: Row(
            children: [
              for (final p in points)
                _siteCell(context, PerioCursor(tooth, side, p), row, width / 3, data),
            ],
          ),
        );
      case PerioRow.furcation:
        final entrances = PerioSites.furcationsOnSide(tooth, side);
        if (entrances.isEmpty) return Container(height: cellHeight, width: width, color: rowBg);
        final text = entrances.map((e) => _roman(data.furcation[e] ?? 0)).join(' ');
        return _wholeCell(
          context,
          width: width,
          text: text,
          color: (data.furcation.values.any((g) => g > 0)) ? kPerioMargin : null,
          active: active,
          selected: cursor?.tooth == tooth && cursor?.side == side && mode == PerioMode.furcation,
          onTap: () => onCellTap?.call(PerioCursor(tooth, side, 'C'), row),
        );
      case PerioRow.mucogingival:
        final v = data.mucogingival[side];
        return _wholeCell(
          context,
          width: width,
          text: v == null ? '' : '$v',
          color: v != null && v <= 1 ? kPerioMargin : kPerioMgj,
          active: active,
          selected: cursor?.tooth == tooth && cursor?.side == side && mode == PerioMode.mucogingival,
          onTap: () => onCellTap?.call(PerioCursor(tooth, side, 'C'), row),
        );
      case PerioRow.mobility:
        return _wholeCell(
          context,
          width: width,
          text: data.mobility == 0 ? '' : _roman(data.mobility),
          color: data.mobility > 0 ? kPerioMargin : null,
          active: active,
          selected: cursor?.tooth == tooth && mode == PerioMode.mobility,
          onTap: () => onCellTap?.call(PerioCursor(tooth, 'B', 'C'), row),
        );
    }
  }

  static String _roman(int g) => const ['', 'I', 'II', 'III'][g < 0 ? 0 : (g > 3 ? 3 : g)];

  Widget _wholeCell(
    BuildContext context, {
    required double width,
    required String text,
    Color? color,
    required bool active,
    required bool selected,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onCellTap == null ? null : onTap,
      child: Container(
        width: width,
        height: cellHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? kPerioPocket.withOpacity(0.10) : null,
          border: selected
              ? Border.all(color: kPerioPocket, width: 1.6)
              : Border(right: BorderSide(color: Colors.blueGrey.withOpacity(0.12))),
        ),
        child: Text(text, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color ?? Colors.blueGrey.shade700)),
      ),
    );
  }

  Widget _siteCell(BuildContext context, PerioCursor c, PerioRow row, double width, PerioTooth data) {
    final selected = cursor == c && perioRowOf(mode) == row;
    String text = '';
    Color color = Colors.blueGrey.shade800;
    Color? bg;
    Widget? child;

    switch (row) {
      case PerioRow.probing: {
        final v = data.probing[c.site];
        if (v != null) {
          text = '$v';
          if (v >= 6) {
            color = kPerioMargin;
          } else if (v >= 4) {
            color = const Color(0xFFE08A1E);
          }
          final d = comparison?.probingChange[c.tooth]?[c.site];
          if (d != null && d != 0) {
            bg = d < 0 ? kPerioMgj.withOpacity(0.22) : kPerioMargin.withOpacity(0.22);
          }
        }
        break;
      }
      case PerioRow.margin: {
        final v = data.margin[c.site];
        if (v != null) {
          text = '$v';
          if (v > 0) color = kPerioMargin;
        }
        break;
      }
      case PerioRow.attachment: {
        final v = data.attachmentLevel(c.site);
        if (v != null) {
          text = '$v';
          color = v >= 5 ? kPerioMargin : (v >= 3 ? const Color(0xFFE08A1E) : Colors.blueGrey.shade700);
        }
        break;
      }
      case PerioRow.marks: {
        final dots = <Color>[
          if (data.bleeding.contains(c.site)) kPerioMargin,
          if (data.suppuration.contains(c.site)) kPerioPus,
          if (data.plaque.contains(c.site)) kPerioPlaque,
        ];
        child = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final d in dots)
              Container(
                width: 4.5,
                height: 4.5,
                margin: const EdgeInsets.symmetric(horizontal: 0.4),
                decoration: BoxDecoration(color: d, shape: BoxShape.circle),
              ),
          ],
        );
        break;
      }
      default:
        break;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onCellTap == null ? null : () => onCellTap!(c, row),
      child: Container(
        key: ValueKey('perio-cell-${c.tooth}-${c.site}-${row.name}'),
        width: width,
        height: cellHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          border: selected
              ? Border.all(color: kPerioPocket, width: 1.6)
              : Border(right: BorderSide(color: Colors.blueGrey.withOpacity(0.10))),
        ),
        child: child ??
            Text(
              text,
              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color),
            ),
      ),
    );
  }
}

/// Draws the gum margin (red), the bottom of the pocket (blue, with the pocket shaded), the
/// mucogingival junction (green), bleeding, pus and plaque dots and furcation marks on one tooth.
class PerioToothOverlayPainter extends CustomPainter {
  final int tooth;
  final String side;
  final bool upper;
  final PerioTooth data;

  /// The same tooth in the exam being compared with: its pocket line is drawn dashed in grey.
  final PerioTooth? previous;

  PerioToothOverlayPainter({
    required this.tooth,
    required this.side,
    required this.upper,
    required this.data,
    this.previous,
  });

  /// Pixels per millimetre, from the tooth's drawn height (a real crown + root is ~22-25 mm).
  static double mmScale(Size size) => size.height * 0.043;

  @override
  void paint(Canvas canvas, Size size) {
    final pos = tooth % 10;
    final cejY = RealisticToothPainter.zones(size, pos, upper, false).cejY;
    final scale = mmScale(size);
    final dir = upper ? -1.0 : 1.0; // towards the root
    final points = PerioSites.pointsLeftToRight(tooth);
    final xs = [size.width * 0.18, size.width * 0.5, size.width * 0.82];

    double clampY(double y) => y < 1.0 ? 1.0 : (y > size.height - 1.0 ? size.height - 1.0 : y);
    double marginY(PerioTooth t, String site) => clampY(cejY + dir * (t.margin[site] ?? 0) * scale);
    double pocketY(PerioTooth t, String site) =>
        clampY(marginY(t, site) + dir * (t.probing[site] ?? 0) * scale);

    final measured = <int>[];
    for (var i = 0; i < 3; i++) {
      final site = '$side${points[i]}';
      if (data.probing.containsKey(site) || data.margin.containsKey(site)) measured.add(i);
    }

    if (measured.isNotEmpty) {
      final marginPath = Path();
      final pocketPath = Path();
      final fill = Path();
      for (var k = 0; k < measured.length; k++) {
        final i = measured[k];
        final site = '$side${points[i]}';
        final mx = xs[i];
        final my = marginY(data, site);
        final py = pocketY(data, site);
        if (k == 0) {
          marginPath.moveTo(mx, my);
          pocketPath.moveTo(mx, py);
        } else {
          marginPath.lineTo(mx, my);
          pocketPath.lineTo(mx, py);
        }
      }
      // Shaded pocket between the two lines.
      for (var k = 0; k < measured.length; k++) {
        final i = measured[k];
        final y = marginY(data, '$side${points[i]}');
        if (k == 0) {
          fill.moveTo(xs[i], y);
        } else {
          fill.lineTo(xs[i], y);
        }
      }
      for (var k = measured.length - 1; k >= 0; k--) {
        final i = measured[k];
        fill.lineTo(xs[i], pocketY(data, '$side${points[i]}'));
      }
      fill.close();
      canvas.drawPath(fill, Paint()..color = kPerioPocket.withOpacity(0.18));
      canvas.drawPath(
        marginPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..color = kPerioMargin,
      );
      canvas.drawPath(
        pocketPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..color = kPerioPocket,
      );
      for (final i in measured) {
        final site = '$side${points[i]}';
        canvas.drawCircle(Offset(xs[i], marginY(data, site)), 1.8, Paint()..color = kPerioMargin);
        if (data.probing.containsKey(site)) {
          canvas.drawCircle(Offset(xs[i], pocketY(data, site)), 1.8, Paint()..color = kPerioPocket);
        }
      }
    }

    // The earlier exam's pocket bottom, dashed grey, for comparison.
    final prev = previous;
    if (prev != null) {
      final pts = <Offset>[];
      for (var i = 0; i < 3; i++) {
        final site = '$side${points[i]}';
        if (prev.probing.containsKey(site)) pts.add(Offset(xs[i], pocketY(prev, site)));
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.blueGrey.withOpacity(0.75);
      for (var k = 0; k + 1 < pts.length; k++) {
        _dashedLine(canvas, pts[k], pts[k + 1], paint);
      }
      for (final p in pts) {
        canvas.drawCircle(p, 1.4, Paint()..color = Colors.blueGrey);
      }
    }

    // Mucogingival junction, measured from the gum margin at the middle of the tooth.
    final mgj = data.mucogingival[side];
    if (mgj != null) {
      final y = clampY(marginY(data, '${side}C') + dir * mgj * scale);
      _dashedLine(
        canvas,
        Offset(size.width * 0.08, y),
        Offset(size.width * 0.92, y),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = kPerioMgj,
      );
    }

    // Bleeding / pus / plaque dots just over the gum on the crown side.
    for (var i = 0; i < 3; i++) {
      final site = '$side${points[i]}';
      var y = cejY - dir * 5;
      for (final entry in [
        (data.bleeding.contains(site), kPerioMargin),
        (data.suppuration.contains(site), kPerioPus),
        (data.plaque.contains(site), kPerioPlaque),
      ]) {
        if (!entry.$1) continue;
        canvas.drawCircle(Offset(xs[i], clampY(y)), 2.6, Paint()..color = entry.$2);
        canvas.drawCircle(
          Offset(xs[i], clampY(y)),
          2.6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6
            ..color = Colors.white,
        );
        y -= dir * 6;
      }
    }

    // Furcation marks, a little past the gum line towards the root: an outlined triangle for
    // grade I, half filled for II, filled for III.
    for (final e in PerioSites.furcationsOnSide(tooth, side)) {
      final g = data.furcation[e] ?? 0;
      if (g <= 0) continue;
      double x;
      if (e == 'B' || e == 'L') {
        x = size.width * 0.5;
      } else {
        final idx = points.indexOf(e);
        x = idx == 0 ? size.width * 0.3 : size.width * 0.7;
      }
      final y = clampY(cejY + dir * scale * 4.5);
      final h = 7.0;
      final tri = Path()
        ..moveTo(x, y - dir * h / 2)
        ..lineTo(x - h / 2, y + dir * h / 2)
        ..lineTo(x + h / 2, y + dir * h / 2)
        ..close();
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = kPerioMargin;
      if (g >= 3) {
        canvas.drawPath(tri, Paint()..color = kPerioMargin);
      } else if (g == 2) {
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x - h, y - h, x, y + h));
        canvas.drawPath(tri, Paint()..color = kPerioMargin);
        canvas.restore();
      }
      canvas.drawPath(tri, stroke);
    }
  }

  static void _dashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 3.0;
    const gap = 2.5;
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final end = d + dash > total ? total : d + dash;
      canvas.drawLine(a + dir * d, a + dir * end, paint);
      d += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant PerioToothOverlayPainter old) =>
      old.data != data || old.previous != previous || old.side != side || old.tooth != tooth;
}
