import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared pieces for showing a chart alone on the screen (full screen) on
/// small devices: a page with the status and navigation bars hidden, a slim
/// rail of buttons beside the chart that never covers the teeth, and an
/// optional panel for the chart's tools.

/// Phones and tablets can be turned; on Windows/web the window just fills.
bool get chartFocusCanRotate =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

const _landscape = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];
const _portrait = [DeviceOrientation.portraitUp];

Future<void> _setOrientations(List<DeviceOrientation> orientations) async {
  try {
    await SystemChrome.setPreferredOrientations(orientations);
  } on PlatformException {
    // ignore
  } on MissingPluginException {
    // ignore
  }
}

Future<void> _setSystemUi(SystemUiMode mode) async {
  try {
    await SystemChrome.setEnabledSystemUIMode(mode);
  } on PlatformException {
    // ignore
  } on MissingPluginException {
    // ignore
  }
}

/// Opens [builder] on a full-screen page. A phone turns to landscape so the
/// whole arch fits; leaving gives rotation and the system bars back to the
/// device. The page rebuilds whenever [listenable] changes, so it can show the
/// state of the tab that opened it.
Future<void> openChartFocus(
  BuildContext context, {
  required Listenable listenable,
  required WidgetBuilder builder,
}) async {
  final phone = chartFocusCanRotate && MediaQuery.sizeOf(context).shortestSide < 600;
  try {
    unawaited(_setSystemUi(SystemUiMode.immersiveSticky));
    if (phone) unawaited(_setOrientations(_landscape));
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, __, ___) => Scaffold(
          body: SafeArea(child: ListenableBuilder(listenable: listenable, builder: (ctx, _) => builder(ctx))),
        ),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      ),
    );
  } finally {
    if (chartFocusCanRotate) unawaited(_setOrientations(const []));
    unawaited(_setSystemUi(SystemUiMode.edgeToEdge));
  }
}

/// Turns a full-screen chart between landscape and portrait.
Future<void> rotateChartFocus(BuildContext context) =>
    _setOrientations(MediaQuery.orientationOf(context) == Orientation.landscape ? _portrait : _landscape);

/// One round button of a [ChartFocusRail].
class ChartRailButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final Color? color;

  const ChartRailButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? c : Colors.transparent,
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: onPressed,
          icon: Icon(icon, color: onPressed == null ? scheme.outline : (selected ? Colors.white : c)),
        ),
      ),
    );
  }
}

/// A thin divider between groups of rail buttons.
class ChartRailDivider extends StatelessWidget {
  const ChartRailDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 26,
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: 4),
        color: Theme.of(context).colorScheme.outlineVariant,
      );
}

/// A small text in the rail, such as the zoom percentage.
class ChartRailLabel extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;

  const ChartRailLabel(this.text, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: scheme.onSurface),
        ),
      ),
    );
  }
}

/// The column of buttons beside a full-screen chart. It scrolls when the
/// screen is short, and it sits beside the chart, so it never covers a tooth.
class ChartFocusRail extends StatelessWidget {
  final List<Widget> children;

  const ChartFocusRail({super.key, required this.children});

  static const double width = 56;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      margin: const EdgeInsets.all(6),
      decoration: ShapeDecoration(
        color: scheme.surface.withOpacity(0.96),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        shadows: const [BoxShadow(color: Color(0x1F000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

/// Lays out a full-screen chart: the rail at the side, the chart filling the
/// rest, and the optional tools panel beside the chart when the screen is
/// wide, or under it when the screen is tall.
class ChartFocusLayout extends StatelessWidget {
  final Widget rail;
  final Widget chart;
  final Widget? panel;

  const ChartFocusLayout({super.key, required this.rail, required this.chart, this.panel});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final p = panel;
        final wide = c.maxWidth > c.maxHeight;
        final chartArea = Expanded(child: ClipRect(child: chart));
        if (p == null) return Row(children: [rail, chartArea]);
        if (wide) {
          final w = (c.maxWidth * 0.36).clamp(240.0, 360.0);
          return Row(children: [rail, SizedBox(width: w, child: p), chartArea]);
        }
        return Row(
          children: [
            rail,
            Expanded(
              child: Column(
                children: [
                  chartArea,
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: c.maxHeight * 0.45),
                    child: p,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The zoom at which a chart of [natural] size fits in [area], within [min] and [max].
double chartFitZoom(Size natural, Size area, {double min = 0.3, double max = 2.0, double margin = 16}) {
  if (natural.width <= 0 || natural.height <= 0) return 1;
  final z = [
    (area.width - margin) / natural.width,
    (area.height - margin) / natural.height,
  ].reduce((a, b) => a < b ? a : b);
  return z.clamp(min, max).toDouble();
}
