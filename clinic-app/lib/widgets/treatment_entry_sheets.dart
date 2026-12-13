import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../models/clinic_user.dart';
import '../models/cost.dart';
import '../models/service_item.dart';
import '../models/treatment_plan.dart';
import '../providers/permission_provider.dart' show UserRole;
import '../services/doctor_share_store.dart';
import '../services/service_catalog_store.dart';
import 'glass_ui.dart';
import 'tooth_selection_chart.dart';

part 'price_list_sheets.dart';

/// A doctor the user can pick: a clinic account ([id] set) or a typed name.
class DoctorOption {
  final String? id;
  final String name;
  const DoctorOption({this.id, required this.name});
}

/// [doctors] with each account once: the same id, or the same name (one person whose account
/// reached this device twice), keeps only the first.
List<DoctorOption> uniqueDoctors(Iterable<DoctorOption> doctors) {
  final ids = <String>{};
  final names = <String>{};
  final out = <DoctorOption>[];
  for (final d in doctors) {
    final name = d.name.trim().toLowerCase();
    if (name.isEmpty) continue;
    if (d.id != null && ids.contains(d.id)) continue;
    if (names.contains(name)) continue;
    if (d.id != null) ids.add(d.id!);
    names.add(name);
    out.add(d);
  }
  return out;
}

/// The clinic's active doctors (or every active account when none is set as a doctor), each once.
List<DoctorOption> doctorOptionsFromUsers(Iterable<ClinicUser> users) {
  final active = users.where((u) => u.isActive).toList();
  final docs = active.where((u) => u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist).toList();
  return uniqueDoctors([for (final u in (docs.isNotEmpty ? docs : active)) DoctorOption(id: u.id, name: u.username.trim())]);
}

/// Common dental treatments offered as one-tap chips (Arabic, English).
const List<(String, String)> kQuickTreatments = [
  ('حشوة', 'Filling'),
  ('حشوة عصب', 'Root canal'),
  ('قلع', 'Extraction'),
  ('تنظيف', 'Cleaning'),
  ('تاج', 'Crown'),
  ('جسر', 'Bridge'),
  ('زراعة', 'Implant'),
  ('تقويم', 'Orthodontics'),
  ('تبييض', 'Whitening'),
  ('طقم', 'Denture'),
];

final NumberFormat _grouped = NumberFormat('#,##0', 'en');

double parseAmount(String text) => double.tryParse(text.replaceAll(',', '').trim()) ?? 0;

/// Keeps digits and one dot, and shows thousands separators while typing.
class GroupedNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var raw = newValue.text.replaceAll(RegExp(r'[^0-9.]'), '');
    final firstDot = raw.indexOf('.');
    if (firstDot != -1) raw = raw.substring(0, firstDot + 1) + raw.substring(firstDot + 1).replaceAll('.', '');
    if (raw.isEmpty) return const TextEditingValue(text: '');
    final parts = raw.split('.');
    final whole = parts[0].isEmpty ? '' : _grouped.format(int.tryParse(parts[0]) ?? 0);
    final text = parts.length > 1 ? '$whole.${parts[1]}' : whole;
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

String _fmt(double v) => v == v.roundToDouble() ? _grouped.format(v.round()) : NumberFormat('#,##0.##', 'en').format(v);

/// Full-height sheet with a title bar, a scrolling body and a fixed button at the bottom.
class _EntrySheet extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget bottom;
  const _EntrySheet({required this.title, required this.icon, required this.children, required this.bottom});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Container(
      height: media.size.height * 0.94,
      margin: EdgeInsets.only(top: media.padding.top + 8),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        color: Theme.of(context).colorScheme.surface,
      ),
      clipBehavior: Clip.antiAlias,
      child: GlassBackground(
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0x335B7A99), borderRadius: BorderRadius.circular(3))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(
                children: [
                  GlassAvatar(name: title, icon: icon, colors: const [Color(0xFF5EEAD4), kGlassTeal], size: 42),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: children,
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 6, 12, 12 + media.viewInsets.bottom),
                child: SizedBox(width: double.infinity, child: bottom),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A titled glass block inside an entry sheet.
class EntrySection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;
  const EntrySection({super.key, required this.title, required this.icon, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: kGlassTeal),
                const SizedBox(width: 6),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900))),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

InputDecoration _field(BuildContext context, String label, {String? suffix, IconData? icon}) => InputDecoration(
      labelText: label,
      suffixText: suffix,
      prefixIcon: icon == null ? null : Icon(icon),
      filled: true,
      fillColor: Theme.of(context).brightness == Brightness.dark ? const Color(0x22FFFFFF) : Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );

/// Choice chip in the glass style: teal when selected.
class _Pick extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  const _Pick({required this.label, required this.selected, this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: selected ? const LinearGradient(colors: [kGlassTeal, kGlassTealLight]) : null,
          color: selected ? null : kGlassSlate.withOpacity(0.10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: selected ? Colors.white : kGlassSlate),
              const SizedBox(width: 6),
            ],
            Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: selected ? Colors.white : null)),
          ],
        ),
      ),
    );
  }
}

/// Doctor chips (clinic accounts first) with an "other doctor" field, and the doctor's share.
class _DoctorBlock extends StatelessWidget {
  final List<DoctorOption> doctors;
  final DoctorOption? selected;
  final ValueChanged<DoctorOption> onPick;
  final TextEditingController otherController;
  final String Function(String, String) t;
  final double? percent;
  final ValueChanged<double>? onPercent;

