import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../platform/browser_screen.dart';
import '../models/treatment_plan.dart';
import 'chart_focus.dart';
import 'dental_chart/realistic_tooth_painter.dart';
import 'dental_chart/tooth_gesture_recognizer.dart';
import 'dental_chart/tooth_status_info.dart';
import 'tooth_selection_chart.dart' show ToothDoctorBadge;

export 'dental_chart/tooth_status_info.dart';

/// Dental chart (FDI numbering) with anatomically shaped, glassy teeth.
///
/// Two ways to record a tooth's condition, so it is easy for everyone:
/// * tap a tooth -> a big sheet with the tooth and large Arabic buttons;
/// * draw on a tooth (X = extracted, line along the root = root canal, ...),
///   either on the chart in "draw" mode or on the big tooth in the sheet.
class DentalChartWidget extends StatefulWidget {
  final Map<String, String> dentalChart;
  final Map<String, List<String>> dentalSurfaces;
  final Map<String, Map<String, String>> surfaceStatuses;
  final Set<String> teethWithRadiographs;
  final List<String> primaryTeeth;
  final Map<String, String> toothDoctors;
  final List<TreatmentPlan> treatmentPlans;

  /// Opens the full tooth details (status, history, treatment plan).
  final Function(String, String) onToothTap;
  final Function(String, String) onSurfaceTap;
  final Function(String) onRadiographTap;

  /// Saves a new status for a tooth. When null (read-only users, reports) the
  /// chart can't be edited by drawing and a tap opens [onToothTap] directly.
  final Future<void> Function(String toothId, String status)? onStatusChange;

  final bool isStatic;
  final String? forceView; // "permanent" or "primary"

  const DentalChartWidget({
    Key? key,
    required this.dentalChart,
    required this.dentalSurfaces,
    required this.surfaceStatuses,
    required this.teethWithRadiographs,
    this.primaryTeeth = const [],
    this.toothDoctors = const {},
    this.treatmentPlans = const [],
    required this.onToothTap,
    required this.onSurfaceTap,
    required this.onRadiographTap,
    this.onStatusChange,
    this.isStatic = false,
    this.forceView,
  })  : _fullscreen = null,
        super(key: key);

  /// The same chart on its own full-screen page (see [_DentalChartFullscreenPage]).
  DentalChartWidget._fullscreen(DentalChartWidget source, _FullscreenLink link)
      : dentalChart = source.dentalChart,
        dentalSurfaces = source.dentalSurfaces,
        surfaceStatuses = source.surfaceStatuses,
        teethWithRadiographs = source.teethWithRadiographs,
        primaryTeeth = source.primaryTeeth,
        toothDoctors = source.toothDoctors,
        treatmentPlans = source.treatmentPlans,
        onToothTap = source.onToothTap,
        onSurfaceTap = source.onSurfaceTap,
        onRadiographTap = source.onRadiographTap,
        onStatusChange = source.onStatusChange,
        isStatic = false,
        forceView = null,
        _fullscreen = link,
        super(key: null);

  /// Set only on the full-screen copy: carries the zoom/view/mode back and forth.
  final _FullscreenLink? _fullscreen;

  @override
  State<DentalChartWidget> createState() => _DentalChartWidgetState();
}

const _upperRightPermanent = [18, 17, 16, 15, 14, 13, 12, 11];
const _upperLeftPermanent = [21, 22, 23, 24, 25, 26, 27, 28];
const _lowerRightPermanent = [48, 47, 46, 45, 44, 43, 42, 41];
const _lowerLeftPermanent = [31, 32, 33, 34, 35, 36, 37, 38];
const _upperRightPrimary = [55, 54, 53, 52, 51];
const _upperLeftPrimary = [61, 62, 63, 64, 65];
const _lowerRightPrimary = [85, 84, 83, 82, 81];
const _lowerLeftPrimary = [71, 72, 73, 74, 75];

class _DentalChartWidgetState extends State<DentalChartWidget> {
  bool _isPrimaryView = false;
  bool? _drawMode; // null = decide from the screen width
  bool _showHelp = true;
  bool _helpExpanded = false;

  // zoom (pinch with two fingers, or the − / + / fit buttons)
  double _zoom = 1.0;
  static const double _minZoom = 0.45;
  static const double _maxZoom = 2.2;
  final Map<int, Offset> _touches = {};
  bool _pinching = false;
  double _pinchStartDist = 1;
  double _pinchStartZoom = 1;
  Set<String> _flashTeeth = const {};
  Set<String> _loopTeeth = const {}; // teeth inside a circle that is waiting for an X / line
  Timer? _flashTimer;

  final GlobalKey _chartKey = GlobalKey();
  final Map<String, GlobalKey> _columnKeys = {};
  final Map<String, GlobalKey> _surfaceKeys = {};
  final Map<String, GlobalKey> _toothKeys = {};

  // drawing state (chart draw mode)
  final List<List<Offset>> _pending = [];
  List<Offset>? _current;
  Timer? _commitTimer;

  bool get _canEdit => widget.onStatusChange != null && !widget.isStatic;

  // full screen: the page shows a copy of this chart that follows [_source]
  bool get _isFullscreen => widget._fullscreen != null;
  ValueNotifier<DentalChartWidget>? _source;
  double? _lastWidth;

  /// Wraps the zoomed chart, to read its height for "fit all teeth".
  final GlobalKey _chartBoxKey = GlobalKey();
  Size _area = Size.zero;

  @override
  void initState() {
    super.initState();
    final link = widget._fullscreen;
    if (link != null) {
      _zoom = link.zoom;
      _isPrimaryView = link.primary;
      _drawMode = link.drawMode;
      _showHelp = false; // every pixel goes to the teeth
    }
  }

