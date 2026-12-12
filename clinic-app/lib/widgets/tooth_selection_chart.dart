import 'package:flutter/material.dart';

import 'dental_chart/realistic_tooth_painter.dart';

const _teal = Color(0xFF0F766E);
const _tealLight = Color(0xFF14B8A6);

const _upperRight = [18, 17, 16, 15, 14, 13, 12, 11];
const _upperLeft = [21, 22, 23, 24, 25, 26, 27, 28];
const _lowerRight = [48, 47, 46, 45, 44, 43, 42, 41];
const _lowerLeft = [31, 32, 33, 34, 35, 36, 37, 38];
const _upperRightPrimary = [55, 54, 53, 52, 51];
const _upperLeftPrimary = [61, 62, 63, 64, 65];
const _lowerRightPrimary = [85, 84, 83, 82, 81];
const _lowerLeftPrimary = [71, 72, 73, 74, 75];

/// Tooth picker used in the treatment plan: the same realistic glassy teeth as
/// the patient's dental chart, sized to fit the width (no sideways scrolling).
/// Tap a tooth to pick it, or slide a finger along a row to pick several.
class ToothSelectionChart extends StatefulWidget {
  final bool isMultiSelect;
  final List<String> selectedTeeth;
  final void Function(List<String>)? onSelectionChanged;
  final bool showAllOption;

  /// Data from the patient's main dental chart, so both charts show the same teeth.
  final Map<String, String> toothStatuses;
  final Map<String, String> toothDoctors;
  final Set<String> teethWithRadiographs;
  final Set<String> teethWithPlans;

  const ToothSelectionChart({
    super.key,
    this.isMultiSelect = false,
    required this.selectedTeeth,
    this.onSelectionChanged,
    this.showAllOption = false,
    this.toothStatuses = const {},
    this.toothDoctors = const {},
    this.teethWithRadiographs = const {},
    this.teethWithPlans = const {},
  });

  @override
  State<ToothSelectionChart> createState() => _ToothSelectionChartState();
}

class _ToothSelectionChartState extends State<ToothSelectionChart> {
  late bool _primary = widget.selectedTeeth.isNotEmpty && widget.selectedTeeth.every(_isPrimaryId);
  final Map<String, GlobalKey> _keys = {};

  // Slide-to-select state.
  bool? _dragAdds;
  final Set<String> _dragSeen = {};
  List<String> _dragSelection = [];

  static bool _isPrimaryId(String id) => (int.tryParse(id) ?? 0) >= 51;

  bool get _enabled => widget.onSelectionChanged != null;
  bool get _arabic => Directionality.of(context) == TextDirection.rtl;
  String t(String ar, String en) => _arabic ? ar : en;

  List<int> get _upper => _primary ? [..._upperRightPrimary, ..._upperLeftPrimary] : [..._upperRight, ..._upperLeft];
  List<int> get _lower => _primary ? [..._lowerRightPrimary, ..._lowerLeftPrimary] : [..._lowerRight, ..._lowerLeft];

  void _emit(List<String> selection) => widget.onSelectionChanged?.call(selection);

  void _tap(String id) {
    if (!_enabled) return;
    final sel = List<String>.of(widget.selectedTeeth);
    if (widget.isMultiSelect) {
      sel.contains(id) ? sel.remove(id) : sel.add(id);
    } else {
      sel
        ..clear()
        ..add(id);
    }
    _emit(sel);
  }

  /// Adds the teeth, or takes them off when all of them are already picked.
  void _toggleMany(List<int> ids) {
    final sel = List<String>.of(widget.selectedTeeth);
    final strIds = ids.map((e) => '$e').toList();
    if (strIds.every(sel.contains)) {
      sel.removeWhere(strIds.contains);
    } else {
      for (final id in strIds) {
        if (!sel.contains(id)) sel.add(id);
      }
    }
    _emit(sel);
  }

  String? _toothAt(Offset global) {
    for (final e in _keys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      if (box.paintBounds.contains(box.globalToLocal(global))) return e.key;
    }
    return null;
  }

  void _dragAt(Offset global) {
    final id = _toothAt(global);
    if (id == null || _dragSeen.contains(id)) return;
    _dragSeen.add(id);
    _dragAdds ??= !_dragSelection.contains(id);
    if (_dragAdds!) {
      if (!_dragSelection.contains(id)) _dragSelection.add(id);
    } else {
      _dragSelection.remove(id);
    }
    _emit(List.of(_dragSelection));
  }

