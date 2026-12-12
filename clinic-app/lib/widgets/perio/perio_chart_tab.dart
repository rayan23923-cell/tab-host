import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../models/perio_exam.dart';
import '../../utils/widget_capture.dart';
import '../glass_ui.dart';
import 'perio_chart_view.dart';
import 'perio_print.dart';

/// The patient's "Periodontal chart" tab: one exam at a time, the eight measurements of the
/// periodontogram (probing depth, bleeding, gum margin, furcation, mucogingival junction,
/// suppuration, mobility and the attachment level worked out from them) plus plaque, quick
/// entry with a number pad that moves to the next site by itself, earlier exams kept for
/// comparison, a summary, and a printout.
class PerioChartTab extends StatefulWidget {
  final String patientName;
  final List<PerioExam> exams;

  /// Main dental chart statuses (tooth id -> status): missing teeth are skipped, implants drawn.
  final Map<String, String> dentalChart;
  final bool canEdit;
  final bool isArabic;
  final String examinerName;
  final String clinicName;
  final Future<void> Function(PerioExam exam) onSave;
  final Future<void> Function(String examId) onDelete;

  /// How long after the last change an exam is saved (a whole chart is hundreds of taps).
  final Duration saveDelay;

  const PerioChartTab({
    super.key,
    required this.patientName,
    required this.exams,
    required this.dentalChart,
    required this.onSave,
    required this.onDelete,
    this.canEdit = true,
    this.isArabic = true,
    this.examinerName = '',
    this.clinicName = '',
    this.saveDelay = const Duration(milliseconds: 1200),
  });

  @override
  State<PerioChartTab> createState() => PerioChartTabState();
}

class PerioChartTabState extends State<PerioChartTab> {
  PerioExam? _draft;
  bool _dirty = false;
  bool _saving = false;
  Timer? _saveTimer;
  PerioMode _mode = PerioMode.probing;
  PerioCursor? _cursor;
  String? _compareId;
  bool _negative = false;
  double _zoom = 1.0;
  final GlobalKey _chartKey = GlobalKey();
  final TextEditingController _notes = TextEditingController();

  String _t(String ar, String en) => widget.isArabic ? ar : en;

  /// The exam on screen (for tests).
  PerioExam? get currentExam => _draft;