  /// The picked doctor's fixed percentage, when the doctor has a clinic account.
  final double? fixedPercent;

  /// Makes [percent] the picked doctor's fixed percentage.
  final VoidCallback? onFixPercent;
  const _DoctorBlock({
    required this.doctors,
    required this.selected,
    required this.onPick,
    required this.otherController,
    required this.t,
    this.percent,
    this.onPercent,
    this.fixedPercent,
    this.onFixPercent,
  });

  @override
  Widget build(BuildContext context) {
    final typed = selected != null && selected!.id == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in doctors)
              _Pick(
                label: d.name,
                icon: Icons.medical_services_rounded,
                selected: selected?.id != null && selected!.id == d.id,
                onTap: () => onPick(d),
              ),
            _Pick(
              label: t('طبيب آخر', 'Other doctor'),
              icon: Icons.edit_rounded,
              selected: typed,
              onTap: () => onPick(DoctorOption(name: otherController.text.trim())),
            ),
          ],
        ),
        if (typed) ...[
          const SizedBox(height: 10),
          TextField(
            controller: otherController,
            decoration: _field(context, t('اسم الطبيب', 'Doctor name'), icon: Icons.person_rounded),
            onChanged: (v) => onPick(DoctorOption(name: v.trim())),
          ),
        ],
        if (percent != null && onPercent != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(t('نسبة الطبيب من هذا العلاج', "Doctor's share of this treatment"),
                    style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).hintColor)),
              ),
              _RoundStep(icon: Icons.remove_rounded, onTap: () => onPercent!((percent! - 5).clamp(0, 100).toDouble())),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('${percent!.round()}%', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: kGlassTeal)),
              ),
              _RoundStep(icon: Icons.add_rounded, onTap: () => onPercent!((percent! + 5).clamp(0, 100).toDouble())),
            ],
          ),
          if (selected?.id != null && fixedPercent != null) ...[
            const SizedBox(height: 6),
            if (fixedPercent == percent && percent! > 0)
              Row(
                children: [
                  const Icon(Icons.lock_rounded, size: 16, color: kGlassTeal),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(t('النسبة الثابتة لهذا الطبيب', "This doctor's fixed share"),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kGlassTeal)),
                  ),
                ],
              )
            else if (onFixPercent != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('fix-doctor-percent'),
                  icon: const Icon(Icons.lock_outline_rounded, size: 18),
                  label: Text(t('اجعل ${percent!.round()}% نسبة ثابتة لـ ${selected!.name}', 'Make ${percent!.round()}% ${selected!.name}\'s fixed share')),
                  onPressed: onFixPercent,
                ),
              )
            else if (fixedPercent != percent)
              Text('${t('النسبة الثابتة لهذا الطبيب', "This doctor's fixed share")}: ${fixedPercent!.round()}%',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ],
        ],
      ],
    );
  }
}

/// Small text button in a section's title row that opens one of the saved lists.
class _ListButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _ListButton({super.key, required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: kGlassTeal),
        icon: Icon(icon, size: 18),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
        onPressed: onTap,
      );
}

class _RoundStep extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundStep({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0x1A0F766E),
        shape: const CircleBorder(),
        child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, color: kGlassTeal))),
      );
}

class _MoneyRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final bool bold;
  const _MoneyRow(this.label, this.value, {this.color, this.bold = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).hintColor, fontWeight: bold ? FontWeight.w800 : FontWeight.w600))),
            Text(value, style: TextStyle(fontWeight: FontWeight.w900, fontSize: bold ? 17 : 14, color: color)),
          ],
        ),
      );
}