  @override
  void didUpdateWidget(covariant DentalChartWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // New data (a status was saved, ...) -> the open full-screen page shows it too.
    // After this frame, because the page can't be rebuilt while this one builds.
    if (_source != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final source = _source;
        if (source != null && mounted) source.value = widget;
      });
    }
  }

  // Horizontal scroll of the chart; starts centred on the midline so the front
  // teeth of both sides are visible on a phone.
  final ScrollController _hScroll = ScrollController();
  bool _centred = false;

  void _centreChart() {
    if (_centred) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hScroll.hasClients) return;
      final max = _hScroll.position.maxScrollExtent;
      if (max > 0) _hScroll.jumpTo(max / 2);
      _centred = true;
    });
  }

  @override
  void dispose() {
    _commitTimer?.cancel();
    _flashTimer?.cancel();
    _hScroll.dispose();
    _source?.dispose();
    _source = null;
    super.dispose();
  }

  // ---------------------------------------------------------------- build ---

  @override
  Widget build(BuildContext context) {
    if (widget.isStatic) {
      final showPermanent = widget.forceView == null || widget.forceView == 'permanent';
      final showPrimary = widget.forceView == null || widget.forceView == 'primary';
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showPermanent) ...[
            Center(child: _sectionHeader(context, 'Permanent Teeth')),
            const SizedBox(height: 8),
            _buildChart(context, primary: false, drawMode: false),
          ],
          if (showPermanent && showPrimary) const SizedBox(height: 24),
          if (showPrimary) ...[
            Center(child: _sectionHeader(context, 'Primary Teeth')),
            const SizedBox(height: 8),
            _buildChart(context, primary: true, drawMode: false),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, outer) {
        // Full screen: the buttons stand in a rail beside the chart, so they never cover a tooth.
        final constraints = _isFullscreen
            ? BoxConstraints.tight(Size(
                (outer.maxWidth - ChartFocusRail.width - 12).clamp(0.0, double.infinity),
                outer.maxHeight,
              ))
            : outer;
        _area = constraints.biggest;
        final chartWidth = _isPrimaryView ? 520.0 : 800.0;
        final fits = constraints.maxWidth >= chartWidth + 32;
        final drawMode = _canEdit && (_drawMode ?? fits);
        if (_lastWidth != constraints.maxWidth) {
          // rotated or resized: centre the front teeth again
          _lastWidth = constraints.maxWidth;
          _centred = false;
        }
        widget._fullscreen
          ?..zoom = _zoom
          ..primary = _isPrimaryView
          ..drawMode = _drawMode;
        _centreChart();
        final stack = Stack(
            children: [
              ListView(
                padding: _isFullscreen ? const EdgeInsets.fromLTRB(0, 8, 0, 16) : const EdgeInsets.fromLTRB(0, 14, 0, 96),
                children: [
                  if (!_isFullscreen) ...[
                    Center(child: _buildViewSwitch(context)),
                    const SizedBox(height: 12),
                    if (_canEdit && _showHelp) ...[_buildHelpCard(context, drawMode)],
                    const SizedBox(height: 12),
                  ],
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: _touchDown,
                      onPointerMove: _touchMove,
                      onPointerUp: _touchUp,
                      onPointerCancel: _touchUp,
                      child: SingleChildScrollView(
                        controller: _hScroll,
                        scrollDirection: Axis.horizontal,
                        physics: drawMode ? const NeverScrollableScrollPhysics() : null,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minWidth: constraints.maxWidth - 24),
                          child: Center(
                            child: KeyedSubtree(
                              key: _chartBoxKey,
                              child: _zoomed(_buildChart(context, primary: _isPrimaryView, drawMode: drawMode)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildLegend(context),
                ],
              ),
              if (!_isFullscreen) ...[
                Positioned(
                  left: 16,
                  bottom: _canEdit ? 84 : 16,
                  child: _buildZoomControls(context, constraints.maxWidth),
                ),
                if (_canEdit) Positioned(left: 16, bottom: 16, child: _buildFloatingModeToggle(context, drawMode)),
              ],
              if (_canEdit && drawMode && _pending.isNotEmpty && ToothGestureRecognizer.isClosedLoop(_pending.first))
                Positioned(
                  top: 8,
                  left: 16,
                  right: 16,
                  child: IgnorePointer(child: Center(child: _loopHint(context))),
                ),
            ],
          );
        return Directionality(
          textDirection: TextDirection.rtl,
          child: _isFullscreen
              ? Row(
                  children: [
                    _buildFullscreenRail(context, drawMode),
                    Expanded(child: ClipRect(child: stack)),
                  ],
                )
              : stack,
        );
      },
    );
  }

  /// The zoom at which every tooth shows: the whole width, and in full screen the whole height too.
  double _fitZoom(double viewportWidth) {
    var fit = (viewportWidth - 24) / _naturalWidth(_isPrimaryView);
    final box = _chartBoxKey.currentContext?.size;
    if (_isFullscreen && box != null && box.height > 0 && _area.height > 0) {
      final naturalHeight = box.height / _zoom;
      final byHeight = (_area.height - 28) / naturalHeight;
      if (byHeight < fit) fit = byHeight;
    }
    return fit.clamp(_minZoom, _maxZoom).toDouble();
  }

  /// The buttons of the full-screen page, in a column beside the chart.
  Widget _buildFullscreenRail(BuildContext context, bool drawMode) {
    void setView(bool primary) => setState(() {
          _isPrimaryView = primary;
          _centred = false;
          _pending.clear();
          _current = null;
        });
    void setMode(bool draw) => setState(() {
          _drawMode = draw;
          _loopTeeth = const {};
          _pending.clear();
          _current = null;
          _commitTimer?.cancel();
        });
    return ChartFocusRail(
      children: [
        ChartRailButton(
          icon: Icons.fullscreen_exit_rounded,
          tooltip: 'خروج من ملء الشاشة',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        if (_rotateOffered) ChartRailButton(icon: Icons.screen_rotation_alt_rounded, tooltip: 'تدوير الشاشة', onPressed: _rotate),
        const ChartRailDivider(),
        ChartRailButton(
          icon: Icons.zoom_in,
          tooltip: 'تكبير',
          onPressed: _zoom < _maxZoom - 0.01 ? () => _setZoom(_zoom + 0.15) : null,
        ),
        ChartRailLabel('${(_zoom * 100).round()}%', onTap: () => _setZoom(1)),
        ChartRailButton(
          icon: Icons.zoom_out,
          tooltip: 'تصغير',
          onPressed: _zoom > _minZoom + 0.01 ? () => _setZoom(_zoom - 0.15) : null,
        ),
        ChartRailButton(
          icon: Icons.fit_screen_outlined,
          tooltip: 'كل الأسنان بالشاشة',
          onPressed: () => _setZoom(_fitZoom(_area.width)),
        ),
        const ChartRailDivider(),
        ChartRailButton(
          icon: Icons.health_and_safety_outlined,
          tooltip: 'أسنان دائمية (32)',
          selected: !_isPrimaryView,
          onPressed: () => setView(false),
        ),
        ChartRailButton(
          icon: Icons.child_care,
          tooltip: 'أسنان لبنية (20)',
          selected: _isPrimaryView,
          onPressed: () => setView(true),
        ),
        if (_canEdit) ...[
          const ChartRailDivider(),
          ChartRailButton(
            icon: Icons.pan_tool_alt_outlined,
            tooltip: 'تحريك',
            selected: !drawMode,
            onPressed: () => setMode(false),
          ),
          ChartRailButton(
            icon: Icons.draw_rounded,
            tooltip: 'رسم',
            selected: drawMode,
            color: const Color(0xFF0D9488),
            onPressed: () => setMode(true),
          ),
        ],
      ],
    );
  }

  // ------------------------------------------------------------------ zoom ---

  /// Width of the chart at 100 % (sum of the tooth columns + divider + padding).
  double _naturalWidth(bool primary) {
    double quadrant(List<int> ids) =>
        ids.fold(0.0, (sum, n) => sum + toothBoxSize(n % 10, isPrimary: _isPrimaryTooth('$n')).width + 4);
    final upper = primary
        ? quadrant(_upperRightPrimary) + quadrant(_upperLeftPrimary)
        : quadrant(_upperRightPermanent) + quadrant(_upperLeftPermanent);
    return upper + 14 + 24;
  }

  Widget _zoomed(Widget chart) {
    if ((_zoom - 1).abs() < 0.01) return chart;
    return SizedBox(
      width: _naturalWidth(_isPrimaryView) * _zoom,
      child: FittedBox(fit: BoxFit.fitWidth, alignment: Alignment.topCenter, child: chart),
    );
  }

  void _setZoom(double z) {
    setState(() => _zoom = z.clamp(_minZoom, _maxZoom));
    _centred = false;
    _centreChart();
  }

  void _cancelDrawing() {
    _commitTimer?.cancel();
    _current = null;
    _pending.clear();
    _loopTeeth = const {};
  }

  void _touchDown(PointerDownEvent e) {
    _touches[e.pointer] = e.position;
    if (_touches.length == 2) {
      final pts = _touches.values.toList();
      setState(() {
        _pinching = true;
        _pinchStartDist = (pts[0] - pts[1]).distance.clamp(1.0, double.infinity);
        _pinchStartZoom = _zoom;
        _cancelDrawing();
      });
    }
  }

  void _touchMove(PointerMoveEvent e) {
    if (!_touches.containsKey(e.pointer)) return;
    _touches[e.pointer] = e.position;
    if (_pinching && _touches.length >= 2) {
      final pts = _touches.values.toList();
      final z = (_pinchStartZoom * (pts[0] - pts[1]).distance / _pinchStartDist).clamp(_minZoom, _maxZoom);
      if ((z - _zoom).abs() > 0.01) setState(() => _zoom = z);
    }
  }

  void _touchUp(PointerEvent e) {
    _touches.remove(e.pointer);
    if (_touches.isEmpty && _pinching) setState(() => _pinching = false);
  }

  Widget _buildZoomControls(BuildContext context, double viewportWidth) {
    final scheme = Theme.of(context).colorScheme;
    Widget btn(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      tooltip: tip,
      iconSize: 26,
      constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
      onPressed: onTap,
      icon: Icon(icon, color: onTap == null ? scheme.outline : scheme.primary),
    );

    return Container(
      decoration: ShapeDecoration(
        color: scheme.surface.withOpacity(0.96),
        shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
        shadows: const [BoxShadow(color: Color(0x29000000), blurRadius: 14, offset: Offset(0, 4))],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            btn(Icons.zoom_out, 'تصغير', _zoom > _minZoom + 0.01 ? () => _setZoom(_zoom - 0.15) : null),
            GestureDetector(
              onTap: () => _setZoom(1),
              child: SizedBox(
                width: 52,
                child: Text(
                  '${(_zoom * 100).round()}%',
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: scheme.onSurface),
                ),
              ),
            ),
            btn(Icons.zoom_in, 'تكبير', _zoom < _maxZoom - 0.01 ? () => _setZoom(_zoom + 0.15) : null),
            Container(width: 1, height: 26, color: scheme.outlineVariant),
            btn(Icons.fit_screen_outlined, 'كل الأسنان بالشاشة', () => _setZoom(_fitZoom(viewportWidth))),
            Container(width: 1, height: 26, color: scheme.outlineVariant),
            if (_rotateOffered) btn(Icons.screen_rotation_alt_rounded, 'تدوير الشاشة', _rotate),
            if (_isFullscreen)
              btn(Icons.fullscreen_exit_rounded, 'خروج من ملء الشاشة', () => Navigator.of(context).maybePop())
            else
              btn(Icons.fullscreen_rounded, 'ملء الشاشة', _openFullscreen),
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------------- full screen ---

  static const _landscape = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];
  static const _portrait = [DeviceOrientation.portraitUp];

  /// Phones and tablets can be turned; on Windows/web the window just fills.
  bool get _canRotate =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// The rotate button shows in full screen on phones and tablets, and in the browser on a phone.
  bool get _rotateOffered => _isFullscreen && (_canRotate || (widget._fullscreen?.webPhone ?? false));

  /// Opens the chart on a page of its own with the status and navigation bars
  /// hidden. A phone turns to landscape so the whole arch fits; the rotate
  /// button turns it back, and leaving gives the screen back to the device.
  Future<void> _openFullscreen() async {
    if (_source != null || !mounted) return;
    final webPhone = kIsWeb && MediaQuery.sizeOf(context).shortestSide < 600;
    final link = _FullscreenLink(zoom: _zoom, primary: _isPrimaryView, drawMode: _drawMode, webPhone: webPhone);
    final source = _source = ValueNotifier<DentalChartWidget>(widget);
    final phone = _canRotate && MediaQuery.sizeOf(context).shortestSide < 600;
    _cancelDrawing();
    // In the browser: real full screen, asked for while the press is still being handled (the
    // browser refuses it later), then a landscape lock on a phone. Where the browser refuses the
    // lock (iPhone Safari), the page turns the chart itself instead (link.webTurned).
    if (kIsWeb) unawaited(_enterWebFullscreen(link));
    try {
      // not awaited: the page opens at once and the device turns while it fades in
      unawaited(_setSystemUi(SystemUiMode.immersiveSticky));
      if (phone) unawaited(_setOrientations(_landscape));
      await Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          pageBuilder: (_, __, ___) => _DentalChartFullscreenPage(source: source, link: link),
          transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
        ),
      );
    } finally {
      if (_canRotate) unawaited(_setOrientations(const [])); // back to the device's own rotation
      if (kIsWeb) {
        unlockBrowserOrientation();
        unawaited(exitBrowserFullscreen());
      }
      unawaited(_setSystemUi(SystemUiMode.edgeToEdge));
      if (identical(_source, source)) _source = null;
      source.dispose();
      if (mounted) {
        setState(() {
          _zoom = link.zoom;
          _isPrimaryView = link.primary;
          _drawMode = link.drawMode;
          _centred = false;
        });
      }
    }
  }

  /// Turns the full-screen chart between landscape and portrait.
  Future<void> _rotate() async {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    setState(_cancelDrawing);
    final link = widget._fullscreen;
    if (kIsWeb && link != null) {
      // The browser turns the screen where it lets the page lock it; otherwise the chart turns.
      if (link.webLocked && await lockBrowserOrientation(landscape: !landscape)) {
        link.webTurned.value = false;
        return;
      }
      link.webLocked = false;
      link.webTurned.value = !link.webTurned.value;
      return;
    }
    await _setOrientations(landscape ? _portrait : _landscape);
  }

  /// Browser full screen and, on a phone, landscape: by the browser's own lock when it allows it,
  /// else by turning the chart on the page.
  static Future<void> _enterWebFullscreen(_FullscreenLink link) async {
    if (link.webPhone) link.webTurned.value = true; // at once; undone below if the browser turns
    await enterBrowserFullscreen();
    if (!link.webPhone) return;
    final locked = await lockBrowserOrientation(landscape: true);
    link.webLocked = locked;
    if (locked) link.webTurned.value = false;
  }

  static Future<void> _setOrientations(List<DeviceOrientation> orientations) async {
    try {
      await SystemChrome.setPreferredOrientations(orientations);
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  /// Hides/restores the status and navigation bars. A platform without this (tests, desktops) keeps them.
  static Future<void> _setSystemUi(SystemUiMode mode) async {
    try {
      await SystemChrome.setEnabledSystemUIMode(mode);
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  Widget _loopHint(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F766E),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          'تم تحديد الأسنان: ارسم X للقلع، خط مائل لـ«يحتاج قلع»، علامة صح لإرجاعها سليمة، أو انتظر لتسجيلها جسر',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  /// Floating pill that switches between moving/tapping and drawing, always
  /// within thumb reach.
  Widget _buildFloatingModeToggle(BuildContext context, bool drawMode) {
    final scheme = Theme.of(context).colorScheme;
    Widget seg(bool draw, String label, IconData icon) {
      final selected = drawMode == draw;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: selected ? (draw ? const Color(0xFF0D9488) : scheme.primary) : Colors.transparent,
          borderRadius: BorderRadius.circular(26),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: () => setState(() {
            _drawMode = draw;
            _loopTeeth = const {};
            _pending.clear();
            _current = null;
            _commitTimer?.cancel();
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 24, color: selected ? Colors.white : scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: selected ? Colors.white : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      label: drawMode ? 'وضع الرسم مفعل' : 'وضع التحريك مفعل',
      child: Container(
        decoration: ShapeDecoration(
          color: scheme.surface.withOpacity(0.96),
          shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
          shadows: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [seg(false, 'تحريك', Icons.pan_tool_alt_outlined), seg(true, 'رسم', Icons.draw_rounded)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(20)),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87),
      ),
    );
  }

  Widget _buildViewSwitch(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget option(bool primary, String label, IconData icon) {
      final selected = _isPrimaryView == primary;
      return Expanded(
        child: Material(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() {
              _isPrimaryView = primary;
              _centred = false;
              _pending.clear();
              _current = null;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 22, color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 460),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(4),
      decoration: _glass(context, radius: 18),
      child: Row(
        children: [
          option(false, 'أسنان دائمية (32)', Icons.health_and_safety_outlined),
          const SizedBox(width: 4),
          option(true, 'أسنان لبنية (20)', Icons.child_care),
        ],
      ),
    );
  }

  Widget _buildHelpCard(BuildContext context, bool drawMode) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: _glass(context, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lightbulb_outline, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  drawMode
                      ? 'ارسم بإصبعك فوق السن مباشرة، أو دائرة حول عدة أسنان:'
                      : 'اضغط على أي سن لتغيير حالته، أو اضغط زر «رسم» العائم وارسم:',
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'إخفاء',
                onPressed: () => setState(() => _showHelp = false),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...ToothGestureHint.all.take(_helpExpanded ? ToothGestureHint.all.length : 4).map((h) {
                final info = ToothStatusInfo.of(h.status);
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: info.color.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: info.color.withOpacity(0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CustomPaint(painter: GestureGlyphPainter(h.glyph, info.color)),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '${h.shape} = '),
                              TextSpan(
                                text: info.label,
                                style: TextStyle(fontWeight: FontWeight.bold, color: info.color),
                              ),
                            ],
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              TextButton.icon(
                onPressed: () => setState(() => _helpExpanded = !_helpExpanded),
                icon: Icon(_helpExpanded ? Icons.expand_less : Icons.expand_more),
                label: Text(
                  _helpExpanded ? 'أقل' : 'كل الحركات (${ToothGestureHint.all.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLegend(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 6,
        children: ToothStatusInfo.all.map((s) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Text(s.label, style: const TextStyle(fontSize: 12.5)),
            ],
          );
        }).toList(),
      ),
    );
  }

  BoxDecoration _glass(BuildContext context, {double radius = 24}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? [const Color(0x33FFFFFF), const Color(0x14FFFFFF)]
            : [const Color(0xE6FFFFFF), const Color(0xB3EEF5FA)],
      ),
      border: Border.all(color: dark ? const Color(0x33FFFFFF) : const Color(0xCCFFFFFF), width: 1.2),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF5B7A99).withOpacity(dark ? 0.25 : 0.14),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- chart ---

  Widget _buildChart(BuildContext context, {required bool primary, required bool drawMode}) {
    final ur = primary ? _upperRightPrimary : _upperRightPermanent;
    final ul = primary ? _upperLeftPrimary : _upperLeftPermanent;
    final lr = primary ? _lowerRightPrimary : _lowerRightPermanent;
    final ll = primary ? _lowerLeftPrimary : _lowerLeftPermanent;
    final interactive = !widget.isStatic;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final labelStyle = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.blueGrey.shade400);

    final teeth = IntrinsicHeight(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _buildQuadrant(context, ur, isUpper: true),
              _occlusalGap(),
              _buildQuadrant(context, lr, isUpper: false),
            ],
          ),
          Container(
            width: 2,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.blueGrey.withOpacity(0.0),
                  Colors.blueGrey.withOpacity(0.45),
                  Colors.blueGrey.withOpacity(0.0),
                ],
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildQuadrant(context, ul, isUpper: true),
              _occlusalGap(),
              _buildQuadrant(context, ll, isUpper: false),
            ],
          ),
        ],
      ),
    );

    Widget chart = Stack(
      key: interactive ? _chartKey : null,
      children: [
        teeth,
        if (drawMode)
          Positioned.fill(
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  () => EagerGestureRecognizer(),
                  (_) {},
                ),
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _strokeStart(e.localPosition),
                onPointerMove: (e) => _strokeMove(e.localPosition),
                onPointerUp: (e) => _strokeEnd(),
                onPointerCancel: (e) => _strokeEnd(),
                child: RepaintBoundary(child: CustomPaint(painter: _InkPainter([..._pending, if (_current != null) _current!]))),
              ),
            ),
          ),
      ],
    );

    // Dental charts are always drawn from the dentist's view: the patient's
    // right side on the left of the screen, whatever the app language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        decoration: widget.isStatic
            ? null
            : BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: dark
                      ? [const Color(0xFF1F2A33), const Color(0xFF26323C), const Color(0xFF1F2A33)]
                      : [const Color(0xFFEFF6FB), const Color(0xFFFFFFFF), const Color(0xFFEFF6FB)],
                ),
                border: Border.all(
                  color: drawMode ? Theme.of(context).colorScheme.primary : const Color(0xFFDCE8F1),
                  width: drawMode ? 2 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF5B7A99).withOpacity(0.12),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (interactive)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('يمين المريض', style: labelStyle, textDirection: TextDirection.rtl),
                    SizedBox(width: primary ? 160 : 360),
                    Text('يسار المريض', style: labelStyle, textDirection: TextDirection.rtl),
                  ],
                ),
              ),
            if (interactive) Text('الفك العلوي', style: labelStyle),
            chart,
            if (interactive) Text('الفك السفلي', style: labelStyle),
          ],
        ),
      ),
    );
  }

  Widget _occlusalGap() => SizedBox(
    height: 18,
    child: Center(child: Container(height: 1, color: Colors.blueGrey.withOpacity(0.18))),
  );

  Widget _buildQuadrant(BuildContext context, List<int> toothIds, {required bool isUpper}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isUpper ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: toothIds.map((id) => _buildTooth(context, id.toString(), isUpper: isUpper)).toList(),
    );
  }

  bool _isPrimaryTooth(String id) {
    final q = (int.tryParse(id) ?? 0) ~/ 10;
    return q >= 5 || widget.primaryTeeth.contains(id);
  }

  Widget _buildTooth(BuildContext context, String id, {required bool isUpper}) {
    final status = widget.dentalChart[id] ?? 'healthy';
    final info = ToothStatusInfo.of(status);
    final hasSurfaces = widget.dentalSurfaces[id]?.isNotEmpty ?? false;
    final hasRadiograph = widget.teethWithRadiographs.contains(id);
    final hasPlans = widget.treatmentPlans.any((p) => p.toothIds.contains(id));
    final isChanged = status != 'healthy' || hasSurfaces || hasPlans;
    final n = int.parse(id);
    final position = n % 10;
    final quadrant = n ~/ 10;
    final mirror = quadrant == 2 || quadrant == 3 || quadrant == 6 || quadrant == 7;
    final isPrimary = _isPrimaryTooth(id);
    final size = toothBoxSize(position, isPrimary: isPrimary);
    final interactive = !widget.isStatic;

    _toothKeys.putIfAbsent(id, () => GlobalKey());
    Widget tooth = SizedBox(
      key: interactive ? _toothKeys[id] : null,
      width: size.width,
      height: size.height,
      // Each tooth keeps its own layer, so drawing a stroke or zooming does not
      // repaint all 32 teeth on every pointer move.
      child: RepaintBoundary(
        child: CustomPaint(
        painter: RealisticToothPainter(
          position: position,
          isUpper: isUpper,
          isPrimary: isPrimary,
          mirror: mirror,
          status: status,
          highlight: hasPlans || _flashTeeth.contains(id) || _loopTeeth.contains(id),
        ),
      ),
      ),
    );
    if (interactive) {
      tooth = Semantics(
        button: true,
        label: 'سن $id، ${info.label}',
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _onToothTapped(id), child: tooth),
      );
    }

    final number = _buildToothNumber(context, id, hasRadiograph, isChanged, info, hasPlans);
    final statusChip = SizedBox(
      height: 16,
      width: size.width,
      child: status == 'healthy'
          ? null
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                info.label,
                textDirection: TextDirection.rtl,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: info.color),
              ),
            ),
    );
    final surface = _buildSurfaceSelector(context, id, size.width);
    final avatar = _buildDoctorAvatar(context, id, isUpper: isUpper);

    _columnKeys.putIfAbsent(id, () => GlobalKey());
    return Container(
      key: interactive ? _columnKeys[id] : null,
      width: size.width + 2,
      margin: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: isUpper
            ? [avatar, number, statusChip, tooth, const SizedBox(height: 6), surface]
            : [surface, const SizedBox(height: 6), tooth, statusChip, number, avatar],
      ),
    );
  }

  Widget _buildToothNumber(
    BuildContext context,
    String toothId,
    bool hasRadiograph,
    bool isChanged,
    ToothStatusInfo info,
    bool hasPlans,
  ) {
    final label = _toothLabel(toothId);
    final color = info.key == 'healthy' ? (isChanged ? const Color(0xFF2F6FDB) : Colors.blueGrey.shade600) : info.color;
    return GestureDetector(
      onTap: hasRadiograph
          ? () => widget.onRadiographTap(toothId)
          : (widget.isStatic ? null : () => _onToothTapped(toothId)),
      child: Container(
        height: 22,
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: isChanged ? color.withOpacity(0.12) : Colors.transparent,
          border: isChanged ? Border.all(color: color.withOpacity(0.7), width: 1.2) : null,
          borderRadius: BorderRadius.circular(11),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasRadiograph) const Icon(Icons.image, size: 12, color: Color(0xFF2F6FDB)),
              if (hasPlans) const Icon(Icons.assignment_turned_in, size: 11, color: Color(0xFF1E40AF)),
              Text(
                label,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _toothLabel(String toothId) {
    final id = int.tryParse(toothId) ?? 0;
    if (id >= 51 && id <= 85) {
      final position = id % 10;
      if (position >= 1 && position <= 5) return String.fromCharCode(64 + position);
    }
    return toothId;
  }

  Widget _buildSurfaceSelector(BuildContext context, String toothId, double width) {
    final side = width.clamp(26.0, 34.0);
    _surfaceKeys.putIfAbsent(toothId, () => GlobalKey());
    return SizedBox(
      key: widget.isStatic ? null : _surfaceKeys[toothId],
      width: side,
      height: side,
      child: GestureDetector(
        onTapUp: widget.isStatic
            ? null
            : (d) {
                final s = surfaceAt(d.localPosition, side);
                if (s != null) widget.onSurfaceTap(toothId, s);
              },
        child: CustomPaint(
          painter: SurfacePainter(
            selectedSurfaces: widget.dentalSurfaces[toothId] ?? const [],
            surfaceStatuses: widget.surfaceStatuses[toothId] ?? const {},
          ),
        ),
      ),
    );
  }

  Widget _buildDoctorAvatar(BuildContext context, String toothId, {required bool isUpper}) {
    final doctorName = widget.toothDoctors[toothId]?.trim() ?? '';
    final hasDoctor = doctorName.isNotEmpty;
    final plans = widget.treatmentPlans.where((p) => p.toothIds.contains(toothId)).toList();
    final shownName = doctorName.startsWith('د') || doctorName.toLowerCase().startsWith('dr') ? doctorName : 'د. $doctorName';
    final avatar = GestureDetector(
      onTap: hasDoctor
          ? () => showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Row(
                    children: [
                      ToothDoctorBadge(name: doctorName, size: 34),
                      const SizedBox(width: 10),
                      Expanded(child: Text('الطبيب المعالج للسن ${_toothLabel(toothId)}', style: const TextStyle(fontSize: 17))),
                    ],
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(shownName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      for (final p in plans) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.assignment_turned_in_rounded, size: 16, color: Color(0xFF0F766E)),
                            const SizedBox(width: 6),
                            Expanded(child: Text(p.doctorName.trim().isEmpty ? p.type : '${p.type} • ${p.doctorName}')),
                          ],
                        ),
                      ],
                    ],
                  ),
                  actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
                ),
              )
          : null,
      child: hasDoctor ? ToothDoctorBadge(name: doctorName, size: 18) : const SizedBox(width: 18, height: 18),
    );
    final line = Container(width: 1, height: 5, color: hasDoctor ? const Color(0x8014B8A6) : Colors.transparent);
    return Column(mainAxisSize: MainAxisSize.min, children: isUpper ? [avatar, line] : [line, avatar]);
  }

  // ------------------------------------------------------------- actions ---

  void _onToothTapped(String id) {
    final status = widget.dentalChart[id] ?? 'healthy';
    if (!_canEdit) {
      widget.onToothTap(id, status);
      return;
    }
    _openToothSheet(id);
  }

  Future<void> _applyStatus(String id, String status, {bool viaDrawing = false}) =>
      _applyStatusMany([id], status, viaDrawing: viaDrawing);

  /// Sets [status] on all [ids] (one tooth, or several circled together) with
  /// one undo for the whole change.
  Future<void> _applyStatusMany(List<String> ids, String status, {bool viaDrawing = false}) async {
    final change = widget.onStatusChange;
    if (change == null || ids.isEmpty) return;
    final info = ToothStatusInfo.of(status);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final previous = {for (final id in ids) id: widget.dentalChart[id] ?? 'healthy'};
    final toChange = ids.where((id) => previous[id] != status).toList();
    if (toChange.isEmpty) {
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(SnackBar(content: Text('${_teethText(ids)} مسجّل مسبقاً: ${info.label}')));
      return;
    }
    HapticFeedback.mediumImpact();
    for (final id in toChange) {
      await change(id, status);
    }
    if (!mounted) return;
    setState(() => _flashTeeth = toChange.toSet());
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _flashTeeth = const {});
    });
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        backgroundColor: info.color,
        content: Row(
          children: [
            Icon(info.icon, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${_teethText(ids)}: ${info.label}${viaDrawing ? '  (بالرسم)' : ''}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ),
          ],
        ),
        action: SnackBarAction(
          label: 'تراجع',
          textColor: Colors.white,
          onPressed: () async {
            for (final id in toChange) {
              await change(id, previous[id]!);
            }
          },
        ),
      ),
    );
  }

  String _teethText(List<String> ids) => ids.length == 1 ? 'السن ${ids.first}' : 'الأسنان ${ids.join('، ')}';

  void _openToothSheet(String id) {
    final n = int.parse(id);
    final quadrant = n ~/ 10;
    final isUpper = quadrant == 1 || quadrant == 2 || quadrant == 5 || quadrant == 6;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _ToothSheet(
        toothId: id,
        status: widget.dentalChart[id] ?? 'healthy',
        isUpper: isUpper,
        isPrimary: _isPrimaryTooth(id),
        mirror: quadrant == 2 || quadrant == 3 || quadrant == 6 || quadrant == 7,
        hasRadiograph: widget.teethWithRadiographs.contains(id),
        onStatus: (status, viaDrawing) {
          Navigator.pop(sheetContext);
          _applyStatus(id, status, viaDrawing: viaDrawing);
        },
        onSurfaces: () {
          Navigator.pop(sheetContext);
          widget.onSurfaceTap(id, 'O');
        },
        onRadiograph: () {
          Navigator.pop(sheetContext);
          widget.onRadiographTap(id);
        },
        onDetails: () {
          Navigator.pop(sheetContext);
          widget.onToothTap(id, widget.dentalChart[id] ?? 'healthy');
        },
      ),
    );
  }

  // ------------------------------------------------------ chart drawing ---

  Rect? _rectOf(GlobalKey key) {
    final chartBox = _chartKey.currentContext?.findRenderObject() as RenderBox?;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (chartBox == null || box == null || !box.attached) return null;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: chartBox);
    return topLeft & box.size;
  }

  String? _toothAt(Offset p) {
    String? best;
    double bestDist = double.infinity;
    for (final e in _columnKeys.entries) {
      final r = _rectOf(e.value);
      if (r == null) continue;
      if (r.contains(p)) return e.key;
      // nearest column in the same jaw half (helps when the drawing is a bit off)
      if (p.dy >= r.top && p.dy <= r.bottom) {
        final d = (r.center.dx - p.dx).abs();
        if (d < bestDist && d < r.width) {
          bestDist = d;
          best = e.key;
        }
      }
    }
    return best;
  }

  bool get _pendingIsLoop => _pending.isNotEmpty && ToothGestureRecognizer.isClosedLoop(_pending.first);

  void _strokeStart(Offset p) {
    // A second finger means pinch-to-zoom, not drawing.
    if (_pinching || _touches.isNotEmpty) {
      setState(_cancelDrawing);
      return;
    }
    _commitTimer?.cancel();
    // A new stroke on another tooth finishes the previous drawing, unless that
    // drawing started with a circle (the X / line over a circle may start
    // anywhere around it).
    if (_pending.isNotEmpty && !_pendingIsLoop) {
      final pendingTooth = _toothAt(_center(_pending));
      if (pendingTooth != _toothAt(p)) _commit();
    }
    setState(() => _current = [p]);
  }

  void _strokeMove(Offset p) {
    if (_current == null || _pinching) return;
    setState(() => _current!.add(p));
  }

  void _strokeEnd() {
    final stroke = _current;
    if (stroke == null || _pinching) return;
    setState(() {
      _pending.add(stroke);
      _current = null;
      if (_pending.length == 1 && ToothGestureRecognizer.isClosedLoop(stroke)) {
        _loopTeeth = _teethInLoop(stroke).toSet();
      }
    });
    _commitTimer?.cancel();
    final isTap = _strokeLength(stroke) < ToothGestureRecognizer.minStrokeLength;
    final wait = isTap && _pending.length == 1
        ? 10
        : (_pendingIsLoop && _pending.length == 1 ? 1500 : 650); // time to add an X over a circle
    _commitTimer = Timer(Duration(milliseconds: wait), _commit);
  }

  /// Teeth whose body lies inside the circle [loop].
  List<String> _teethInLoop(List<Offset> loop) {
    final path = Path()..addPolygon(loop, true);
    final bounds = path.getBounds();
    final ids = <String>[];
    for (final e in _toothKeys.entries) {
      final r = _rectOf(e.value);
      if (r == null || !r.overlaps(bounds)) continue;
      final samples = [
        for (final fy in [0.2, 0.35, 0.5, 0.65, 0.8]) Offset(r.center.dx, r.top + r.height * fy),
      ];
      if (samples.any(path.contains)) ids.add(e.key);
    }
    // keep chart order (left to right as drawn)
    ids.sort((a, b) => _rectOf(_toothKeys[a]!)!.left.compareTo(_rectOf(_toothKeys[b]!)!.left));
    return ids;
  }

  void _commit() {
    _commitTimer?.cancel();
    if (_pending.isEmpty) return;
    final strokes = List<List<Offset>>.from(_pending);
    setState(() {
      _pending.clear();
      _loopTeeth = const {};
    });

    final allTaps = strokes.every((s) => _strokeLength(s) < ToothGestureRecognizer.minStrokeLength);
    if (allTaps) {
      final p = strokes.first.first;
      // a tap on a surface diamond still opens the surface editor
      for (final e in _surfaceKeys.entries) {
        final r = _rectOf(e.value);
        if (r != null && r.contains(p)) {
          final s = surfaceAt(p - r.topLeft, r.width);
          if (s != null) widget.onSurfaceTap(e.key, s);
          return;
        }
      }
      final id = _toothAt(p);
      if (id != null) _openToothSheet(id);
      return;
    }

    final messenger = ScaffoldMessenger.maybeOf(context);
    void notUnderstood() {
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'لم أفهم الرسم. ارسم فوق السن مباشرة، أو اضغط على السن واختر الحالة.',
            style: TextStyle(fontSize: 15),
          ),
        ),
      );
    }

    // Circle first: it selects the teeth inside it.
    if (ToothGestureRecognizer.isClosedLoop(strokes.first)) {
      final teeth = _teethInLoop(strokes.first);
      if (teeth.length >= 2) {
        final rest = strokes.sublist(1);
        final status = rest.isEmpty ? 'bridge' : ToothGestureRecognizer.recognize(rest);
        if (status == null) return notUnderstood();
        _applyStatusMany(teeth, status, viaDrawing: true);
        return;
      }
    }

    final id = _toothAt(_center(strokes));
    final status = ToothGestureRecognizer.recognize(strokes);
    if (id == null || status == null) return notUnderstood();
    _applyStatus(id, status, viaDrawing: true);
  }

  static Offset _center(List<List<Offset>> strokes) {
    var r = Rect.fromPoints(strokes.first.first, strokes.first.first);
    for (final s in strokes) {
      for (final p in s) {
        r = r.expandToInclude(Rect.fromPoints(p, p));
      }
    }
    return r.center;
  }

  static double _strokeLength(List<Offset> s) {
    double l = 0;
    for (var i = 1; i < s.length; i++) {
      l += (s[i] - s[i - 1]).distance;
    }
    return l;
  }
}