  List<PerioExam> get _exams {
    final list = List<PerioExam>.from(widget.exams);
    if (_draft != null && !list.any((e) => e.id == _draft!.id)) list.add(_draft!);
    list.sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  Set<int> get _chartMissing => {
    for (final e in widget.dentalChart.entries)
      if (e.value == 'missing') int.tryParse(e.key) ?? -1,
  };

  @override
  void initState() {
    super.initState();
    if (widget.exams.isNotEmpty) {
      final sorted = List<PerioExam>.from(widget.exams)..sort((a, b) => a.date.compareTo(b.date));
      _select(sorted.last);
    }
  }

  @override
  void didUpdateWidget(covariant PerioChartTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the open exam in step with changes saved elsewhere, unless this screen has edits of
    // its own still waiting to be saved.
    final d = _draft;
    if (d == null) {
      if (widget.exams.isNotEmpty) {
        final sorted = List<PerioExam>.from(widget.exams)..sort((a, b) => a.date.compareTo(b.date));
        _select(sorted.last);
      }
      return;
    }
    if (_dirty || _saving) return;
    final fresh = widget.exams.where((e) => e.id == d.id).toList();
    if (fresh.isNotEmpty && fresh.first.updatedAt.isAfter(d.updatedAt)) {
      _draft = fresh.first;
      if (_notes.text != fresh.first.notes) _notes.text = fresh.first.notes;
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_dirty && _draft != null) {
      // Leaving the screen: save what is left right away.
      widget.onSave(_draft!);
    }
    _notes.dispose();
    super.dispose();
  }

  void _select(PerioExam exam) {
    _draft = exam;
    _notes.text = exam.notes;
    _cursor = _firstCursor(exam);
    if (_compareId == exam.id) _compareId = null;
  }

  // ------------------------------------------------------------------ saving

  void _change(PerioExam next) {
    setState(() {
      _draft = next;
      _dirty = true;
    });
    _saveTimer?.cancel();
    _saveTimer = Timer(widget.saveDelay, _saveNow);
  }

  Future<void> _saveNow() async {
    _saveTimer?.cancel();
    final exam = _draft;
    if (exam == null || !_dirty) return;
    setState(() {
      _saving = true;
      _dirty = false;
    });
    try {
      await widget.onSave(exam);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _updateTooth(int tooth, PerioTooth Function(PerioTooth t) f) {
    final exam = _draft;
    if (exam == null || !widget.canEdit) return;
    _change(exam.withTooth(tooth, f(exam.tooth(tooth))));
  }

  // ------------------------------------------------------------------ cursor

  bool _missing(PerioExam exam, int tooth) => exam.tooth(tooth).missing || widget.dentalChart['$tooth'] == 'missing';

  /// Entry order, the usual way round the mouth: upper cheek side from the patient's right to
  /// left, upper palate back from left to right, lower tongue side from right to left, lower
  /// cheek side back from left to right.
  List<PerioCursor> _sequence(PerioExam exam, {bool perTooth = false}) {
    final out = <PerioCursor>[];
    void addRow(List<int> teeth, String side, bool leftToRight) {
      final order = leftToRight ? teeth : teeth.reversed.toList();
      for (final t in order) {
        if (_missing(exam, t)) continue;
        if (perTooth) {
          out.add(PerioCursor(t, side, 'C'));
          continue;
        }
        final pts = PerioSites.pointsLeftToRight(t);
        for (final p in leftToRight ? pts : pts.reversed) {
          out.add(PerioCursor(t, side, p));
        }
      }
    }

    addRow(PerioSites.upperTeeth, 'B', true);
    // The palate has no mucogingival junction; mobility is one value per tooth.
    if (_mode != PerioMode.mobility && _mode != PerioMode.mucogingival) addRow(PerioSites.upperTeeth, 'L', false);
    if (_mode != PerioMode.mobility) addRow(PerioSites.lowerTeeth, 'L', true);
    addRow(PerioSites.lowerTeeth, 'B', _mode == PerioMode.mobility);
    return out;
  }

  PerioCursor? _firstCursor(PerioExam exam) {
    final s = _sequence(exam);
    return s.isEmpty ? null : s.first;
  }

  bool get _perToothMode => _mode == PerioMode.mobility || _mode == PerioMode.mucogingival || _mode == PerioMode.furcation;

  void _move(int step) {
    final exam = _draft;
    final c = _cursor;
    if (exam == null) return;
    final seq = _sequence(exam, perTooth: _perToothMode);
    if (seq.isEmpty) return;
    final key = c == null
        ? -1
        : seq.indexWhere((e) => _perToothMode ? (e.tooth == c.tooth && e.side == (_mode == PerioMode.mobility ? 'B' : c.side)) : e == c);
    var next = key == -1 ? 0 : key + step;
    if (next < 0) next = 0;
    if (next > seq.length - 1) next = seq.length - 1;
    setState(() => _cursor = seq[next]);
  }

  // ------------------------------------------------------------------ entry

  void _setMode(PerioMode mode) {
    setState(() {
      _mode = mode;
      _negative = false;
      if (mode == PerioMode.mobility && _cursor != null) _cursor = PerioCursor(_cursor!.tooth, 'B', 'C');
    });
  }

  void onCellTap(PerioCursor c, PerioRow row) {
    if (_draft == null) return;
    PerioMode mode = _mode;
    switch (row) {
      case PerioRow.probing:
        mode = PerioMode.probing;
        break;
      case PerioRow.margin:
        mode = PerioMode.margin;
        break;
      case PerioRow.attachment:
        mode = PerioMode.attachment;
        break;
      case PerioRow.marks:
        if (mode != PerioMode.bleeding && mode != PerioMode.suppuration && mode != PerioMode.plaque) {
          mode = PerioMode.bleeding;
        }
        break;
      case PerioRow.furcation:
        mode = PerioMode.furcation;
        break;
      case PerioRow.mucogingival:
        mode = PerioMode.mucogingival;
        break;
      case PerioRow.mobility:
        mode = PerioMode.mobility;
        break;
    }
    setState(() {
      if (mode != _mode) _negative = false;
      _mode = mode;
      _cursor = c;
    });
    if (row == PerioRow.marks) _toggleMark(c);
    if (row == PerioRow.furcation) _cycleFurcation(c);
  }

  void onToothTap(int tooth, String side) {
    if (_draft == null) return;
    setState(() => _cursor = PerioCursor(tooth, _mode == PerioMode.mobility ? 'B' : side, 'C'));
    if (_mode == PerioMode.furcation) _cycleFurcation(_cursor!);
  }

  Future<void> onToothLongPress(int tooth) async {
    final exam = _draft;
    if (exam == null || !widget.canEdit) return;
    if (widget.dentalChart['$tooth'] == 'missing') {
      _snack(_t('هذا السن مفقود في مخطط الأسنان الرئيسي', 'This tooth is missing on the main dental chart'));
      return;
    }
    final missing = exam.tooth(tooth).missing;
    _updateTooth(tooth, (t) => t.copyWith(missing: !missing));
    _snack(missing
        ? _t('أُعيد السن $tooth إلى الفحص', 'Tooth $tooth is back in the exam')
        : _t('السن $tooth مفقود في هذا الفحص', 'Tooth $tooth marked missing in this exam'));
  }

  void _toggleMark(PerioCursor c) {
    _updateTooth(c.tooth, (t) {
      Set<String> flip(Set<String> s) {
        final n = Set<String>.from(s);
        if (!n.remove(c.site)) n.add(c.site);
        return n;
      }

      switch (_mode) {
        case PerioMode.suppuration:
          return t.copyWith(suppuration: flip(t.suppuration));
        case PerioMode.plaque:
          return t.copyWith(plaque: flip(t.plaque));
        default:
          return t.copyWith(bleeding: flip(t.bleeding));
      }
    });
  }

  void _cycleFurcation(PerioCursor c) {
    final entrances = PerioSites.furcationsOnSide(c.tooth, c.side);
    if (entrances.isEmpty) {
      _snack(_t('لا انشعاب لهذا السن من هذه الجهة', 'This tooth has no furcation on this side'));
      return;
    }
    // Two entrances seen from the palate (mesial and distal): the half that was tapped picks one.
    var e = entrances.first;
    if (entrances.length > 1 && entrances.contains(c.point)) e = c.point;
    _updateTooth(c.tooth, (t) {
      final f = Map<String, int>.from(t.furcation);
      final g = ((f[e] ?? 0) + 1) % 4;
      if (g == 0) {
        f.remove(e);
      } else {
        f[e] = g;
      }
      return t.copyWith(furcation: f);
    });
  }

  /// A number from the pad, for the mode and place on screen; then on to the next place.
  void enterNumber(int value) {
    final c = _cursor;
    if (c == null || _draft == null || !widget.canEdit) return;
    switch (_mode) {
      case PerioMode.probing:
        _updateTooth(c.tooth, (t) => t.copyWith(probing: {...t.probing, c.site: value}));
        _move(1);
        break;
      case PerioMode.margin:
        final v = _negative ? -value : value;
        _updateTooth(c.tooth, (t) => t.copyWith(margin: {...t.margin, c.site: v}));
        setState(() => _negative = false);
        _move(1);
        break;
      case PerioMode.mucogingival:
        _updateTooth(c.tooth, (t) => t.copyWith(mucogingival: {...t.mucogingival, c.side: value}));
        _move(1);
        break;
      case PerioMode.mobility:
        _updateTooth(c.tooth, (t) => t.copyWith(mobility: value < 0 ? 0 : (value > 3 ? 3 : value)));
        _move(1);
        break;
      default:
        break;
    }
  }

  /// Bleeding, pus or plaque at the place on screen, from the pad's yes/no buttons.
  void enterMark(bool present) {
    final c = _cursor;
    if (c == null || _draft == null || !widget.canEdit) return;
    _updateTooth(c.tooth, (t) {
      Set<String> set(Set<String> s) {
        final n = Set<String>.from(s);
        if (present) {
          n.add(c.site);
        } else {
          n.remove(c.site);
        }
        return n;
      }

      switch (_mode) {
        case PerioMode.suppuration:
          return t.copyWith(suppuration: set(t.suppuration));
        case PerioMode.plaque:
          return t.copyWith(plaque: set(t.plaque));
        default:
          return t.copyWith(bleeding: set(t.bleeding));
      }
    });
    _move(1);
  }

  void _clearCurrent() {
    final c = _cursor;
    if (c == null) return;
    _updateTooth(c.tooth, (t) {
      switch (_mode) {
        case PerioMode.probing:
          return t.copyWith(probing: Map.of(t.probing)..remove(c.site));
        case PerioMode.margin:
          return t.copyWith(margin: Map.of(t.margin)..remove(c.site));
        case PerioMode.mucogingival:
          return t.copyWith(mucogingival: Map.of(t.mucogingival)..remove(c.side));
        case PerioMode.mobility:
          return t.copyWith(mobility: 0);
        case PerioMode.furcation:
          return t.copyWith(furcation: const {});
        case PerioMode.bleeding:
          return t.copyWith(bleeding: Set.of(t.bleeding)..remove(c.site));
        case PerioMode.suppuration:
          return t.copyWith(suppuration: Set.of(t.suppuration)..remove(c.site));
        case PerioMode.plaque:
          return t.copyWith(plaque: Set.of(t.plaque)..remove(c.site));
        case PerioMode.attachment:
          return t;
      }
    });
  }

  // ------------------------------------------------------------------ exams

  Future<void> _newExam({required bool fromLast}) async {
    await _saveNow();
    final exams = _exams;
    final base = fromLast && exams.isNotEmpty ? exams.last : null;
    final exam = base != null
        ? base.copyAsNew(examiner: widget.examinerName)
        : PerioExam.create(examiner: widget.examinerName);
    setState(() {
      _select(exam);
      _dirty = true;
    });
    await _saveNow();
  }

  Future<void> _pickDate() async {
    final exam = _draft;
    if (exam == null) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: exam.date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    _change(exam.copyWith(date: DateTime(picked.year, picked.month, picked.day, exam.date.hour, exam.date.minute)));
  }

  Future<void> _delete() async {
    final exam = _draft;
    if (exam == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('حذف الفحص؟', 'Delete this exam?')),
        content: Text(_t(
          'سيُحذف فحص ${_fmt(exam.date)} وكل قياساته من ملف المريض.',
          'The ${_fmt(exam.date)} exam and all its measurements will be removed from the patient record.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('إلغاء', 'Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kGlassRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('حذف', 'Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _saveTimer?.cancel();
    _dirty = false;
    await widget.onDelete(exam.id);
    if (!mounted) return;
    final rest = _exams.where((e) => e.id != exam.id).toList();
    setState(() {
      _draft = null;
      if (_compareId == exam.id) _compareId = null;
      if (rest.isNotEmpty) _select(rest.last);
    });
  }

  Future<void> _print() async {
    final exam = _draft;
    if (exam == null) return;
    await _saveNow();
    final png = await captureBoundaryPng(_chartKey, pixelRatio: 2.5, settle: const Duration(milliseconds: 100));
    if (!mounted) return;
    final compare = _compareExam;
    await printPerioExam(
      context: context,
      clinicName: widget.clinicName,
      patientName: widget.patientName,
      exam: exam,
      stats: exam.stats(missingTeeth: _chartMissing),
      compare: compare,
      compareStats: compare?.stats(missingTeeth: _chartMissing),
      chartPng: png,
      isArabic: widget.isArabic,
    );
  }

  PerioExam? get _compareExam {
    final id = _compareId;
    if (id == null) return null;
    final list = _exams.where((e) => e.id == id).toList();
    return list.isEmpty ? null : list.first;
  }

  String _fmt(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final exam = _draft;
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: GlassBackground(
        child: exam == null ? _empty(context) : _body(context, exam),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GlassCard(
          child: Column(
            children: [
              GlassEmpty(
                icon: Icons.monitor_heart_outlined,
                text: _t(
                  'لا يوجد فحص لدواعم الأسنان بعد.\nسجّل عمق الجيوب والنزف وحافة اللثة والانشعاب والحركة لكل سن.',
                  'No periodontal exam yet.\nRecord pocket depths, bleeding, gum margin, furcation and mobility for each tooth.',
                ),
              ),
              if (widget.canEdit)
                GlassBigButton(
                  icon: Icons.add,
                  label: _t('ابدأ أول فحص', 'Start the first exam'),
                  color: kGlassTeal,
                  onTap: () => _newExam(fromLast: false),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, PerioExam exam) {
    final compare = _compareExam;
    PerioComparison? comparison;
    if (compare != null) {
      comparison = compare.date.isAfter(exam.date)
          ? PerioComparison.between(exam, compare)
          : PerioComparison.between(compare, exam);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _header(context, exam),
        const SizedBox(height: 10),
        _modeBar(context),
        const SizedBox(height: 10),
        _chart(context, exam, compare, comparison),
        const SizedBox(height: 10),
        if (widget.canEdit) _pad(context, exam),
        if (widget.canEdit) const SizedBox(height: 10),
        _legend(context),
        const SizedBox(height: 10),
        _summary(context, exam, compare, comparison),
        const SizedBox(height: 10),
        _notesCard(context, exam),
      ],
    );
  }

  Widget _header(BuildContext context, PerioExam exam) {
    final exams = _exams;
    final index = exams.indexWhere((e) => e.id == exam.id);
    final status = _saving
        ? _t('جارٍ الحفظ…', 'Saving…')
        : (_dirty ? _t('تغييرات لم تُحفظ بعد', 'Unsaved changes') : _t('محفوظ', 'Saved'));
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.monitor_heart_outlined, color: kGlassTeal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t('مخطط دواعم الأسنان', 'Periodontal chart'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
              ),
              GlassChip(
                text: status,
                color: _dirty || _saving ? kGlassOrange : kGlassTeal,
                icon: _dirty || _saving ? Icons.sync : Icons.cloud_done_outlined,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: _t('الفحص السابق', 'Previous exam'),
                onPressed: index > 0
                    ? () async {
                        await _saveNow();
                        setState(() => _select(exams[index - 1]));
                      }
                    : null,
                icon: Icon(widget.isArabic ? Icons.chevron_right : Icons.chevron_left),
              ),
              DropdownButton<String>(
                value: exam.id,
                underline: const SizedBox.shrink(),
                items: [
                  for (var i = 0; i < exams.length; i++)
                    DropdownMenuItem(
                      value: exams[i].id,
                      child: Text(
                        '${_t('فحص', 'Exam')} ${i + 1}/${exams.length} · ${_fmt(exams[i].date)}'
                        '${exams[i].examiner.isNotEmpty ? ' · ${exams[i].examiner}' : ''}',
                      ),
                    ),
                ],
                onChanged: (id) async {
                  if (id == null || id == exam.id) return;
                  await _saveNow();
                  setState(() => _select(exams.firstWhere((e) => e.id == id)));
                },
              ),
              IconButton(
                tooltip: _t('الفحص التالي', 'Next exam'),
                onPressed: index >= 0 && index < exams.length - 1
                    ? () async {
                        await _saveNow();
                        setState(() => _select(exams[index + 1]));
                      }
                    : null,
                icon: Icon(widget.isArabic ? Icons.chevron_left : Icons.chevron_right),
              ),
              if (widget.canEdit)
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(_fmt(exam.date)),
                ),
              if (widget.canEdit)
                PopupMenuButton<bool>(
                  tooltip: _t('فحص جديد', 'New exam'),
                  onSelected: (fromLast) => _newExam(fromLast: fromLast),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: false, child: Text(_t('فحص جديد فارغ', 'New blank exam'))),
                    PopupMenuItem(
                      value: true,
                      child: Text(_t('فحص جديد يبدأ من قيم آخر فحص', 'New exam starting from the last exam')),
                    ),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.add, size: 18, color: Colors.white),
                    backgroundColor: kGlassTeal,
                    label: Text(_t('فحص جديد', 'New exam'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  ),
                ),
              if (exams.length > 1)
                DropdownButton<String?>(
                  value: _compareId,
                  hint: Text(_t('قارن مع فحص آخر', 'Compare with another exam')),
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text(_t('بدون مقارنة', 'No comparison'))),
                    for (final e in exams.where((e) => e.id != exam.id))
                      DropdownMenuItem<String?>(value: e.id, child: Text('${_t('قارن مع', 'Compare with')} ${_fmt(e.date)}')),
                  ],
                  onChanged: (id) => setState(() => _compareId = id),
                ),
              IconButton(
                tooltip: _t('تصغير', 'Zoom out'),
                onPressed: _zoom > 0.6 ? () => setState(() => _zoom = _zoom - 0.15 < 0.55 ? 0.55 : _zoom - 0.15) : null,
                icon: const Icon(Icons.zoom_out),
              ),
              IconButton(
                tooltip: _t('تكبير', 'Zoom in'),
                onPressed: _zoom < 2.0 ? () => setState(() => _zoom = _zoom + 0.15 > 2.0 ? 2.0 : _zoom + 0.15) : null,
                icon: const Icon(Icons.zoom_in),
              ),
              IconButton(
                tooltip: _t('طباعة', 'Print'),
                onPressed: _print,
                icon: const Icon(Icons.print_outlined),
              ),
              if (widget.canEdit)
                IconButton(
                  tooltip: _t('حذف الفحص', 'Delete exam'),
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline, color: kGlassRed),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String modeLabel(PerioMode m) {
    switch (m) {
      case PerioMode.probing:
        return _t('عمق الجيب', 'Probing depth');
      case PerioMode.bleeding:
        return _t('النزف', 'Bleeding');
      case PerioMode.margin:
        return _t('حافة اللثة', 'Gingival margin');
      case PerioMode.furcation:
        return _t('الانشعاب', 'Furcation');
      case PerioMode.mucogingival:
        return _t('الملتقى المخاطي اللثوي', 'Mucogingival junction');
      case PerioMode.suppuration:
        return _t('القيح', 'Suppuration');
      case PerioMode.mobility:
        return _t('الحركة', 'Mobility');
      case PerioMode.attachment:
        return _t('مستوى الارتباط', 'Attachment level');
      case PerioMode.plaque:
        return _t('اللويحة', 'Plaque');
    }
  }

  IconData _modeIcon(PerioMode m) {
    switch (m) {
      case PerioMode.probing:
        return Icons.straighten;
      case PerioMode.bleeding:
        return Icons.water_drop;
      case PerioMode.margin:
        return Icons.show_chart;
      case PerioMode.furcation:
        return Icons.change_history;
      case PerioMode.mucogingival:
        return Icons.horizontal_rule;
      case PerioMode.suppuration:
        return Icons.bubble_chart;
      case PerioMode.mobility:
        return Icons.swap_horiz;
      case PerioMode.attachment:
        return Icons.calculate_outlined;
      case PerioMode.plaque:
        return Icons.grain;
    }
  }

  Color _modeColor(PerioMode m) {
    switch (m) {
      case PerioMode.bleeding:
        return kPerioMargin;
      case PerioMode.margin:
        return kPerioMargin;
      case PerioMode.mucogingival:
        return kPerioMgj;
      case PerioMode.suppuration:
        return kPerioPus;
      case PerioMode.plaque:
        return kPerioPlaque;
      default:
        return kPerioPocket;
    }
  }

  Widget _modeBar(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final m in PerioMode.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                key: ValueKey('perio-mode-${m.name}'),
                selected: _mode == m,
                onSelected: (_) => _setMode(m),
                avatar: Icon(_modeIcon(m), size: 18, color: _mode == m ? Colors.white : _modeColor(m)),
                label: Text(modeLabel(m)),
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: _mode == m ? Colors.white : null,
                ),
                selectedColor: _modeColor(m),
                showCheckmark: false,
              ),
            ),
        ],
      ),
    );
  }

  Widget _chart(BuildContext context, PerioExam exam, PerioExam? compare, PerioComparison? comparison) {
    final chart = RepaintBoundary(
      key: _chartKey,
      child: PerioChartView(
        exam: exam,
        dentalChart: widget.dentalChart,
        mode: _mode,
        cursor: _cursor,
        compareWith: compare,
        comparison: comparison,
        isArabic: widget.isArabic,
        onCellTap: onCellTap,
        onToothTap: onToothTap,
        onToothLongPress: widget.canEdit ? onToothLongPress : null,
      ),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _Zoomed(scale: _zoom, child: chart),
      ),
    );
  }

