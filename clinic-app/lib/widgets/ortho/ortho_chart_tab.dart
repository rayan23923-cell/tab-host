import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../models/ortho_record.dart';
import '../../utils/widget_capture.dart';
import '../chart_focus.dart';
import '../glass_ui.dart';
import 'ortho_chart_view.dart';
import 'ortho_labels.dart';
import 'ortho_print.dart';

/// What a tap on the chart does.
enum OrthoTool { select, bracket, band, wire, chain, coil, elastic, ligature, extraction }

const Color kOrthoPurple = Color(0xFF7E57C2);

/// The patient's "Orthodontics" tab: a log of visits, each one a picture of everything on the
/// teeth that day (brackets, bands, arch wires, chains, springs, elastics, ties, planned
/// extractions), with what changed since the visit before written out by itself, notes with #
/// tooth tags, a star for important visits, and a printout.
class OrthoChartTab extends StatefulWidget {
  final String patientName;
  final OrthoRecord record;
  final Map<String, String> dentalChart;
  final List<String> primaryTeeth;
  final bool canEdit;
  final bool isArabic;
  final String doctorName;
  final String clinicName;
  final Future<void> Function(OrthoVisit visit) onSave;
  final Future<void> Function(String visitId) onDelete;
  final Duration saveDelay;

  const OrthoChartTab({
    super.key,
    required this.patientName,
    required this.record,
    required this.onSave,
    required this.onDelete,
    this.dentalChart = const {},
    this.primaryTeeth = const [],
    this.canEdit = true,
    this.isArabic = true,
    this.doctorName = '',
    this.clinicName = '',
    this.saveDelay = const Duration(milliseconds: 1200),
  });

  @override
  State<OrthoChartTab> createState() => OrthoChartTabState();
}

class OrthoChartTabState extends State<OrthoChartTab> {
  OrthoVisit? _draft;
  bool _dirty = false;
  bool _saving = false;
  Timer? _saveTimer;
  final List<String> _deleted = [];

  /// Visits changed on this screen, kept until the patient record handed in catches up with them.
  final Map<String, OrthoVisit> _local = {};

  OrthoTool _tool = OrthoTool.select;
  final List<int> _pending = [];
  String _bracketMaterial = 'metal';
  String _chainColor = 'grey';
  String _coilKind = 'open';
  String _elasticKind = OrthoElastic.class2;
  String _elasticColor = 'orange';
  String _elasticSize = '3/16';
  String _elasticForce = 'medium';
  String _wireMaterial = 'niti';
  String _wireSection = 'round';
  String _wireSize = '0.014';

  bool _showGrid = false;
  final Set<OrthoLayer> _hidden = {};
  double _zoom = 1.0;
  final GlobalKey _chartKey = GlobalKey();
  final TextEditingController _notes = TextEditingController();
  final FocusNode _notesFocus = FocusNode();

  // full screen: the chart on a page of its own, with the tools in a panel beside it
  final ValueNotifier<int> _focusTick = ValueNotifier(0);
  final GlobalKey _focusChartKey = GlobalKey();
  final FocusNode _focusNotesFocus = FocusNode();
  bool _focusOpen = false;
  bool _focusPanel = true;
  bool _autoFit = true;
  Size? _fittedArea;

  // outside full screen: fitted to the width until zoomed by hand
  bool _userZoomed = false;
  double? _fittedWidth;