/// Which tooth surface (O, B, L, M, D) a point in the surface diamond falls on.
String? surfaceAt(Offset p, double side) {
  final c = side / 2;
  final inner = side * 0.19;
  final dx = p.dx - c;
  final dy = p.dy - c;
  if (dx.abs() <= inner && dy.abs() <= inner) return 'O';
  if (dy.abs() >= dx.abs()) return dy < 0 ? 'B' : 'L';
  return dx < 0 ? 'M' : 'D';
}

class SurfacePainter extends CustomPainter {
  final List<String> selectedSurfaces;
  final Map<String, String> surfaceStatuses;

  SurfacePainter({required this.selectedSurfaces, this.surfaceStatuses = const {}});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / 2;
    final inner = size.width * 0.19;
    final fill = Paint()..style = PaintingStyle.fill;
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFFAFC0CC)
      ..strokeWidth = 1.0;

    Color colorOf(String surface) {
      final status = surfaceStatuses[surface];
      if (status == 'decayed') return const Color(0xFFD64545);
      if (status == 'filled') return const Color(0xFF2F6FDB);
      if (status == 'healthy') return const Color(0xFFA7E3C4);
      return selectedSurfaces.contains(surface) ? const Color(0xFFFFCC80) : const Color(0xFFF1F5F8);
    }

    void draw(Path p, String s) {
      fill.color = colorOf(s);
      canvas.drawPath(p, fill);
      canvas.drawPath(p, border);
    }

    final w = size.width, h = size.height;
    draw(
      Path()
        ..moveTo(0, 0)
        ..lineTo(w, 0)
        ..lineTo(c + inner, c - inner)
        ..lineTo(c - inner, c - inner)
        ..close(),
      'B',
    );
    draw(
      Path()
        ..moveTo(0, h)
        ..lineTo(w, h)
        ..lineTo(c + inner, c + inner)
        ..lineTo(c - inner, c + inner)
        ..close(),
      'L',
    );
    draw(
      Path()
        ..moveTo(0, 0)
        ..lineTo(0, h)
        ..lineTo(c - inner, c + inner)
        ..lineTo(c - inner, c - inner)
        ..close(),
      'M',
    );
    draw(
      Path()
        ..moveTo(w, 0)
        ..lineTo(w, h)
        ..lineTo(c + inner, c + inner)
        ..lineTo(c + inner, c - inner)
        ..close(),
      'D',
    );
    draw(Path()..addRect(Rect.fromLTRB(c - inner, c - inner, c + inner, c + inner)), 'O');
  }

  @override
  bool shouldRepaint(covariant SurfacePainter old) =>
      !listEquals(old.selectedSurfaces, selectedSurfaces) || !mapEquals(old.surfaceStatuses, surfaceStatuses);
}