  Widget _pad(BuildContext context, PerioExam exam) {
    final c = _cursor;
    final where = c == null
        ? _t('اختر موقعاً على المخطط', 'Pick a site on the chart')
        : _placeName(c);
    Widget numbers(int max) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var i = 0; i <= max; i++)
          SizedBox(
            width: 46,
            height: 42,
            child: FilledButton.tonal(
              key: ValueKey('perio-pad-$i'),
              style: FilledButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: c == null ? null : () => enterNumber(i),
              child: Text(
                _mode == PerioMode.mobility ? ['0', 'I', 'II', 'III'][i] : (_negative && i > 0 ? '-$i' : '$i'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ),
          ),
      ],
    );

    Widget content;
    switch (_mode) {
      case PerioMode.probing:
        content = numbers(15);
        break;
      case PerioMode.margin:
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('موجب = انحسار اللثة نحو الجذر، سالب = تضخم اللثة فوق التاج', 'Positive = recession towards the root, negative = enlargement over the crown'),
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                FilterChip(
                  key: const ValueKey('perio-pad-negative'),
                  selected: _negative,
                  label: Text(_t('سالب (−)', 'Negative (−)')),
                  onSelected: (v) => setState(() => _negative = v),
                ),
              ],
            ),
            const SizedBox(height: 6),
            numbers(12),
          ],
        );
        break;
      case PerioMode.mucogingival:
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('المسافة بالمليمتر من حافة اللثة إلى الملتقى المخاطي اللثوي في منتصف السن',
                  'Distance in mm from the gum margin to the mucogingival junction, mid-tooth'),
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 6),
            numbers(12),
          ],
        );
        break;
      case PerioMode.mobility:
        content = numbers(3);
        break;
      case PerioMode.bleeding:
      case PerioMode.suppuration:
      case PerioMode.plaque:
        content = Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              key: const ValueKey('perio-pad-yes'),
              style: FilledButton.styleFrom(backgroundColor: _modeColor(_mode)),
              onPressed: c == null ? null : () => enterMark(true),
              icon: const Icon(Icons.check),
              label: Text(_t('موجود', 'Present')),
            ),
            OutlinedButton.icon(
              key: const ValueKey('perio-pad-no'),
              onPressed: c == null ? null : () => enterMark(false),
              icon: const Icon(Icons.close),
              label: Text(_t('غير موجود', 'Absent')),
            ),
          ],
        );
        break;
      case PerioMode.furcation:
        content = Text(
          _t('اضغط على خانة الانشعاب أو على السن لتغيير الدرجة: لا شيء ← I ← II ← III',
              'Tap the furcation cell or the tooth to change the grade: none → I → II → III'),
          style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
        );
        break;
      case PerioMode.attachment:
        content = Text(
          _t('يُحسب مستوى الارتباط تلقائياً لكل موقع: عمق الجيب + انحسار اللثة.',
              'The attachment level is worked out for each site: probing depth + recession.'),
          style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
        );
        break;
    }

    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(_modeIcon(_mode), color: _modeColor(_mode), size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${modeLabel(_mode)} · $where',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: _t('السابق', 'Previous'),
                onPressed: () => _move(-1),
                icon: Icon(widget.isArabic ? Icons.arrow_forward : Icons.arrow_back),
              ),
              IconButton(
                tooltip: _t('التالي', 'Next'),
                onPressed: () => _move(1),
                icon: Icon(widget.isArabic ? Icons.arrow_back : Icons.arrow_forward),
              ),
              if (_mode != PerioMode.attachment)
                IconButton(
                  tooltip: _t('مسح', 'Clear'),
                  onPressed: c == null ? null : _clearCurrent,
                  icon: const Icon(Icons.backspace_outlined),
                ),
            ],
          ),
          const SizedBox(height: 6),
          content,
        ],
      ),
    );
  }

  String _placeName(PerioCursor c) {
    final upper = PerioSites.isUpper(c.tooth);
    final side = c.side == 'B'
        ? _t('خدي', 'buccal')
        : (upper ? _t('حنكي', 'palatal') : _t('لساني', 'lingual'));
    final perTooth = _perToothMode;
    if (perTooth) {
      return _mode == PerioMode.mobility ? '${_t('السن', 'Tooth')} ${c.tooth}' : '${_t('السن', 'Tooth')} ${c.tooth} · $side';
    }
    final point = {'D': _t('وحشي', 'distal'), 'C': _t('وسط', 'mid'), 'M': _t('إنسي', 'mesial')}[c.point] ?? c.point;
    return '${_t('السن', 'Tooth')} ${c.tooth} · $side · $point';
  }

  Widget _legend(BuildContext context) {
    Widget item(Color color, String text, {bool line = true}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        line
            ? Container(width: 18, height: 3, color: color)
            : Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      ],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item(kPerioMargin, _t('حافة اللثة', 'Gum margin')),
        item(kPerioPocket, _t('قاع الجيب', 'Pocket bottom')),
        item(kPerioMgj, _t('الملتقى المخاطي اللثوي', 'Mucogingival junction')),
        if (_compareId != null) item(Colors.blueGrey, _t('قاع الجيب في الفحص المقارَن', 'Pocket bottom in the compared exam')),
        item(kPerioMargin, _t('نزف', 'Bleeding'), line: false),
        item(kPerioPus, _t('قيح', 'Pus'), line: false),
        item(kPerioPlaque, _t('لويحة', 'Plaque'), line: false),
        Text(_t('ضغطة مطولة على السن: مفقود في هذا الفحص', 'Long-press a tooth: missing in this exam'),
            style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
      ],
    );
  }

  Widget _summary(BuildContext context, PerioExam exam, PerioExam? compare, PerioComparison? comparison) {
    final s = exam.stats(missingTeeth: _chartMissing);
    final p = compare?.stats(missingTeeth: _chartMissing);
    String mm(double? v) => v == null ? '—' : v.toStringAsFixed(1);
    String pct(double v) => '${v.toStringAsFixed(0)}%';

    final rows = <(String, String, String?)>[
      (_t('الأسنان الموجودة', 'Teeth present'), '${s.teethPresent}', p == null ? null : '${p.teethPresent}'),
      (_t('المواقع المقيسة', 'Sites measured'), '${s.sitesMeasured}', p == null ? null : '${p.sitesMeasured}'),
      (_t('متوسط عمق الجيب (مم)', 'Mean probing depth (mm)'), mm(s.meanProbing), p == null ? null : mm(p.meanProbing)),
      (_t('مواقع بعمق 4–5 مم', 'Sites 4–5 mm'), '${s.sitesPd4to5}', p == null ? null : '${p.sitesPd4to5}'),
      (_t('مواقع بعمق 6 مم فأكثر', 'Sites 6 mm or more'), '${s.sitesPd6Plus}', p == null ? null : '${p.sitesPd6Plus}'),
      (_t('نسبة النزف عند السبر', 'Bleeding on probing'), pct(s.bleedingPercent), p == null ? null : pct(p.bleedingPercent)),
      (_t('نسبة اللويحة', 'Plaque'), pct(s.plaquePercent), p == null ? null : pct(p.plaquePercent)),
      (_t('متوسط مستوى الارتباط (مم)', 'Mean attachment level (mm)'), mm(s.meanAttachment), p == null ? null : mm(p.meanAttachment)),
      (_t('أكبر فقد ارتباط (مم)', 'Largest attachment loss (mm)'), '${s.maxAttachment}', p == null ? null : '${p.maxAttachment}'),
      (_t('مواقع فيها قيح', 'Sites with pus'), '${s.suppurationSites}', p == null ? null : '${p.suppurationSites}'),
      (_t('أسنان متحركة', 'Mobile teeth'), '${s.mobileTeeth}', p == null ? null : '${p.mobileTeeth}'),
      (_t('مداخل انشعاب مصابة', 'Furcations involved'), '${s.furcations}', p == null ? null : '${p.furcations}'),
    ];

    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GlassStat(label: _t('النزف', 'Bleeding'), value: pct(s.bleedingPercent), color: kPerioMargin),
              GlassStat(label: _t('اللويحة', 'Plaque'), value: pct(s.plaquePercent), color: kPerioPlaque),
              GlassStat(label: _t('جيوب ≥4 مم', 'Pockets ≥4 mm'), value: '${s.sitesPd4to5 + s.sitesPd6Plus}', color: kPerioPocket),
            ].map((w) => Expanded(child: w)).toList(),
          ),
          const SizedBox(height: 12),
          if (comparison != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  GlassChip(text: '${_t('تحسّن', 'Better')}: ${comparison.improvedSites}', color: kPerioMgj, icon: Icons.trending_down),
                  GlassChip(text: '${_t('ساء', 'Worse')}: ${comparison.worseSites}', color: kPerioMargin, icon: Icons.trending_up),
                  GlassChip(text: '${_t('بلا تغيير', 'Same')}: ${comparison.sameSites}', color: kGlassSlate),
                ],
              ),
            ),
          Table(
            columnWidths: {
              0: const FlexColumnWidth(3),
              1: const FlexColumnWidth(1.3),
              if (p != null) 2: const FlexColumnWidth(1.3),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  const SizedBox.shrink(),
                  _th(_fmt(exam.date)),
                  if (p != null) _th(_fmt(compare!.date)),
                ],
              ),
              for (final r in rows)
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(r.$1, style: const TextStyle(fontSize: 13)),
                    ),
                    _td(r.$2),
                    if (p != null) _td(r.$3 ?? '', muted: true),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _th(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
  );

  Widget _td(String text, {bool muted = false}) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: muted ? Colors.blueGrey : null),
  );

  Widget _notesCard(BuildContext context, PerioExam exam) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: TextField(
        controller: _notes,
        enabled: widget.canEdit,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: _t('ملاحظات الفحص', 'Exam notes'),
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) {
          final d = _draft;
          if (d != null) _change(d.copyWith(notes: v));
        },
      ),
    );
  }
}

/// Scales [child] and takes up the scaled size, so the zoomed chart scrolls and still takes taps.
class _Zoomed extends SingleChildRenderObjectWidget {
  final double scale;
  const _Zoomed({required this.scale, required Widget child}) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderZoomed(scale);

  @override
  void updateRenderObject(BuildContext context, _RenderZoomed renderObject) => renderObject.scale = scale;
}

class _RenderZoomed extends RenderProxyBox {
  _RenderZoomed(this._scale);

  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsLayout();
  }

  Matrix4 get _matrix => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final c = child;
    if (c == null) return constraints.smallest;
    return constraints.constrain(c.getDryLayout(const BoxConstraints()) * _scale);
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(const BoxConstraints(), parentUsesSize: true);
    size = constraints.constrain(c.size * _scale);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    context.pushTransform(needsCompositing, offset, _matrix, (ctx, o) => ctx.paintChild(c, o));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final c = child;
    if (c == null) return false;
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (BoxHitTestResult r, Offset p) => c.hitTest(r, position: p),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_matrix);
  }
}