  /// Whether the chart is open on its own full-screen page (for tests).
  bool get isFullscreen => _focusOpen;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _focusTick.value++; // the full-screen page shows the same state
  }

  FocusNode get _activeNotesFocus => _focusOpen ? _focusNotesFocus : _notesFocus;

  String _t(String ar, String en) => widget.isArabic ? ar : en;
  OrthoLabels get _l => OrthoLabels(widget.isArabic);

  /// The visit on screen (for tests).
  OrthoVisit? get currentVisit => _draft;
  OrthoTool get tool => _tool;

  List<OrthoVisit> get _visits {
    final byId = <String, OrthoVisit>{for (final v in widget.record.visits) v.id: v};
    for (final v in _local.values) {
      final r = byId[v.id];
      if (r == null || !r.updatedAt.isAfter(v.updatedAt)) byId[v.id] = v;
    }
    final d = _draft;
    if (d != null) byId[d.id] = d;
    final list = byId.values.where((v) => !_deleted.contains(v.id)).toList();
    list.sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  OrthoRecord get _record => OrthoRecord(visits: _visits);

  @override
  void initState() {
    super.initState();
    final sorted = widget.record.sortedVisits;
    if (sorted.isNotEmpty) _select(sorted.last);
  }

  @override
  void didUpdateWidget(covariant OrthoChartTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final d = _draft;
    if (d == null) {
      final sorted = widget.record.sortedVisits.where((v) => !_deleted.contains(v.id)).toList();
      if (sorted.isNotEmpty) _select(sorted.last);
      return;
    }
    if (_dirty || _saving) return;
    final fresh = widget.record.visits.where((v) => v.id == d.id).toList();
    if (fresh.isNotEmpty && fresh.first.updatedAt.isAfter(d.updatedAt)) {
      _draft = fresh.first;
      if (_notes.text != fresh.first.notes) _notes.text = fresh.first.notes;
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_dirty && _draft != null) widget.onSave(_draft!);
    _notes.dispose();
    _notesFocus.dispose();
    _focusNotesFocus.dispose();
    _focusTick.dispose();
    super.dispose();
  }

  void _select(OrthoVisit v) {
    _draft = v;
    _notes.text = v.notes;
    _pending.clear();
  }

  // ------------------------------------------------------------------ saving

  void _change(OrthoVisit next) {
    if (!widget.canEdit) return;
    setState(() {
      _draft = next;
      _local[next.id] = next;
      _dirty = true;
    });
    _saveTimer?.cancel();
    _saveTimer = Timer(widget.saveDelay, _saveNow);
  }

  Future<void> _saveNow() async {
    _saveTimer?.cancel();
    final v = _draft;
    if (v == null || !_dirty) return;
    setState(() {
      _saving = true;
      _dirty = false;
    });
    try {
      await widget.onSave(v);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _go(OrthoVisit v) async {
    await _saveNow();
    if (!mounted) return;
    setState(() => _select(v));
  }

  Future<void> newVisit() async {
    await _saveNow();
    final visits = _visits;
    final last = visits.isEmpty ? null : visits.last;
    final now = DateTime.now();
    // A new visit is dated after the last one, so it always comes last in the log.
    final date = last != null && !now.isAfter(last.date) ? last.date.add(const Duration(minutes: 1)) : now;
    final v = last == null
        ? OrthoVisit.create(doctor: widget.doctorName, date: date)
        : last.copyAsNew(doctor: widget.doctorName, date: date);
    setState(() => _select(v));
    _change(v);
    await _saveNow();
  }

  Future<void> _delete() async {
    final v = _draft;
    if (v == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('حذف الزيارة؟', 'Delete this visit?')),
        content: Text(_t(
          'ستُحذف زيارة ${_fmt(v.date)} وكل ما سُجّل فيها من ملف المريض.',
          'The ${_fmt(v.date)} visit and everything recorded in it will be removed from the patient record.',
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
    _deleted.add(v.id);
    await widget.onDelete(v.id);
    if (!mounted) return;
    final rest = _visits.where((e) => e.id != v.id).toList();
    setState(() {
      _draft = null;
      if (rest.isNotEmpty) _select(rest.last);
    });
  }

  Future<void> _pickDate() async {
    final v = _draft;
    if (v == null) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: v.date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    _change(v.copyWith(date: DateTime(picked.year, picked.month, picked.day, v.date.hour, v.date.minute)));
  }

  // ------------------------------------------------------------------ chart actions

  void selectTool(OrthoTool t) => setState(() {
    _tool = t;
    _pending.clear();
  });

  OrthoItem _newItem(String type, List<int> teeth, Map<String, String> props) =>
      OrthoItem(id: newOrthoId(), type: type, teeth: teeth, props: props);

  bool _sameJaw(int a, int b) => OrthoTeeth.isUpper(a) == OrthoTeeth.isUpper(b);

  /// A tap on a tooth with the current tool.
  void tapTooth(int tooth) {
    final v = _draft;
    if (v == null) return;
    if (_tool == OrthoTool.select || !widget.canEdit) {
      _toothSheet(tooth);
      return;
    }
    switch (_tool) {
      case OrthoTool.bracket:
      case OrthoTool.band:
      case OrthoTool.extraction:
        final type = _tool == OrthoTool.bracket
            ? OrthoItemType.bracket
            : (_tool == OrthoTool.band ? OrthoItemType.band : OrthoItemType.extraction);
        final props = _tool == OrthoTool.bracket ? {'material': _bracketMaterial} : <String, String>{};
        final existing = v.items.where((i) => i.type == type && i.teeth.first == tooth).toList();
        if (existing.isNotEmpty && existing.first.sameAs(_newItem(type, [tooth], props))) {
          // Tapping the same thing again takes it off.
          _change(v.withoutItem(existing.first.id));
        } else {
          _change(v.withItem(_newItem(type, [tooth], props)));
        }
        break;
      case OrthoTool.elastic:
        setState(() => _pending.add(tooth));
        if (_pending.length >= OrthoElastic.teethNeeded(_elasticKind)) {
          final teeth = List<int>.from(_pending);
          setState(() => _pending.clear());
          _change(v.withItem(_newItem(OrthoItemType.elastic, teeth, {
            'kind': _elasticKind,
            'color': _elasticColor,
            'size': _elasticSize,
            'force': _elasticForce,
          })));
        }
        break;
      default:
        // Two-tooth tools: first tap marks the start, second tap the end.
        if (_pending.isEmpty || !_sameJaw(_pending.first, tooth)) {
          setState(() => _pending
            ..clear()
            ..add(tooth));
        } else {
          final from = _pending.first;
          setState(() => _pending.clear());
          dragTeeth(from, tooth);
        }
    }
  }

  /// A finger drawn from one tooth to another (or two taps) with a two-tooth tool.
  void dragTeeth(int from, int to) {
    final v = _draft;
    if (v == null || !widget.canEdit) return;
    if (!_sameJaw(from, to)) {
      _snack(_t('اختر سنّين في نفس الفك', 'Pick two teeth on the same jaw'));
      return;
    }
    switch (_tool) {
      case OrthoTool.wire:
        _change(v.withWire(
          OrthoTeeth.isUpper(from),
          OrthoWire(material: _wireMaterial, section: _wireSection, size: _wireSize, from: from, to: to),
        ));
        break;
      case OrthoTool.chain:
        if (from == to) return;
        _change(v.withItem(_newItem(OrthoItemType.chain, [from, to], {'color': _chainColor})));
        break;
      case OrthoTool.coil:
        if (from == to) return;
        _change(v.withItem(_newItem(OrthoItemType.coil, [from, to], {'kind': _coilKind})));
        break;
      case OrthoTool.ligature:
        if (from == to) return;
        _change(v.withItem(_newItem(OrthoItemType.ligature, [from, to], const {})));
        break;
      default:
        break;
    }
  }

  /// Long press: tag the tooth in the notes (#13).
  void tagTooth(int tooth) {
    final v = _draft;
    if (v == null || !widget.canEdit) return;
    if (v.taggedTeeth.contains(tooth)) {
      _activeNotesFocus.requestFocus();
      return;
    }
    final text = _notes.text;
    final next = '${text.isEmpty || text.endsWith('\n') || text.endsWith(' ') ? text : '$text '}#$tooth ';
    _notes.text = next;
    _notes.selection = TextSelection.collapsed(offset: next.length);
    _change(v.copyWith(notes: next));
    _activeNotesFocus.requestFocus();
  }

  Future<void> _toothSheet(int tooth) async {
    final v = _draft;
    if (v == null) return;
    final upper = OrthoTeeth.isUpper(tooth);
    final wire = v.wire(upper);
    final row = upper ? OrthoTeeth.upper(v.dentition) : OrthoTeeth.lower(v.dentition);
    final onWire = wire != null && OrthoTeeth.span(row, wire.from, wire.to).contains(tooth);
    final items = v.itemsOn(tooth);
    final tagged = v.taggedTeeth.contains(tooth);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Directionality(
        textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('${_t('السن', 'Tooth')} $tooth', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              if (items.isEmpty && !onWire)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_t('لا شيء على هذا السن في هذه الزيارة.', 'Nothing on this tooth at this visit.')),
                ),
              if (onWire)
                ListTile(
                  leading: Icon(Icons.timeline, color: orthoWireColor(wire!.material)),
                  title: Text(_l.wire(wire!)),
                  subtitle: Text(_l.teeth('wire', [wire!.from, wire!.to])),
                  trailing: widget.canEdit ? const Icon(Icons.edit_outlined) : null,
                  onTap: widget.canEdit
                      ? () {
                          Navigator.pop(ctx);
                          editWire(upper);
                        }
                      : null,
                ),
              for (final i in items)
                ListTile(
                  leading: Icon(_toolIcon(_toolOf(i.type)), color: kOrthoPurple),
                  title: Text(_l.item(i)),
                  subtitle: Text(_l.teeth(i.type, i.teeth)),
                  trailing: widget.canEdit ? const Icon(Icons.edit_outlined) : null,
                  onTap: widget.canEdit
                      ? () {
                          Navigator.pop(ctx);
                          _editItem(i);
                        }
                      : null,
                ),
              if (tagged)
                ListTile(
                  leading: const Icon(Icons.tag, color: Color(0xFFC89B00)),
                  title: Text(_noteAbout(v.notes, tooth)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _activeNotesFocus.requestFocus();
                  },
                ),
              if (widget.canEdit && !tagged)
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    tagTooth(tooth);
                  },
                  icon: const Icon(Icons.tag),
                  label: Text(_t('أضف ملاحظة على هذا السن', 'Add a note on this tooth')),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The note line that mentions a tagged tooth.
  String _noteAbout(String notes, int tooth) {
    for (final line in notes.split('\n')) {
      if (OrthoVisit.tagsIn(line).contains(tooth)) return line.trim();
    }
    return '#$tooth';
  }

  OrthoTool _toolOf(String type) {
    switch (type) {
      case OrthoItemType.bracket:
        return OrthoTool.bracket;
      case OrthoItemType.band:
        return OrthoTool.band;
      case OrthoItemType.chain:
        return OrthoTool.chain;
      case OrthoItemType.coil:
        return OrthoTool.coil;
      case OrthoItemType.elastic:
        return OrthoTool.elastic;
      case OrthoItemType.ligature:
        return OrthoTool.ligature;
      default:
        return OrthoTool.extraction;
    }
  }

  Future<void> _editItem(OrthoItem item) async {
    final props = Map<String, String>.from(item.props);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          Widget choice(String key, List<String> values, String Function(String) label) => Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final val in values)
                ChoiceChip(
                  label: Text(label(val)),
                  selected: props[key] == val,
                  onSelected: (_) => setLocal(() => props[key] = val),
                ),
            ],
          );
          final fields = <Widget>[];
          switch (item.type) {
            case OrthoItemType.bracket:
              fields.add(choice('material', const ['metal', 'ceramic', 'self_ligating'], _l.bracketMaterial));
              fields.add(SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('مع خطاف', 'With hook')),
                value: props['hook'] == 'yes',
                onChanged: (on) => setLocal(() => on ? props['hook'] = 'yes' : props.remove('hook')),
              ));
              break;
            case OrthoItemType.chain:
              fields.add(choice('color', kOrthoColors.keys.toList(), _l.color));
              break;
            case OrthoItemType.coil:
              fields.add(choice('kind', const ['open', 'closed'], (k) => k == 'closed' ? _t('مغلق', 'Closed') : _t('مفتوح', 'Open')));
              break;
            case OrthoItemType.elastic:
              fields.add(choice('color', kOrthoColors.keys.toList(), _l.color));
              fields.add(const SizedBox(height: 8));
              fields.add(choice('size', const ['1/8', '3/16', '1/4', '5/16', '3/8'], (s) => '$s"'));
              fields.add(const SizedBox(height: 8));
              fields.add(choice('force', const ['light', 'medium', 'heavy'], _l.force));
              break;
          }
          return Directionality(
            textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: AlertDialog(
              title: Text('${_l.typeName(item.type)} · ${_l.teeth(item.type, item.teeth)}'),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: fields),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                  child: Text(_t('إزالة', 'Remove'), style: const TextStyle(color: kGlassRed)),
                ),
                TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('إلغاء', 'Cancel'))),
                if (fields.isNotEmpty)
                  FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(_t('حفظ', 'Save'))),
              ],
            ),
          );
        },
      ),
    );
    final v = _draft;
    if (v == null) return;
    if (result == 'delete') _change(v.withoutItem(item.id));
    if (result == 'save') {
      _change(v.copyWith(items: [for (final i in v.items) i.id == item.id ? i.copyWith(props: props) : i]));
    }
  }

  /// Edit or remove the arch wire of a jaw (or put one on from the first to the last bracket).
  Future<void> editWire(bool upper) async {
    final v = _draft;
    if (v == null || !widget.canEdit) return;
    final row = upper ? OrthoTeeth.upper(v.dentition) : OrthoTeeth.lower(v.dentition);
    final current = v.wire(upper);
    var material = current?.material ?? _wireMaterial;
    var section = current?.section ?? _wireSection;
    var size = current?.size ?? _wireSize;
    // Without a wire yet: run it across the teeth that have a bracket or band on this jaw.
    final fixed = [
      for (final t in row)
        if (v.items.any((i) => i.teeth.first == t && (i.type == OrthoItemType.bracket || i.type == OrthoItemType.band))) t,
    ];
    var from = current?.from ?? (fixed.isNotEmpty ? fixed.first : row.first);
    var to = current?.to ?? (fixed.isNotEmpty ? fixed.last : row.last);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final sizes = OrthoWire.sizes[section] ?? const <String>[];
          if (!sizes.contains(size) && sizes.isNotEmpty) size = sizes.first;
          Widget teethPicker(String label, int value, ValueChanged<int> onChanged) => Row(
            children: [
              Expanded(child: Text(label)),
              DropdownButton<int>(
                value: value,
                items: [for (final t in row) DropdownMenuItem(value: t, child: Text('$t'))],
                onChanged: (t) {
                  if (t != null) setLocal(() => onChanged(t));
                },
              ),
            ],
          );
          return Directionality(
            textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: AlertDialog(
              title: Text(_t('السلك ${_l.jaw(upper)}', '${upper ? 'Upper' : 'Lower'} arch wire')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_t('المادة', 'Material'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final m in OrthoWire.materials)
                        ChoiceChip(
                          label: Text(orthoWireMaterialName(m, isArabic: widget.isArabic)),
                          selected: material == m,
                          onSelected: (_) => setLocal(() => material = m),
                        ),
                    ]),
                    const SizedBox(height: 10),
                    Text(_t('المقطع', 'Section'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final s in OrthoWire.sections)
                        ChoiceChip(
                          label: Text(orthoWireSectionName(s, isArabic: widget.isArabic)),
                          selected: section == s,
                          onSelected: (_) => setLocal(() => section = s),
                        ),
                    ]),
                    const SizedBox(height: 10),
                    Text(_t('القياس (إنش)', 'Size (inch)'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final s in sizes)
                        ChoiceChip(label: Text(s), selected: size == s, onSelected: (_) => setLocal(() => size = s)),
                    ]),
                    const SizedBox(height: 10),
                    teethPicker(_t('من السن', 'From tooth'), from, (t) => from = t),
                    teethPicker(_t('إلى السن', 'To tooth'), to, (t) => to = t),
                  ],
                ),
              ),
              actions: [
                if (current != null)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, 'delete'),
                    child: Text(_t('إزالة السلك', 'Remove wire'), style: const TextStyle(color: kGlassRed)),
                  ),
                TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('إلغاء', 'Cancel'))),
                FilledButton(
                  key: const ValueKey('ortho-wire-save'),
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  child: Text(_t('حفظ', 'Save')),
                ),
              ],
            ),
          );
        },
      ),
    );
    final now = _draft;
    if (now == null) return;
    if (result == 'delete') _change(now.withWire(upper, null));
    if (result == 'save') {
      setState(() {
        _wireMaterial = material;
        _wireSection = section;
        _wireSize = size;
      });
      _change(now.withWire(upper, OrthoWire(material: material, section: section, size: size, from: from, to: to)));
    }
  }

  // ------------------------------------------------------------------ printing

  Future<Uint8List?> _capture() => captureBoundaryPng(_focusOpen ? _focusChartKey : _chartKey, pixelRatio: 2.5, settle: const Duration(milliseconds: 100));

  OrthoPrintPage _page(OrthoVisit v, Uint8List? png, int index, int count) => OrthoPrintPage(
    visit: v,
    index: index,
    count: count,
    chartPng: png,
    upperWire: v.upperWire == null ? null : _l.wire(v.upperWire!),
    lowerWire: v.lowerWire == null ? null : _l.wire(v.lowerWire!),
    log: [for (final e in OrthoLog.between(_record.previousOf(v), v)) _l.logLine(e)],
  );

  Future<void> _print({required bool all}) async {
    final v = _draft;
    if (v == null) return;
    await _saveNow();
    final visits = _visits;
    final pages = <OrthoPrintPage>[];
    if (!all) {
      pages.add(_page(v, await _capture(), visits.indexWhere((e) => e.id == v.id) + 1, visits.length));
    } else {
      // Show each visit in turn to take its picture, then come back to the one on screen.
      for (var i = 0; i < visits.length; i++) {
        if (!mounted) return;
        setState(() => _draft = visits[i]);
        await WidgetsBinding.instance.endOfFrame;
        pages.add(_page(visits[i], await _capture(), i + 1, visits.length));
      }
      if (!mounted) return;
      setState(() => _draft = v);
    }
    if (!mounted) return;
    await printOrthoVisits(
      context: context,
      clinicName: widget.clinicName,
      patientName: widget.patientName,
      pages: pages,
      isArabic: widget.isArabic,
    );
  }

  String _fmt(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final v = _draft;
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: GlassBackground(
        child: v == null ? _empty(context) : (_focusOpen ? _focusPlaceholder(context) : _body(context, v)),
      ),
    );
  }

  // ------------------------------------------------------------------ full screen

  /// Opens the chart alone on the screen, fitted so no scrolling is needed, with
  /// the tools in a panel beside it (or under it when the screen stands up).
  Future<void> openFullscreen() async {
    if (_focusOpen || _draft == null) return;
    final before = _zoom;
    setState(() {
      _focusOpen = true;
      _autoFit = true;
      _fittedArea = null;
    });
    await openChartFocus(context, listenable: _focusTick, builder: _focusPage);
    if (!mounted) return;
    setState(() {
      _focusOpen = false;
      _zoom = before;
    });
  }

  Widget _focusPlaceholder(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GlassCard(
          child: GlassEmpty(icon: Icons.fullscreen_rounded, text: _t('المخطط مفتوح بملء الشاشة.', 'The chart is open in full screen.')),
        ),
      ],
    );
  }

  void _zoomBy(double step) => setState(() {
        _autoFit = false;
        _zoom = (_zoom + step).clamp(0.3, 2.0).toDouble();
      });

  void _fitNow() => setState(() {
        _autoFit = true;
        _fittedArea = null;
      });

  /// Fits the chart to [area] once after the page opens, turns or the panel is shown or hidden.
  void _maybeFit(Size area) {
    if (!_autoFit || _fittedArea == area) return;
    _fittedArea = area;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final natural = _focusChartKey.currentContext?.size;
      if (!mounted || natural == null) {
        _fittedArea = null;
        return;
      }
      final z = chartFitZoom(natural, area, min: 0.3, max: 2.0);
      if ((z - _zoom).abs() > 0.005) setState(() => _zoom = z);
    });
  }

  Widget _focusPage(BuildContext ctx) {
    final v = _draft;
    if (v == null) return const SizedBox.shrink();
    final visits = _visits;
    final index = visits.indexWhere((e) => e.id == v.id);
    final rail = ChartFocusRail(
      children: [
        ChartRailButton(
          key: const ValueKey('ortho-focus-exit'),
          icon: Icons.fullscreen_exit_rounded,
          tooltip: _t('خروج من ملء الشاشة', 'Exit full screen'),
          onPressed: () => Navigator.of(ctx).maybePop(),
        ),
        if (chartFocusCanRotate)
          ChartRailButton(
            icon: Icons.screen_rotation_alt_rounded,
            tooltip: _t('تدوير الشاشة', 'Rotate screen'),
            onPressed: () => rotateChartFocus(ctx),
          ),
        ChartRailButton(
          key: const ValueKey('ortho-focus-panel'),
          icon: Icons.tune_rounded,
          tooltip: _focusPanel ? _t('إخفاء الأدوات', 'Hide tools') : _t('إظهار الأدوات', 'Show tools'),
          selected: _focusPanel,
          color: kOrthoPurple,
          onPressed: () => setState(() {
            _focusPanel = !_focusPanel;
            _autoFit = true;
          }),
        ),
        const ChartRailDivider(),
        ChartRailButton(
          icon: Icons.zoom_in,
          tooltip: _t('تكبير', 'Zoom in'),
          onPressed: _zoom < 2.0 ? () => _zoomBy(0.15) : null,
        ),
        ChartRailLabel('${(_zoom * 100).round()}%', onTap: _fitNow),
        ChartRailButton(
          icon: Icons.zoom_out,
          tooltip: _t('تصغير', 'Zoom out'),
          onPressed: _zoom > 0.31 ? () => _zoomBy(-0.15) : null,
        ),
        ChartRailButton(
          key: const ValueKey('ortho-focus-fit'),
          icon: Icons.fit_screen_outlined,
          tooltip: _t('كل الأسنان بالشاشة', 'Fit all teeth'),
          onPressed: _fitNow,
        ),
        const ChartRailDivider(),
        ChartRailButton(
          icon: widget.isArabic ? Icons.chevron_right : Icons.chevron_left,
          tooltip: _t('الزيارة السابقة', 'Previous visit'),
          onPressed: index > 0 ? () => _go(visits[index - 1]) : null,
        ),
        ChartRailLabel('${index + 1}/${visits.length}'),
        ChartRailButton(
          icon: widget.isArabic ? Icons.chevron_left : Icons.chevron_right,
          tooltip: _t('الزيارة التالية', 'Next visit'),
          onPressed: index < visits.length - 1 ? () => _go(visits[index + 1]) : null,
        ),
      ],
    );
    final panel = _focusPanel
        ? ListView(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 16),
            children: [
              _header(context, v),
              const SizedBox(height: 8),
              _toolBar(context, v),
              const SizedBox(height: 8),
              if (widget.canEdit && _toolOptions(() {}) != null) ...[
                GlassCard(padding: const EdgeInsets.all(10), child: _toolOptions(() {})!),
                const SizedBox(height: 8),
              ],
              _logCard(context, v),
              const SizedBox(height: 8),
              _notesCard(context, v, focus: _focusNotesFocus),
            ],
          )
        : null;
    final chart = LayoutBuilder(
      builder: (_, c) {
        _maybeFit(Size(c.maxWidth, c.maxHeight));
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(8),
                child: _Zoomed(scale: _zoom, child: _chartView(v, _focusChartKey)),
              ),
            ),
          ),
        );
      },
    );
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: GlassBackground(child: ChartFocusLayout(rail: rail, panel: panel, chart: chart)),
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
                icon: Icons.linear_scale,
                text: _t(
                  'لا توجد زيارات تقويم بعد.\nسجّل في كل زيارة الحاصرات والأطواق والأسلاك والمطاط على الأسنان.',
                  'No orthodontic visits yet.\nRecord the brackets, bands, wires and elastics on the teeth at each visit.',
                ),
              ),
              if (widget.canEdit)
                GlassBigButton(
                  icon: Icons.add,
                  label: _t('ابدأ أول زيارة', 'Start the first visit'),
                  color: kOrthoPurple,
                  onTap: newVisit,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The header, the tools and the chart stay in place; the visits, the log and the notes
  /// scroll under them. On a short screen everything scrolls together.
  Widget _body(BuildContext context, OrthoVisit v) {
    return LayoutBuilder(
      builder: (context, c) {
        final top = <Widget>[
          _header(context, v),
          const SizedBox(height: 6),
          _toolBar(context, v),
          const SizedBox(height: 6),
        ];
        final rest = <Widget>[
          _timeline(context, v),
          const SizedBox(height: 10),
          _logCard(context, v),
          const SizedBox(height: 10),
          _notesCard(context, v),
        ];
        if (c.maxHeight < 560) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 24),
            children: [...top, _chart(context, v, c.maxWidth - 20), const SizedBox(height: 10), ...rest],
          );
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: Column(mainAxisSize: MainAxisSize.min, children: top),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: c.maxHeight * 0.5),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: _chart(context, v, c.maxWidth - 20),
              ),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(10, 10, 10, 24), children: rest),
            ),
          ],
        );
      },
    );
  }

  Widget _header(BuildContext context, OrthoVisit v) {
    final visits = _visits;
    final index = visits.indexWhere((e) => e.id == v.id);
    final status = _saving
        ? _t('جارٍ الحفظ…', 'Saving…')
        : (_dirty ? _t('تغييرات لم تُحفظ بعد', 'Unsaved changes') : _t('محفوظ', 'Saved'));
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: _t('الزيارة السابقة', 'Previous visit'),
            visualDensity: VisualDensity.compact,
            onPressed: index > 0 ? () => _go(visits[index - 1]) : null,
            icon: Icon(widget.isArabic ? Icons.chevron_right : Icons.chevron_left),
          ),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_t('الزيارة', 'Visit')} ${index + 1} ${_t('من', 'of')} ${visits.length}',
                  key: const ValueKey('ortho-visit-title'),
                  maxLines: 1,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
                InkWell(
                  onTap: widget.canEdit ? _pickDate : null,
                  child: Text(
                    '${_fmt(v.date)}${v.doctor.isNotEmpty ? ' · ${_t('د.', 'Dr.')} ${v.doctor}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _t('الزيارة التالية', 'Next visit'),
            visualDensity: VisualDensity.compact,
            onPressed: index >= 0 && index < visits.length - 1 ? () => _go(visits[index + 1]) : null,
            icon: Icon(widget.isArabic ? Icons.chevron_left : Icons.chevron_right),
          ),
          const Spacer(),
          Tooltip(
            message: status,
            child: Icon(
              _dirty || _saving ? Icons.sync : Icons.cloud_done_outlined,
              size: 20,
              color: _dirty || _saving ? kGlassOrange : kGlassTeal,
            ),
          ),
          IconButton(
            key: const ValueKey('ortho-star'),
            tooltip: _t('زيارة مهمة', 'Important visit'),
            visualDensity: VisualDensity.compact,
            onPressed: widget.canEdit ? () => _change(v.copyWith(starred: !v.starred)) : null,
            icon: Icon(v.starred ? Icons.star : Icons.star_border, color: const Color(0xFFF5B400)),
          ),
          if (widget.canEdit)
            IconButton(
              key: const ValueKey('ortho-new-visit'),
              tooltip: _t('زيارة جديدة', 'New visit'),
              visualDensity: VisualDensity.compact,
              onPressed: newVisit,
              icon: const Icon(Icons.add_circle, color: kOrthoPurple),
            ),
          PopupMenuButton<String>(
            key: const ValueKey('ortho-more'),
            tooltip: _t('المزيد', 'More'),
            onSelected: (a) {
              switch (a) {
                case 'date':
                  _pickDate();
                  break;
                case 'print':
                  _print(all: false);
                  break;
                case 'print_all':
                  _print(all: true);
                  break;
                case 'delete':
                  _delete();
                  break;
              }
            },
            itemBuilder: (_) => [
              if (widget.canEdit)
                PopupMenuItem(value: 'date', child: ListTile(leading: const Icon(Icons.event), title: Text(_t('تغيير التاريخ', 'Change date')))),
              PopupMenuItem(value: 'print', child: ListTile(leading: const Icon(Icons.print_outlined), title: Text(_t('طباعة هذه الزيارة', 'Print this visit')))),
              PopupMenuItem(value: 'print_all', child: ListTile(leading: const Icon(Icons.print), title: Text(_t('طباعة كل الزيارات', 'Print all visits')))),
              if (widget.canEdit)
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(leading: const Icon(Icons.delete_outline, color: kGlassRed), title: Text(_t('حذف الزيارة', 'Delete visit'))),
                ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _toolIcon(OrthoTool t) {
    switch (t) {
      case OrthoTool.select:
        return Icons.touch_app_outlined;
      case OrthoTool.bracket:
        return Icons.crop_square;
      case OrthoTool.band:
        return Icons.radio_button_unchecked;
      case OrthoTool.wire:
        return Icons.timeline;
      case OrthoTool.chain:
        return Icons.link;
      case OrthoTool.coil:
        return Icons.waves;
      case OrthoTool.elastic:
        return Icons.change_history;
      case OrthoTool.ligature:
        return Icons.gesture;
      case OrthoTool.extraction:
        return Icons.close;
    }
  }

  String toolLabel(OrthoTool t) {
    switch (t) {
      case OrthoTool.select:
        return _t('عرض وتعديل', 'View and edit');
      case OrthoTool.bracket:
        return _t('حاصرة', 'Bracket');
      case OrthoTool.band:
        return _t('طوق', 'Band');
      case OrthoTool.wire:
        return _t('سلك قوسي', 'Arch wire');
      case OrthoTool.chain:
        return _t('سلسلة مطاطية', 'Chain');
      case OrthoTool.coil:
        return _t('نابض', 'Coil spring');
      case OrthoTool.elastic:
        return _t('مطاط بين الفكين', 'Elastic');
      case OrthoTool.ligature:
        return _t('ربط سلكي', 'Wire tie');
      case OrthoTool.extraction:
        return _t('قلع مخطط', 'Extraction');
    }
  }

  String _toolHint() {
    switch (_tool) {
      case OrthoTool.select:
        return _t('انقر على سن لترى ما عليه وتعدّله، أو انقر مطولاً لتضع عليه ملاحظة #.',
            'Tap a tooth to see and edit what is on it, or long-press to add a # note.');
      case OrthoTool.bracket:
      case OrthoTool.band:
      case OrthoTool.extraction:
        return _t('انقر على السن لتضعه، وانقر مرة ثانية لتزيله.', 'Tap a tooth to place it, tap again to take it off.');
      case OrthoTool.elastic:
        final n = OrthoElastic.teethNeeded(_elasticKind);
        return _t('انقر على $n أسنان بالترتيب (${_pending.length} من $n).', 'Tap $n teeth in order (${_pending.length} of $n).');
      default:
        return _pending.isEmpty
            ? _t('اسحب بإصبعك من سن إلى سن، أو انقر على سن البداية ثم سن النهاية.',
                'Draw with your finger from one tooth to another, or tap the first tooth then the last.')
            : _t('السن ${_pending.first}: انقر الآن على سن النهاية في نفس الفك.', 'Tooth ${_pending.first}: now tap the last tooth on the same jaw.');
    }
  }

  /// The settings of the current tool, such as the wire's material and size.
  Widget? _toolOptions(VoidCallback refresh) {
    Widget chips(List<String> values, String current, String Function(String) label, ValueChanged<String> onPick) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final val in values)
          ChoiceChip(
            label: Text(label(val)),
            selected: current == val,
            onSelected: (_) {
              setState(() => onPick(val));
              refresh();
            },
          ),
      ],
    );
    switch (_tool) {
      case OrthoTool.bracket:
        return chips(const ['metal', 'ceramic', 'self_ligating'], _bracketMaterial, _l.bracketMaterial, (m) => _bracketMaterial = m);
      case OrthoTool.chain:
        return chips(kOrthoColors.keys.toList(), _chainColor, _l.color, (c) => _chainColor = c);
      case OrthoTool.coil:
        return chips(const ['open', 'closed'], _coilKind, (k) => k == 'closed' ? _t('مغلق', 'Closed') : _t('مفتوح', 'Open'), (k) => _coilKind = k);
      case OrthoTool.elastic:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            chips(OrthoElastic.all, _elasticKind, _l.elasticKind, (k) {
              _elasticKind = k;
              _pending.clear();
            }),
            const SizedBox(height: 8),
            chips(const ['1/8', '3/16', '1/4', '5/16', '3/8'], _elasticSize, (s) => '$s"', (s) => _elasticSize = s),
            const SizedBox(height: 8),
            chips(const ['light', 'medium', 'heavy'], _elasticForce, _l.force, (f) => _elasticForce = f),
            const SizedBox(height: 8),
            chips(kOrthoColors.keys.toList(), _elasticColor, _l.color, (c) => _elasticColor = c),
          ],
        );
      case OrthoTool.wire:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            chips(OrthoWire.materials, _wireMaterial, (m) => orthoWireMaterialName(m, isArabic: widget.isArabic), (m) => _wireMaterial = m),
            const SizedBox(height: 8),
            chips(OrthoWire.sections, _wireSection, (s) => orthoWireSectionName(s, isArabic: widget.isArabic), (s) {
              _wireSection = s;
              final sizes = OrthoWire.sizes[s] ?? const [];
              if (!sizes.contains(_wireSize) && sizes.isNotEmpty) _wireSize = sizes.first;
            }),
            const SizedBox(height: 8),
            chips(OrthoWire.sizes[_wireSection] ?? const [], _wireSize, (s) => s, (s) => _wireSize = s),
          ],
        );
      default:
        return null;
    }
  }

  /// A short line for the current tool's settings, shown on its button.
  String? _toolSummary() {
    switch (_tool) {
      case OrthoTool.bracket:
        return _l.bracketMaterial(_bracketMaterial);
      case OrthoTool.chain:
        return _l.color(_chainColor);
      case OrthoTool.coil:
        return _coilKind == 'closed' ? _t('مغلق', 'Closed') : _t('مفتوح', 'Open');
      case OrthoTool.elastic:
        return '${_l.elasticKind(_elasticKind)} · $_elasticSize" · ${_l.force(_elasticForce)}';
      case OrthoTool.wire:
        return '${orthoWireMaterialName(_wireMaterial, isArabic: widget.isArabic)} · '
            '${orthoWireSectionName(_wireSection, isArabic: widget.isArabic)} · $_wireSize';
      default:
        return null;
    }
  }

  /// Opens the current tool's settings in a sheet, so they don't push the teeth down.
  Future<void> openToolOptions() async {
    if (_toolOptions(() {}) == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(_toolIcon(_tool), color: kOrthoPurple),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(toolLabel(_tool), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      ),
                      FilledButton(
                        key: const ValueKey('ortho-tool-options-done'),
                        style: FilledButton.styleFrom(backgroundColor: kOrthoPurple),
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(_t('تم', 'Done')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _toolOptions(() => setSheet(() {}))!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Opens the view settings (which teeth, grid, layers) in a sheet.
  Future<void> openViewOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final v = _draft;
          if (v == null) return const SizedBox.shrink();
          void update(VoidCallback fn) {
            setState(fn);
            setSheet(() {});
          }

          return Directionality(
            textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_t('العرض', 'View'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),
                    SegmentedButton<OrthoDentition>(
                      segments: [
                        ButtonSegment(value: OrthoDentition.permanent, label: Text(_t('دائمة', 'Permanent'))),
                        ButtonSegment(value: OrthoDentition.mixed, label: Text(_t('مختلطة', 'Mixed'))),
                        ButtonSegment(value: OrthoDentition.primary, label: Text(_t('لبنية', 'Primary'))),
                      ],
                      selected: {_draft!.dentition},
                      onSelectionChanged: (sel) {
                        final d = _draft!;
                        update(() => _pending.clear());
                        if (widget.canEdit) {
                          _change(d.copyWith(dentition: sel.first));
                        } else {
                          update(() => _draft = d.copyWith(dentition: sel.first));
                        }
                        setSheet(() {});
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_t('شبكة القياس', 'Grid')),
                      value: _showGrid,
                      onChanged: (on) => update(() => _showGrid = on),
                    ),
                    const Divider(),
                    Text(_t('الطبقات', 'Layers'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    for (final l in OrthoLayer.values)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_layerName(l)),
                        value: !_hidden.contains(l),
                        onChanged: (_) => update(() => _hidden.contains(l) ? _hidden.remove(l) : _hidden.add(l)),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _dentitionName(OrthoDentition d) {
    switch (d) {
      case OrthoDentition.permanent:
        return _t('دائمة', 'Permanent');
      case OrthoDentition.mixed:
        return _t('مختلطة', 'Mixed');
      case OrthoDentition.primary:
        return _t('لبنية', 'Primary');
    }
  }

  /// One row of tools, then one row with the tool's hint, its settings button and the view buttons.
  Widget _toolBar(BuildContext context, OrthoVisit v) {
    final summary = _toolSummary();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.canEdit)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final t in OrthoTool.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        key: ValueKey('ortho-tool-${t.name}'),
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(_toolIcon(t), size: 17, color: _tool == t ? Colors.white : kOrthoPurple),
                        label: Text(toolLabel(t)),
                        selected: _tool == t,
                        selectedColor: kOrthoPurple,
                        labelStyle: TextStyle(color: _tool == t ? Colors.white : null, fontWeight: FontWeight.w700),
                        showCheckmark: false,
                        onSelected: (_) {
                          // A second tap on the chosen tool opens its settings.
                          if (_tool == t) {
                            openToolOptions();
                          } else {
                            selectTool(t);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          Row(
            children: [
              if (widget.canEdit && summary != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: ActionChip(
                      key: const ValueKey('ortho-tool-options'),
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.tune_rounded, size: 17, color: kOrthoPurple),
                      label: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onPressed: openToolOptions,
                    ),
                  ),
                ),
              if (widget.canEdit && summary == null)
                Expanded(
                  child: Text(
                    _toolHint(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: Theme.of(context).hintColor),
                  ),
                ),
              if (!widget.canEdit || summary != null) const Spacer(),
              _viewBar(context, v),
            ],
          ),
          if (widget.canEdit && summary != null)
            Text(
              _toolHint(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: Theme.of(context).hintColor),
            ),
        ],
      ),
    );
  }

  String _layerName(OrthoLayer l) {
    switch (l) {
      case OrthoLayer.brackets:
        return _t('الحاصرات والأطواق', 'Brackets and bands');
      case OrthoLayer.wires:
        return _t('الأسلاك', 'Wires');
      case OrthoLayer.chains:
        return _t('السلاسل والنوابض', 'Chains and springs');
      case OrthoLayer.elastics:
        return _t('المطاط', 'Elastics');
      case OrthoLayer.ligatures:
        return _t('الربط السلكي', 'Wire ties');
      case OrthoLayer.tags:
        return _t('علامات #', '# tags');
    }
  }

  void _zoomTo(double z) => setState(() {
        if (_focusOpen) {
          _autoFit = false;
        } else {
          _userZoomed = true;
        }
        _zoom = z.clamp(0.3, 2.0).toDouble();
      });

  Widget _viewBar(BuildContext context, OrthoVisit v) {
    Widget icon(IconData i, String tip, VoidCallback? onTap, {Key? key}) => IconButton(
          key: key,
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
          padding: EdgeInsets.zero,
          onPressed: onTap,
          icon: Icon(i, size: 22),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton.icon(
          key: const ValueKey('ortho-view'),
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: openViewOptions,
          icon: const Icon(Icons.layers_outlined, size: 19),
          label: Text(_dentitionName(v.dentition)),
        ),
        icon(Icons.zoom_out, _t('تصغير', 'Zoom out'), _zoom > 0.31 ? () => _zoomTo(_zoom - 0.15) : null),
        icon(Icons.zoom_in, _t('تكبير', 'Zoom in'), _zoom < 2.0 ? () => _zoomTo(_zoom + 0.15) : null),
        if (!_focusOpen)
          icon(Icons.fullscreen_rounded, _t('ملء الشاشة', 'Full screen'), openFullscreen, key: const ValueKey('ortho-fullscreen')),
      ],
    );
  }

  bool get _twoToothTool =>
      _tool == OrthoTool.wire || _tool == OrthoTool.chain || _tool == OrthoTool.coil || _tool == OrthoTool.ligature;

  Widget _chart(BuildContext context, OrthoVisit v, double width) {
    _fitWidth(width);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _Zoomed(scale: _zoom, child: _chartView(v, _chartKey)),
        ),
      ),
    );
  }

  /// Until the zoom is changed by hand, the chart is sized to show every tooth across the screen.
  void _fitWidth(double width) {
    if (_userZoomed || _focusOpen || width <= 0 || _fittedWidth == width) return;
    _fittedWidth = width;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final natural = _chartKey.currentContext?.size;
      if (!mounted || natural == null || natural.width <= 0) {
        _fittedWidth = null;
        return;
      }
      final z = (width / natural.width).clamp(0.3, 1.2).toDouble();
      if ((z - _zoom).abs() > 0.005) setState(() => _zoom = z);
    });
  }

  Widget _chartView(OrthoVisit v, GlobalKey key) {
    return RepaintBoundary(
      key: key,
      child: OrthoChartView(
        visit: v,
        dentalChart: widget.dentalChart,
        primaryTeeth: widget.primaryTeeth.toSet(),
        hidden: _hidden,
        showGrid: _showGrid,
        selected: _pending.toSet(),
        isArabic: widget.isArabic,
        onToothTap: tapTooth,
        onToothLongPress: widget.canEdit ? tagTooth : null,
        onDrag: widget.canEdit && _twoToothTool ? dragTeeth : null,
        onWireTap: widget.canEdit ? editWire : null,
      ),
    );
  }

  Widget _timeline(BuildContext context, OrthoVisit v) {
    final visits = _visits;
    final index = visits.indexWhere((e) => e.id == v.id);
    return GlassCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visits.length > 1)
            Slider(
              value: index.toDouble(),
              min: 0,
              max: (visits.length - 1).toDouble(),
              divisions: visits.length - 1,
              label: _fmt(v.date),
              activeColor: kOrthoPurple,
              onChanged: (x) {
                final i = x.round();
                if (i != index) _go(visits[i]);
              },
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < visits.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      key: ValueKey('ortho-visit-dot-$i'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _go(visits[i]),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: i == index ? kOrthoPurple.withOpacity(0.14) : null,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: i == index ? kOrthoPurple : const Color(0x22000000)),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              visits[i].starred ? Icons.star : Icons.circle,
                              size: visits[i].starred ? 16 : 9,
                              color: visits[i].starred ? const Color(0xFFF5B400) : kOrthoPurple,
                            ),
                            Text(DateFormat('MM/dd').format(visits[i].date), style: const TextStyle(fontSize: 10)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _logCard(BuildContext context, OrthoVisit v) {
    final previous = _record.previousOf(v);
    final log = OrthoLog.between(previous, v);
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            previous == null
                ? _t('سجل الزيارة (أول زيارة)', 'Visit log (first visit)')
                : _t('سجل الزيارة: ما تغيّر منذ ${_fmt(previous.date)}', 'Visit log: what changed since ${_fmt(previous.date)}'),
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          if (log.isEmpty)
            Text(_t('لا تغيير عن الزيارة السابقة.', 'No change from the visit before.'),
                style: TextStyle(color: Theme.of(context).hintColor)),
          for (final e in log)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                _l.logLine(e),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: e.action == OrthoLogEntry.added
                      ? const Color(0xFF2E7D4F)
                      : (e.action == OrthoLogEntry.removed ? kGlassRed : kGlassOrange),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _notesCard(BuildContext context, OrthoVisit v, {FocusNode? focus}) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_t('ملاحظات الزيارة', 'Visit notes'), style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('ortho-notes'),
            controller: _notes,
            focusNode: focus ?? _notesFocus,
            enabled: widget.canEdit,
            minLines: 3,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: _t('اكتب # ورقم السن لتضع عليه علامة، مثل #13', 'Type # and a tooth number to tag it, like #13'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (text) {
              final d = _draft;
              if (d != null) _change(d.copyWith(notes: text));
            },
          ),
        ],
      ),
    );
  }
}

/// Scales its child for layout, painting and touches (the zoom buttons).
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