/// Amount field with quick buttons under it.
class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String currency;
  final List<(String, double)> quick;
  final VoidCallback onChanged;
  const _AmountField({required this.controller, required this.label, required this.currency, required this.quick, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [GroupedNumberFormatter()],
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          decoration: _field(context, label, suffix: currency),
          onChanged: (_) => onChanged(),
        ),
        if (quick.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final q in quick)
                ActionChip(
                  label: Text(q.$1),
                  onPressed: () {
                    controller.text = q.$2 <= 0 ? '' : _fmt(q.$2);
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ======================================================= treatment plan ===

/// Opens the add / edit treatment sheet and returns the plan to save, or null.
Future<TreatmentPlan?> showTreatmentPlanSheet(
  BuildContext context, {
  required String patientId,
  required bool arabic,
  required String currency,
  required List<ServiceItem> catalog,
  required List<DoctorOption> doctors,
  required double Function(String doctorId) doctorPercent,
  required String Function(String toothId) toothLabel,
  TreatmentPlan? existingPlan,
  String? initialToothId,
  DoctorOption? defaultDoctor,
  bool canModify = true,
  Map<String, String> toothStatuses = const {},
  Map<String, String> toothDoctors = const {},
  Set<String> teethWithRadiographs = const {},
  Set<String> teethWithPlans = const {},
  PriceLists? lists,
}) {
  return showModalBottomSheet<TreatmentPlan>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => TreatmentPlanSheet(
      patientId: patientId,
      arabic: arabic,
      currency: currency,
      catalog: catalog,
      doctors: doctors,
      doctorPercent: doctorPercent,
      toothLabel: toothLabel,
      existingPlan: existingPlan,
      initialToothId: initialToothId,
      defaultDoctor: defaultDoctor,
      canModify: canModify,
      toothStatuses: toothStatuses,
      toothDoctors: toothDoctors,
      teethWithRadiographs: teethWithRadiographs,
      teethWithPlans: teethWithPlans,
      lists: lists,
    ),
  );
}

class TreatmentPlanSheet extends StatefulWidget {
  final String patientId;
  final bool arabic;
  final String currency;
  final List<ServiceItem> catalog;
  final List<DoctorOption> doctors;
  final double Function(String doctorId) doctorPercent;
  final String Function(String toothId) toothLabel;
  final TreatmentPlan? existingPlan;
  final String? initialToothId;
  final DoctorOption? defaultDoctor;
  final bool canModify;
  final Map<String, String> toothStatuses;
  final Map<String, String> toothDoctors;
  final Set<String> teethWithRadiographs;
  final Set<String> teethWithPlans;

  /// Saved services and doctors' fixed shares, editable from this window. When null, [catalog]
  /// and [doctorPercent] are used as they are.
  final PriceLists? lists;
  const TreatmentPlanSheet({
    super.key,
    required this.patientId,
    required this.arabic,
    required this.currency,
    required this.catalog,
    required this.doctors,
    required this.doctorPercent,
    required this.toothLabel,
    this.existingPlan,
    this.initialToothId,
    this.defaultDoctor,
    this.canModify = true,
    this.toothStatuses = const {},
    this.toothDoctors = const {},
    this.teethWithRadiographs = const {},
    this.teethWithPlans = const {},
    this.lists,
  });

  @override
  State<TreatmentPlanSheet> createState() => _TreatmentPlanSheetState();
}

class _TreatmentPlanSheetState extends State<TreatmentPlanSheet> {
  late final TextEditingController _type = TextEditingController(text: widget.existingPlan?.type ?? '');
  late final TextEditingController _notes = TextEditingController(text: widget.existingPlan?.notes ?? '');
  final TextEditingController _serviceName = TextEditingController();
  final TextEditingController _servicePrice = TextEditingController();
  final TextEditingController _payNow = TextEditingController();
  final TextEditingController _usd = TextEditingController();
  final TextEditingController _rate = TextEditingController();
  final TextEditingController _otherDoctor = TextEditingController();

  late final List<ServicePerformed> _services = List.of(widget.existingPlan?.services ?? const []);
  late final List<Payment> _payments = List.of(widget.existingPlan?.payments ?? const []);
  late List<String> _teeth = widget.initialToothId != null ? [widget.initialToothId!] : List.of(widget.existingPlan?.toothIds ?? const []);
  DoctorOption? _doctor;
  double _percent = 0;
  bool _percentTouched = false;
  bool _payInUsd = false;
  bool _showTeeth = true;

  String t(String ar, String en) => widget.arabic ? ar : en;
  String money(double v) => '${_fmt(v)} ${widget.currency}';

  List<ServiceItem> get _catalog => widget.lists?.services.items ?? widget.catalog;
  double _fixedPercent(String doctorId) => widget.lists?.shares.percentFor(doctorId) ?? widget.doctorPercent(doctorId);
  ServiceItem? _inCatalog(String name) {
    final n = name.trim().toLowerCase();
    for (final s in _catalog) {
      if (s.name.trim().toLowerCase() == n) return s;
    }
    return null;
  }

  void _listsChanged() {
    if (!mounted) return;
    setState(() {
      // A share that loads late still fills in, unless the user already set one here.
      if (_doctor?.id != null && !_percentTouched) _percent = _fixedPercent(_doctor!.id!);
    });
  }

  Future<void> _openCatalog() async {
    final lists = widget.lists;
    if (lists == null) return;
    await showServiceCatalogSheet(context, lists: lists, arabic: widget.arabic, currency: widget.currency);
    if (mounted) setState(() {});
  }

  Future<void> _openShares() async {
    final lists = widget.lists;
    if (lists == null) return;
    await showDoctorSharesSheet(context, lists: lists, doctors: widget.doctors, arabic: widget.arabic);
    _listsChanged();
  }

  Future<void> _fixPercent() async {
    final lists = widget.lists;
    final id = _doctor?.id;
    if (lists == null || id == null) return;
    await lists.shares.setPercent(lists.clinicId, id, _percent);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t('${_percent.round()}% أصبحت النسبة الثابتة لـ ${_doctor!.name}', "${_percent.round()}% is now ${_doctor!.name}'s fixed share")),
    ));
  }

  /// Saves a service typed in this window to the clinic's list, so next time it is one tap.
  Future<void> _saveToCatalog(ServicePerformed s) async {
    final lists = widget.lists;
    if (lists == null) return;
    final item = await showServiceItemEditor(context, arabic: widget.arabic, currency: widget.currency, name: s.name, price: s.cost);
    if (item == null) return;
    await lists.services.save(lists.clinicId, item);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.lists?.services.addListener(_listsChanged);
    widget.lists?.shares.addListener(_listsChanged);
    final plan = widget.existingPlan;
    if (plan != null) {
      final match = widget.doctors.where((d) => (plan.doctorId != null && d.id == plan.doctorId) || d.name == plan.doctorName);
      _doctor = match.isNotEmpty ? match.first : (plan.doctorName.trim().isEmpty ? null : DoctorOption(name: plan.doctorName));
      if (_doctor?.id == null) _otherDoctor.text = plan.doctorName;
      final pcts = plan.services.map((s) => s.doctorPercentage).toSet();
      _percent = pcts.isEmpty ? (_doctor?.id != null ? _fixedPercent(_doctor!.id!) : 0) : pcts.first;
      _percentTouched = plan.services.isNotEmpty;
      _showTeeth = plan.toothIds.isNotEmpty;
    } else {
      _doctor = widget.defaultDoctor ?? (widget.doctors.length == 1 ? widget.doctors.first : null);
      if (_doctor != null && _doctor!.id == null) _otherDoctor.text = _doctor!.name;
      if (_doctor?.id != null) _percent = _fixedPercent(_doctor!.id!);
    }
  }

  @override
  void dispose() {
    widget.lists?.services.removeListener(_listsChanged);
    widget.lists?.shares.removeListener(_listsChanged);
    for (final c in [_type, _notes, _serviceName, _servicePrice, _payNow, _usd, _rate, _otherDoctor]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _total => _services.fold(0.0, (s, x) => s + x.cost);
  double get _paidBefore => _payments.fold(0.0, (s, p) => s + p.amount);
  double get _newPayment => _payInUsd ? parseAmount(_usd.text) * parseAmount(_rate.text) : parseAmount(_payNow.text);
  double get _remaining => _total - _paidBefore - _newPayment;
  double get _doctorShare => _services.fold(0.0, (s, x) => s + (x.cost - x.expense) * _percent / 100);
  double get _expense => _services.fold(0.0, (s, x) => s + x.expense);

  void _pickDoctor(DoctorOption d) {
    setState(() {
      _doctor = d;
      if (d.id != null && !_percentTouched) _percent = _fixedPercent(d.id!);
    });
  }

  void _addService(String name, double price, {double expense = 0}) {
    final n = name.trim();
    if (n.isEmpty) return;
    final saved = _inCatalog(n);
    if (saved != null && expense == 0) expense = saved.expense;
    if (saved != null && price <= 0) price = saved.cost;
    setState(() {
      if (_teeth.isEmpty) {
        _services.add(ServicePerformed(name: n, cost: price, expense: expense, doctorPercentage: _percent));
      } else {
        for (final tooth in _teeth) {
          _services.add(ServicePerformed(name: n, cost: price, expense: expense, doctorPercentage: _percent, toothId: tooth));
        }
      }
      if (_type.text.trim().isEmpty) _type.text = n;
    });
  }

  void _quickTreatment(String name) {
    setState(() => _type.text = name);
    final fromCatalog = _inCatalog(name);
    if (fromCatalog != null && !_services.any((s) => s.name == fromCatalog.name)) {
      final s = fromCatalog;
      _addService(s.name, s.cost, expense: s.expense);
    } else if (_serviceName.text.trim().isEmpty) {
      _serviceName.text = name;
    }
  }

  Future<void> _editService(int index) async {
    final s = _services[index];
    final price = TextEditingController(text: _fmt(s.cost));
    final expense = TextEditingController(text: s.expense == 0 ? '' : _fmt(s.expense));
    final updated = await showModalBottomSheet<ServicePerformed>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: GlassSheetFrame(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.toothId == null ? s.name : '${s.name}  #${widget.toothLabel(s.toothId!)}',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              const SizedBox(height: 14),
              TextField(
                controller: price,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [GroupedNumberFormatter()],
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                decoration: _field(ctx, t('السعر على المريض', 'Price to patient'), suffix: widget.currency),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: expense,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [GroupedNumberFormatter()],
                decoration: _field(ctx, t('كلفة المواد على العيادة (اختياري)', 'Material cost to the clinic (optional)'), suffix: widget.currency),
              ),
              const SizedBox(height: 16),
              GlassBigButton(
                icon: Icons.check_circle_rounded,
                label: t('حفظ', 'Save'),
                color: kGlassTeal,
                onTap: () => Navigator.pop(
                  ctx,
                  ServicePerformed(
                    name: s.name,
                    toothId: s.toothId,
                    cost: parseAmount(price.text),
                    expense: parseAmount(expense.text),
                    doctorPercentage: _percent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (updated != null && mounted) setState(() => _services[index] = updated);
  }

  void _save() {
    final type = _type.text.trim().isNotEmpty ? _type.text.trim() : (_services.isNotEmpty ? _services.first.name : '');
    if (type.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('اختر نوع العلاج أو أضف خدمة', 'Pick a treatment or add a service'))));
      return;
    }
    // A price typed but not added yet still counts.
    if (_serviceName.text.trim().isNotEmpty && parseAmount(_servicePrice.text) > 0) {
      _addService(_serviceName.text, parseAmount(_servicePrice.text));
    }
    final services = [
      for (final s in _services) ServicePerformed(name: s.name, cost: s.cost, expense: s.expense, doctorPercentage: _percent, toothId: s.toothId),
    ];
    final payments = List<Payment>.of(_payments);
    final now = _newPayment;
    if (now > 0) {
      payments.add(_payInUsd
          ? Payment(amount: now, date: DateTime.now(), currency: 'USD', exchangeRate: parseAmount(_rate.text), originalAmount: parseAmount(_usd.text))
          : Payment(amount: now, date: DateTime.now(), currency: widget.currency));
    }
    final doctorName = _doctor?.id != null ? _doctor!.name : _otherDoctor.text.trim();
    Navigator.pop(
      context,
      TreatmentPlan(
        id: widget.existingPlan?.id ?? const Uuid().v4(),
        patientId: widget.patientId,
        type: type,
        toothIds: _teeth,
        doctorName: doctorName,
        doctorId: _doctor?.id,
        services: services,
        totalCost: services.fold(0.0, (s, x) => s + x.cost),
        notes: _notes.text.trim(),
        payments: payments,
        date: widget.existingPlan?.date ?? DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final quickNames = <String>{
      for (final q in kQuickTreatments) widget.arabic ? q.$1 : q.$2,
    };
    final owedBeforeNow = _total - _paidBefore;
    return _EntrySheet(
      title: widget.existingPlan == null ? t('علاج جديد', 'New treatment') : t('تعديل العلاج', 'Edit treatment'),
      icon: Icons.medical_services_rounded,
      bottom: GlassBigButton(
        icon: Icons.check_circle_rounded,
        label: t('حفظ العلاج', 'Save treatment'),
        color: kGlassTeal,
        onTap: widget.canModify ? _save : null,
      ),
      children: [
        // 1. What treatment
        EntrySection(
          title: t('نوع العلاج', 'Treatment'),
          icon: Icons.healing_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in quickNames)
                    _Pick(label: name, selected: _type.text.trim() == name, onTap: () => _quickTreatment(name)),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _type,
                decoration: _field(context, t('أو اكتب نوع العلاج', 'Or type the treatment'), icon: Icons.edit_note_rounded),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        // 2. Doctor and share
        EntrySection(
          title: t('الطبيب ونسبته', 'Doctor and share'),
          icon: Icons.medical_services_rounded,
          trailing: widget.lists == null
              ? null
              : _ListButton(key: const ValueKey('open-doctor-shares'), label: t('نسب الأطباء', "Doctors' shares"), icon: Icons.percent_rounded, onTap: _openShares),
          child: _DoctorBlock(
            doctors: widget.doctors,
            selected: _doctor,
            onPick: _pickDoctor,
            otherController: _otherDoctor,
            t: t,
            percent: _percent,
            onPercent: (v) => setState(() {
              _percent = v;
              _percentTouched = true;
            }),
            fixedPercent: _doctor?.id != null ? _fixedPercent(_doctor!.id!) : null,
            onFixPercent: widget.lists != null && widget.lists!.canEditPercents && widget.canModify ? _fixPercent : null,
          ),
        ),
        // 3. Teeth
        EntrySection(
          title: _teeth.isEmpty ? t('الأسنان (اختياري)', 'Teeth (optional)') : '${t('الأسنان', 'Teeth')}: ${_teeth.map((x) => '#${widget.toothLabel(x)}').join('  ')}',
          icon: Icons.grid_on_rounded,
          trailing: IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(_showTeeth ? Icons.expand_less_rounded : Icons.expand_more_rounded),
            onPressed: () => setState(() => _showTeeth = !_showTeeth),
          ),
          child: _showTeeth
              ? ToothSelectionChart(
                  isMultiSelect: true,
                  selectedTeeth: _teeth,
                  onSelectionChanged: widget.canModify ? (sel) => setState(() => _teeth = List.of(sel)) : null,
                  toothStatuses: widget.toothStatuses,
                  toothDoctors: widget.toothDoctors,
                  teethWithRadiographs: widget.teethWithRadiographs,
                  teethWithPlans: widget.teethWithPlans,
                )
              : Text(t('اضغط السهم لاختيار الأسنان من المخطط', 'Tap the arrow to pick teeth on the chart'), style: TextStyle(color: hint)),
        ),
        // 4. Services and prices
        EntrySection(
          title: t('الخدمات والأسعار', 'Services and prices'),
          icon: Icons.list_alt_rounded,
          trailing: widget.lists == null
              ? null
              : _ListButton(key: const ValueKey('open-service-list'), label: t('قائمة الخدمات', 'Saved services'), icon: Icons.price_change_rounded, onTap: _openCatalog),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_catalog.isEmpty && widget.lists != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    t('احفظ خدماتك بأسعارها مرة واحدة من «قائمة الخدمات»، وتظهر هنا للاختيار بضغطة.',
                        'Save your services with their prices once in "Saved services", and they show here to pick with one tap.'),
                    style: TextStyle(fontSize: 12, color: hint),
                  ),
                ),
              if (_catalog.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in _catalog)
                      _Pick(
                        label: '${s.name}  ${_fmt(s.cost)}',
                        icon: Icons.add_rounded,
                        selected: _services.any((x) => x.name == s.name),
                        onTap: () {
                          if (_services.any((x) => x.name == s.name)) {
                            setState(() => _services.removeWhere((x) => x.name == s.name));
                          } else {
                            _addService(s.name, s.cost, expense: s.expense);
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _serviceName,
                      decoration: _field(context, t('اسم الخدمة', 'Service')),
                      onChanged: (v) {
                        // A saved service typed by name fills in its price.
                        final saved = _inCatalog(v);
                        if (saved != null && saved.cost > 0 && _servicePrice.text.trim().isEmpty) _servicePrice.text = _fmt(saved.cost);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _servicePrice,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [GroupedNumberFormatter()],
                      decoration: _field(context, t('السعر', 'Price')),
                      onSubmitted: (_) {
                        _addService(_serviceName.text, parseAmount(_servicePrice.text));
                        _serviceName.clear();
                        _servicePrice.clear();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  _RoundStep(
                    icon: Icons.add_rounded,
                    onTap: () {
                      _addService(_serviceName.text, parseAmount(_servicePrice.text));
                      _serviceName.clear();
                      _servicePrice.clear();
                    },
                  ),
                ],
              ),
              if (_teeth.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(t('تُضاف الخدمة لكل سن مختار، بسعرها لكل سن', 'The service is added once per selected tooth, priced per tooth'),
                      style: TextStyle(fontSize: 12, color: hint)),
                ),
              if (_services.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (var i = 0; i < _services.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Material(
                      color: kGlassSlate.withOpacity(0.07),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: widget.canModify ? () => _editService(i) : null,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_services[i].name, style: const TextStyle(fontWeight: FontWeight.w800)),
                                    if (_services[i].toothId != null || _services[i].expense > 0)
                                      Text(
                                        [
                                          if (_services[i].toothId != null) '#${widget.toothLabel(_services[i].toothId!)}',
                                          if (_services[i].expense > 0) '${t('مواد', 'Materials')} ${_fmt(_services[i].expense)}',
                                        ].join('  •  '),
                                        style: TextStyle(fontSize: 12, color: hint),
                                      ),
                                  ],
                                ),
                              ),
                              Text(money(_services[i].cost), style: const TextStyle(fontWeight: FontWeight.w900)),
                              if (widget.lists != null && widget.lists!.canEditServices && widget.canModify && _inCatalog(_services[i].name) == null)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: t('احفظ في قائمة الخدمات', 'Save to saved services'),
                                  icon: const Icon(Icons.bookmark_add_outlined, color: kGlassTeal, size: 20),
                                  onPressed: () => _saveToCatalog(_services[i]),
                                ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close_rounded, color: kGlassRed, size: 20),
                                onPressed: widget.canModify ? () => setState(() => _services.removeAt(i)) : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(t('اضغط على الخدمة لتعديل سعرها أو كلفة المواد', 'Tap a service to change its price or material cost'),
                      style: TextStyle(fontSize: 12, color: hint)),
                ),
              ],
            ],
          ),
        ),
        // 5. Money: totals, doctor's share, payment now
        EntrySection(
          title: t('الحساب والدفع', 'Totals and payment'),
          icon: Icons.payments_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MoneyRow(t('الإجمالي', 'Total'), money(_total), bold: true),
              if (_expense > 0) _MoneyRow(t('كلفة المواد', 'Materials'), '- ${money(_expense)}', color: kGlassOrange),
              if (_percent > 0)
                _MoneyRow('${t('حصة الطبيب', "Doctor's share")} (${_percent.round()}%)', money(_doctorShare), color: kGlassTeal),
              if (_percent > 0 || _expense > 0)
                _MoneyRow(t('صافي العيادة', 'Clinic net'), money(_total - _expense - _doctorShare), color: kGlassBlue),
              if (_payments.isNotEmpty) ...[
                const Divider(height: 18),
                Text(t('دفعات سابقة', 'Earlier payments'), style: TextStyle(fontWeight: FontWeight.w800, color: hint)),
                for (var i = 0; i < _payments.length; i++)
                  Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, size: 16, color: kGlassTealLight),
                      const SizedBox(width: 6),
                      Expanded(child: Text(DateFormat('yyyy/MM/dd', 'en').format(_payments[i].date), style: TextStyle(color: hint))),
                      Text(money(_payments[i].amount), style: const TextStyle(fontWeight: FontWeight.w800, color: kGlassTeal)),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: t('حذف الدفعة', 'Remove payment'),
                        icon: const Icon(Icons.close_rounded, size: 18, color: kGlassRed),
                        onPressed: widget.canModify ? () => setState(() => _payments.removeAt(i)) : null,
                      ),
                    ],
                  ),
              ],
              const Divider(height: 18),
              if (!_payInUsd)
                _AmountField(
                  controller: _payNow,
                  label: t('المدفوع الآن', 'Paid now'),
                  currency: widget.currency,
                  quick: [
                    if (owedBeforeNow > 0.5) (t('كامل المتبقي', 'All of it'), owedBeforeNow),
                    if (owedBeforeNow > 1) (t('النصف', 'Half'), (owedBeforeNow / 2).roundToDouble()),
                    (t('لا شيء', 'Nothing'), 0),
                  ],
                  onChanged: () => setState(() {}),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _usd,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [GroupedNumberFormatter()],
                        decoration: _field(context, t('المبلغ بالدولار', 'Amount in USD'), suffix: r'$'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _rate,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [GroupedNumberFormatter()],
                        decoration: _field(context, t('سعر الدولار', 'USD rate')),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              if (widget.currency.toUpperCase() != 'USD')
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    icon: Icon(_payInUsd ? Icons.money_rounded : Icons.attach_money_rounded),
                    label: Text(_payInUsd ? t('دفع بالعملة المحلية', 'Pay in local currency') : t('دفع بالدولار', 'Pay in USD')),
                    onPressed: () => setState(() => _payInUsd = !_payInUsd),
                  ),
                ),
              if (_payInUsd && _newPayment > 0)
                _MoneyRow(t('يساوي', 'Equals'), money(_newPayment), color: kGlassTeal),
              const SizedBox(height: 6),
              _MoneyRow(
                t('المتبقي على المريض', 'Left to pay'),
                money(_remaining > 0 ? _remaining : 0),
                color: _remaining > 0.5 ? kGlassRed : kGlassTeal,
                bold: true,
              ),
            ],
          ),
        ),
        // 6. Notes
        EntrySection(
          title: t('ملاحظات', 'Notes'),
          icon: Icons.sticky_note_2_rounded,
          child: TextField(
            controller: _notes,
            maxLines: 3,
            minLines: 2,
            decoration: _field(context, t('مثلاً: الجلسة القادمة بعد أسبوع', 'e.g. next visit in a week')),
          ),
        ),
      ],
    );
  }
}