class _InkPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _InkPainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 9
      ..color = const Color(0x3314B8A6);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4
      ..color = const Color(0xFF0D9488);
    for (final s in strokes) {
      if (s.isEmpty) continue;
      final p = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        p.lineTo(o.dx, o.dy);
      }
      if (s.length == 1) p.lineTo(s.first.dx + 0.1, s.first.dy);
      canvas.drawPath(p, glow);
      canvas.drawPath(p, ink);
    }
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) => true;
}

// ------------------------------------------------------------ tooth sheet ---

class _ToothSheet extends StatelessWidget {
  final String toothId;
  final String status;
  final bool isUpper;
  final bool isPrimary;
  final bool mirror;
  final bool hasRadiograph;
  final void Function(String status, bool viaDrawing) onStatus;
  final VoidCallback onSurfaces;
  final VoidCallback onRadiograph;
  final VoidCallback onDetails;

  const _ToothSheet({
    required this.toothId,
    required this.status,
    required this.isUpper,
    required this.isPrimary,
    required this.mirror,
    required this.hasRadiograph,
    required this.onStatus,
    required this.onSurfaces,
    required this.onRadiograph,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final info = ToothStatusInfo.of(status);
    final position = int.parse(toothId) % 10;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92, maxWidth: 640),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(color: scheme.outlineVariant, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
                    child: Text(
                      toothId,
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: scheme.onPrimary),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ToothStatusInfo.toothName(toothId),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text('الحالة الآن: ', style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant)),
                            Text(
                              info.label,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: info.color),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    iconSize: 28,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ToothDrawPad(
                position: position,
                isUpper: isUpper,
                isPrimary: isPrimary,
                mirror: mirror,
                status: status,
                onRecognized: (s) => onStatus(s, true),
              ),
              const SizedBox(height: 16),
              const Text('أو اختر الحالة:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, c) {
                  final columns = c.maxWidth > 460 ? 3 : 2;
                  final itemWidth = (c.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: ToothStatusInfo.all.map((s) {
                      final selected = s.key == status;
                      return SizedBox(
                        width: itemWidth,
                        height: 64,
                        child: Material(
                          color: selected ? s.color.withOpacity(0.16) : scheme.surfaceContainerHighest.withOpacity(0.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: selected ? s.color : s.color.withOpacity(0.35),
                              width: selected ? 2.4 : 1.2,
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => onStatus(s.key, false),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 26,
                                    height: 52,
                                    child: CustomPaint(
                                      painter: RealisticToothPainter(
                                        position: position,
                                        isUpper: true,
                                        isPrimary: isPrimary,
                                        mirror: false,
                                        status: s.key,
                                        showGum: false,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      s.label,
                                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: s.color),
                                    ),
                                  ),
                                  if (selected) Icon(Icons.check_circle, color: s.color),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  _bigButton(context, Icons.grid_view_rounded, 'أسطح السن', onSurfaces),
                  if (hasRadiograph) _bigButton(context, Icons.image_outlined, 'صورة الأشعة', onRadiograph),
                  _bigButton(context, Icons.assignment_outlined, 'التفاصيل وخطة العلاج', onDetails),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bigButton(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
    );
  }
}

/// A big copy of the tooth the doctor can draw on (X, line along the root, ...).
class _ToothDrawPad extends StatefulWidget {
  final int position;
  final bool isUpper;
  final bool isPrimary;
  final bool mirror;
  final String status;
  final ValueChanged<String> onRecognized;

  const _ToothDrawPad({
    required this.position,
    required this.isUpper,
    required this.isPrimary,
    required this.mirror,
    required this.status,
    required this.onRecognized,
  });

  @override
  State<_ToothDrawPad> createState() => _ToothDrawPadState();
}

class _ToothDrawPadState extends State<_ToothDrawPad> {
  final List<List<Offset>> _strokes = [];
  List<Offset>? _current;
  Timer? _timer;
  String? _message;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish() {
    final strokes = List<List<Offset>>.from(_strokes);
    final status = ToothGestureRecognizer.recognize(strokes);
    setState(() => _strokes.clear());
    if (status == null) {
      if (strokes.any((s) => s.length > 2)) {
        setState(() => _message = 'لم أفهم الرسم، حاول مرة أخرى');
      }
      return;
    }
    widget.onRecognized(status);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = toothBoxSize(widget.position, isPrimary: widget.isPrimary);
    const padHeight = 250.0;
    final scale = (padHeight - 24) / base.height;
    final toothSize = Size(base.width * scale, base.height * scale);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: padHeight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFEAF4FB), Color(0xFFFFFFFF), Color(0xFFEAF4FB)],
            ),
            border: Border.all(color: scheme.primary.withOpacity(0.35), width: 1.4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  () => EagerGestureRecognizer(),
                  (_) {},
                ),
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  _timer?.cancel();
                  setState(() {
                    _message = null;
                    _current = [e.localPosition];
                  });
                },
                onPointerMove: (e) {
                  if (_current == null) return;
                  setState(() => _current!.add(e.localPosition));
                },
                onPointerUp: (e) {
                  if (_current == null) return;
                  setState(() {
                    _strokes.add(_current!);
                    _current = null;
                  });
                  _timer?.cancel();
                  _timer = Timer(const Duration(milliseconds: 650), _finish);
                },
                child: Stack(
                  children: [
                    Center(
                      child: SizedBox(
                        width: toothSize.width,
                        height: toothSize.height,
                        child: CustomPaint(
                          painter: RealisticToothPainter(
                            position: widget.position,
                            isUpper: widget.isUpper,
                            isPrimary: widget.isPrimary,
                            mirror: widget.mirror,
                            status: widget.status,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      right: 12,
                      child: Row(
                        children: [
                          Icon(Icons.draw_outlined, size: 18, color: scheme.primary),
                          const SizedBox(width: 4),
                          Text(
                            'ارسم هنا',
                            style: TextStyle(color: scheme.primary, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 10,
                      left: 12,
                      child: Row(
                        children: [
                          Icon(
                            widget.isUpper ? Icons.arrow_upward : Icons.arrow_downward,
                            size: 14,
                            color: Colors.blueGrey.shade400,
                          ),
                          Text('الجذر', style: TextStyle(color: Colors.blueGrey.shade400, fontSize: 12)),
                        ],
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: _InkPainter([..._strokes, if (_current != null) _current!])),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _message ?? 'X = مقلوع · خط على الجذر = حشوة جذر · خط عرضي = حشوة · دائرة = تاج · خربشة = تسوس · صح = سليم',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: _message != null ? Colors.red.shade700 : scheme.onSurfaceVariant,
            fontWeight: _message != null ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ],
    );
  }
}

/// What the chart's own page and the chart in the patient screen share: the
/// zoom, which teeth are shown and the move/draw mode.
class _FullscreenLink {
  double zoom;
  bool primary;
  bool? drawMode;

  /// The browser version on a phone: the page offers turning to landscape.
  final bool webPhone;

  /// The browser locked the screen's orientation for us (Chrome on Android in full screen).
  bool webLocked = false;

  /// The browser can't turn the screen (iPhone Safari): the page shows the chart turned a quarter,
  /// as landscape, while the screen stands upright.
  final ValueNotifier<bool> webTurned = ValueNotifier<bool>(false);

  /// Keeps the chart (its scroll, a stroke being drawn) when the page turns it or stops turning it.
  final GlobalKey chartKey = GlobalKey();

  _FullscreenLink({required this.zoom, required this.primary, required this.drawMode, this.webPhone = false});
}

/// The dental chart alone on the screen, for editing on small devices. It
/// follows [source], so a saved status shows here at once.
class _DentalChartFullscreenPage extends StatelessWidget {
  final ValueNotifier<DentalChartWidget> source;
  final _FullscreenLink link;

  const _DentalChartFullscreenPage({required this.source, required this.link});

  @override
  Widget build(BuildContext context) {
    final chart = ValueListenableBuilder<DentalChartWidget>(
      valueListenable: source,
      builder: (_, chart, __) => DentalChartWidget._fullscreen(chart, link),
    );
    return Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder<bool>(
          valueListenable: link.webTurned,
          builder: (context, turned, child) => LayoutBuilder(
            builder: (context, box) {
              final upright = box.maxHeight > box.maxWidth;
              if (!turned || !upright) return child!;
              return QuarterTurnedLandscape(child: child!);
            },
          ),
          child: KeyedSubtree(key: link.chartKey, child: chart),
        ),
      ),
    );
  }
}

/// Shows [child] turned a quarter clockwise, laid out as landscape, on an upright screen: the
/// browser's full screen on an iPhone, where the page can't lock the screen to landscape. Touches
/// follow the turn, so taps and drawing land on the tooth under the finger.
class QuarterTurnedLandscape extends StatelessWidget {
  final Widget child;

  const QuarterTurnedLandscape({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final media = MediaQuery.of(context);
        return RotatedBox(
          quarterTurns: 1,
          child: MediaQuery(
            // the chart sees a landscape screen; the safe area was already taken outside
            data: media.copyWith(
              size: Size(box.maxHeight, box.maxWidth),
              padding: EdgeInsets.zero,
              viewPadding: EdgeInsets.zero,
              viewInsets: EdgeInsets.zero,
            ),
            child: child,
          ),
        );
      },
    );
  }
}