  String _label(String id) {
    final n = int.tryParse(id) ?? 0;
    if (n >= 51 && n % 10 >= 1 && n % 10 <= 5) return String.fromCharCode(64 + n % 10);
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canDrag = _enabled && widget.isMultiSelect;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _Segment(
              items: [t('بالغ', 'Adult'), t('طفل', 'Child')],
              index: _primary ? 1 : 0,
              onChanged: (i) => setState(() => _primary = i == 1),
            ),
            const Spacer(),
            if (widget.isMultiSelect && widget.selectedTeeth.isNotEmpty && _enabled)
              TextButton.icon(
                onPressed: () => _emit([]),
                icon: const Icon(Icons.close_rounded, size: 18),
                label: Text(t('مسح', 'Clear')),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFFD64545), visualDensity: VisualDensity.compact),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark ? [const Color(0x14FFFFFF), const Color(0x08FFFFFF)] : [const Color(0xFFF7FBFD), const Color(0xFFEAF3F7)],
            ),
          ),
          child: GestureDetector(
            onHorizontalDragStart: canDrag
                ? (d) {
                    _dragAdds = null;
                    _dragSeen.clear();
                    _dragSelection = List.of(widget.selectedTeeth);
                    _dragAt(d.globalPosition);
                  }
                : null,
            onHorizontalDragUpdate: canDrag ? (d) => _dragAt(d.globalPosition) : null,
            onHorizontalDragEnd: canDrag ? (_) => _dragAdds = null : null,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Directionality(
                // Drawn as the dentist faces the patient, whatever the app language.
                textDirection: TextDirection.ltr,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _row(_upper, upper: true),
                    Container(
                      width: _primary ? 420 : 720,
                      height: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Colors.blueGrey.withOpacity(0),
                          Colors.blueGrey.withOpacity(0.35),
                          Colors.blueGrey.withOpacity(0),
                        ]),
                      ),
                    ),
                    _row(_lower, upper: false),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (canDrag) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _QuickChip(label: t('الفك العلوي', 'Upper jaw'), onTap: () => _toggleMany(_upper)),
              _QuickChip(label: t('الفك السفلي', 'Lower jaw'), onTap: () => _toggleMany(_lower)),
              _QuickChip(label: t('كل الأسنان', 'All teeth'), onTap: () => _toggleMany([..._upper, ..._lower])),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              t('اضغط على السن لاختياره، أو اسحب إصبعك على الصف لاختيار عدة أسنان', 'Tap a tooth to pick it, or slide along a row to pick several'),
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(List<int> ids, {required bool upper}) {
    final half = ids.length ~/ 2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: upper ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < ids.length; i++) ...[
          if (i == half) const SizedBox(width: 14),
          _tooth('${ids[i]}', upper: upper),
        ],
      ],
    );
  }

  Widget _tooth(String id, {required bool upper}) {
    final n = int.parse(id);
    final position = n % 10;
    final quadrant = n ~/ 10;
    final primary = quadrant >= 5;
    final mirror = quadrant == 2 || quadrant == 3 || quadrant == 6 || quadrant == 7;
    final size = toothBoxSize(position, isPrimary: primary);
    final selected = widget.selectedTeeth.contains(id);
    final key = _keys.putIfAbsent(id, () => GlobalKey());
    final status = widget.toothStatuses[id] ?? 'healthy';
    final doctor = widget.toothDoctors[id]?.trim() ?? '';
    final hasPhoto = widget.teethWithRadiographs.contains(id);
    final hasPlan = widget.teethWithPlans.contains(id);

    final number = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      height: 34,
      constraints: const BoxConstraints(minWidth: 40),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      margin: const EdgeInsets.symmetric(vertical: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(17),
        gradient: selected ? const LinearGradient(colors: [_teal, _tealLight]) : null,
      ),
      child: Text(
        _label(id),
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: selected ? Colors.white : Colors.blueGrey.shade500),
      ),
    );

    final tooth = RepaintBoundary(
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: CustomPaint(
          painter: RealisticToothPainter(
            position: position,
            isUpper: upper,
            isPrimary: primary,
            mirror: mirror,
            status: status,
            highlight: selected,
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: '${t('سن', 'Tooth')} ${_label(id)}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _enabled ? () => _tap(id) : null,
        child: AnimatedContainer(
          key: key,
          duration: const Duration(milliseconds: 160),
          width: size.width + 4,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected ? _tealLight.withOpacity(0.14) : Colors.transparent,
            border: Border.all(color: selected ? _tealLight.withOpacity(0.7) : Colors.transparent, width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: upper ? [_badges(doctor, hasPhoto, hasPlan), number, tooth] : [tooth, number, _badges(doctor, hasPhoto, hasPlan)],
          ),
        ),
      ),
    );
  }
}

/// Doctor initial, picture and plan marks over a tooth, as on the main chart.
Widget _badges(String doctor, bool hasPhoto, bool hasPlan) {
  return SizedBox(
    height: 30,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (doctor.isNotEmpty) ToothDoctorBadge(name: doctor, size: 28),
        if (hasPhoto) const Padding(padding: EdgeInsets.only(left: 2), child: Icon(Icons.image_rounded, size: 24, color: Color(0xFF2F6FDB))),
        if (hasPlan) const Padding(padding: EdgeInsets.only(left: 2), child: Icon(Icons.assignment_turned_in_rounded, size: 22, color: _teal)),
      ],
    ),
  );
}

/// Round teal badge with the first letter of a doctor's name ("د. علي" shows "ع").
class ToothDoctorBadge extends StatelessWidget {
  final String name;
  final double size;
  const ToothDoctorBadge({super.key, required this.name, this.size = 18});

  static String initial(String name) {
    var n = name.trim();
    for (final prefix in ['د.', 'د ', 'Dr.', 'Dr ', 'dr.', 'dr ']) {
      if (n.startsWith(prefix)) n = n.substring(prefix.length).trim();
    }
    return n.isEmpty ? '?' : n.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
        message: name,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [_teal, _tealLight])),
          child: Text(initial(name), style: TextStyle(color: Colors.white, fontSize: size * 0.55, fontWeight: FontWeight.w900, height: 1.1)),
        ),
      );
}

class _Segment extends StatelessWidget {
  final List<String> items;
  final int index;
  final ValueChanged<int> onChanged;
  const _Segment({required this.items, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: Colors.blueGrey.withOpacity(0.10), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++)
            GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  gradient: i == index ? const LinearGradient(colors: [_teal, _tealLight]) : null,
                ),
                child: Text(items[i], style: TextStyle(fontWeight: FontWeight.w800, color: i == index ? Colors.white : null)),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _QuickChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => ActionChip(
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
      );
}