// ============================================================ add cost ===

/// Opens the add service / cost sheet and returns the cost to save, or null.
Future<Cost?> showAddCostSheet(
  BuildContext context, {
  required String patientId,
  required bool arabic,
  required String currency,
  required List<ServiceItem> catalog,
  required List<DoctorOption> doctors,
  required double Function(String doctorId) doctorPercent,
  DoctorOption? defaultDoctor,
  bool canModify = true,
  PriceLists? lists,
}) {
  return showModalBottomSheet<Cost>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AddCostSheet(
      patientId: patientId,
      arabic: arabic,
      currency: currency,
      catalog: catalog,
      doctors: doctors,
      doctorPercent: doctorPercent,
      defaultDoctor: defaultDoctor,
      canModify: canModify,
      lists: lists,
    ),
  );
}

class AddCostSheet extends StatefulWidget {
  final String patientId;
  final bool arabic;
  final String currency;
  final List<ServiceItem> catalog;
  final List<DoctorOption> doctors;
  final double Function(String doctorId) doctorPercent;
  final DoctorOption? defaultDoctor;
  final bool canModify;
  final PriceLists? lists;
  const AddCostSheet({
    super.key,
    required this.patientId,
    required this.arabic,
    required this.currency,
    required this.catalog,
    required this.doctors,
    required this.doctorPercent,
    this.defaultDoctor,
    this.canModify = true,
    this.lists,
  });

  @override
  State<AddCostSheet> createState() => _AddCostSheetState();
}

class _AddCostSheetState extends State<AddCostSheet> {
  static const _departments = [('Clinic', 'العيادة', 'Clinic'), ('Pharmacy', 'الصيدلية', 'Pharmacy'), ('Laboratory', 'المختبر', 'Lab'), ('X-Ray', 'الأشعة', 'X-ray')];

  final TextEditingController _name = TextEditingController();
  final TextEditingController _total = TextEditingController();
  final TextEditingController _paid = TextEditingController();
  final TextEditingController _otherDoctor = TextEditingController();
  final TextEditingController _technician = TextEditingController();
  String _department = 'Clinic';
  DoctorOption? _doctor;
  bool _isDevice = false;
  bool _isMaterial = false;
  bool _more = false;

  String t(String ar, String en) => widget.arabic ? ar : en;
  String money(double v) => '${_fmt(v)} ${widget.currency}';

  List<ServiceItem> get _catalog => widget.lists?.services.items ?? widget.catalog;
  double _fixedPercent(String doctorId) => widget.lists?.shares.percentFor(doctorId) ?? widget.doctorPercent(doctorId);
  ServiceItem? _inCatalog(String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final s in _catalog) {
      if (s.name.trim().toLowerCase() == n) return s;
    }
    return null;
  }

  void _listsChanged() {
    if (mounted) setState(() {});
  }

  void _pickService(ServiceItem s) => setState(() {
        _name.text = s.name;
        if (s.cost > 0) _total.text = _fmt(s.cost);
      });

  Future<void> _saveToCatalog() async {
    final lists = widget.lists;
    if (lists == null) return;
    final item = await showServiceItemEditor(context, arabic: widget.arabic, currency: widget.currency, name: _name.text.trim(), price: parseAmount(_total.text));
    if (item == null) return;
    await lists.services.save(lists.clinicId, item);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.lists?.services.addListener(_listsChanged);
    widget.lists?.shares.addListener(_listsChanged);
    _doctor = widget.defaultDoctor ?? (widget.doctors.length == 1 ? widget.doctors.first : null);
  }

  @override
  void dispose() {
    widget.lists?.services.removeListener(_listsChanged);
    widget.lists?.shares.removeListener(_listsChanged);
    for (final c in [_name, _total, _paid, _otherDoctor, _technician]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final total = parseAmount(_total.text);
    if (name.isEmpty || total <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('اكتب اسم الخدمة والمبلغ', 'Enter the service and amount'))));
      return;
    }
    final paid = parseAmount(_paid.text);
    final doctorId = _doctor?.id ?? (_otherDoctor.text.trim().isEmpty ? null : _otherDoctor.text.trim());
    Navigator.pop(
      context,
      Cost(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        patientId: widget.patientId,
        serviceName: name,
        totalAmount: total,
        paidAmount: paid > total ? total : paid,
        date: DateTime.now(),
        department: _department,
        doctorId: doctorId,
        technicianId: _technician.text.trim().isEmpty ? null : _technician.text.trim(),
        isDevice: _isDevice,
        isMaterial: _isMaterial,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = parseAmount(_total.text);
    final paid = parseAmount(_paid.text);
    final remaining = total - paid;
    final pct = _doctor?.id != null ? _fixedPercent(_doctor!.id!) : 0.0;
    final catalog = _catalog;
    final quickNames = <String>{
      if (catalog.isEmpty)
        for (final q in kQuickTreatments.take(6)) widget.arabic ? q.$1 : q.$2,
    };
    final lists = widget.lists;
    final canSaveTyped = lists != null && lists.canEditServices && widget.canModify && _name.text.trim().isNotEmpty && _inCatalog(_name.text) == null;
    return _EntrySheet(
      title: t('إضافة خدمة', 'Add service'),
      icon: Icons.receipt_long_rounded,
      bottom: GlassBigButton(
        icon: Icons.check_circle_rounded,
        label: t('حفظ الخدمة', 'Save service'),
        color: kGlassTeal,
        onTap: widget.canModify ? _save : null,
      ),
      children: [
        EntrySection(
          title: t('الخدمة', 'Service'),
          icon: Icons.healing_rounded,
          trailing: lists == null
              ? null
              : _ListButton(
                  key: const ValueKey('open-service-list'),
                  label: t('قائمة الخدمات', 'Saved services'),
                  icon: Icons.price_change_rounded,
                  onTap: () async {
                    await showServiceCatalogSheet(context, lists: lists, arabic: widget.arabic, currency: widget.currency);
                    _listsChanged();
                  },
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in catalog)
                    _Pick(
                      label: s.cost > 0 ? '${s.name}  ${_fmt(s.cost)}' : s.name,
                      selected: _name.text.trim() == s.name,
                      onTap: () => _pickService(s),
                    ),
                  for (final n in quickNames)
                    _Pick(
                      label: n,
                      selected: _name.text.trim() == n,
                      onTap: () => setState(() => _name.text = n),
                    ),
                ],
              ),
              if (catalog.isEmpty && lists != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    t('احفظ خدماتك بأسعارها مرة واحدة من «قائمة الخدمات»، وتظهر هنا للاختيار بضغطة.',
                        'Save your services with their prices once in "Saved services", and they show here to pick with one tap.'),
                    style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _name,
                decoration: _field(context, t('اسم الخدمة', 'Service name'), icon: Icons.edit_note_rounded),
                onChanged: (v) {
                  final saved = _inCatalog(v);
                  if (saved != null && saved.cost > 0 && _total.text.trim().isEmpty) _total.text = _fmt(saved.cost);
                  setState(() {});
                },
              ),
              if (canSaveTyped)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('save-typed-service'),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: Text(t('احفظ «${_name.text.trim()}» في قائمة الخدمات', 'Save "${_name.text.trim()}" to saved services')),
                    onPressed: _saveToCatalog,
                  ),
                ),
            ],
          ),
        ),
        EntrySection(
          title: t('المبلغ', 'Amount'),
          icon: Icons.payments_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AmountField(controller: _total, label: t('المبلغ الإجمالي', 'Total amount'), currency: widget.currency, quick: const [], onChanged: () => setState(() {})),
              const SizedBox(height: 10),
              _AmountField(
                controller: _paid,
                label: t('المدفوع الآن', 'Paid now'),
                currency: widget.currency,
                quick: [
                  if (total > 0) (t('كامل المبلغ', 'All of it'), total),
                  if (total > 1) (t('النصف', 'Half'), (total / 2).roundToDouble()),
                  (t('لا شيء', 'Nothing'), 0),
                ],
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 8),
              _MoneyRow(t('المتبقي', 'Left to pay'), money(remaining > 0 ? remaining : 0), color: remaining > 0.5 ? kGlassRed : kGlassTeal, bold: true),
            ],
          ),
        ),
        EntrySection(
          title: t('الطبيب', 'Doctor'),
          icon: Icons.medical_services_rounded,
          trailing: lists == null
              ? null
              : _ListButton(
                  key: const ValueKey('open-doctor-shares'),
                  label: t('نسب الأطباء', "Doctors' shares"),
                  icon: Icons.percent_rounded,
                  onTap: () async {
                    await showDoctorSharesSheet(context, lists: lists, doctors: widget.doctors, arabic: widget.arabic);
                    _listsChanged();
                  },
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DoctorBlock(
                doctors: widget.doctors,
                selected: _doctor,
                onPick: (d) => setState(() => _doctor = d),
                otherController: _otherDoctor,
                t: t,
              ),
              if (pct > 0 && total > 0) ...[
                const SizedBox(height: 10),
                _MoneyRow('${t('حصة الطبيب', "Doctor's share")} (${pct.round()}%)', money(total * pct / 100), color: kGlassTeal),
              ],
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: Icon(_more ? Icons.expand_less_rounded : Icons.tune_rounded),
            label: Text(_more ? t('إخفاء الخيارات الإضافية', 'Hide more options') : t('خيارات إضافية', 'More options')),
            onPressed: () => setState(() => _more = !_more),
          ),
        ),
        if (_more)
          EntrySection(
            title: t('خيارات إضافية', 'More options'),
            icon: Icons.tune_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('القسم', 'Department'), style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).hintColor)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final d in _departments)
                      _Pick(label: widget.arabic ? d.$2 : d.$3, selected: _department == d.$1, onTap: () => setState(() => _department = d.$1)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: CheckboxListTile(
                        title: Text(t('جهاز', 'Device')),
                        value: _isDevice,
                        onChanged: (v) => setState(() => _isDevice = v ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    Expanded(
                      child: CheckboxListTile(
                        title: Text(t('مواد', 'Materials')),
                        value: _isMaterial,
                        onChanged: (v) => setState(() => _isMaterial = v ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
                TextField(controller: _technician, decoration: _field(context, t('الفني (اختياري)', 'Technician (optional)'))),
              ],
            ),
          ),
      ],
    );
  }
}
