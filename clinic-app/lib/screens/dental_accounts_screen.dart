import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/clinic_user.dart';
import '../models/cost.dart';
import '../providers/cost_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../services/doctor_share_store.dart';

/// Dental clinic accounts: the patients who still owe money (debtors) and each doctor's share
/// of what came in, in the same glassy, big-button look as the dental chart.
class DentalAccountsScreen extends StatefulWidget {
  /// 0 = debtors, 1 = doctors' shares.
  final int initialTab;
  const DentalAccountsScreen({super.key, this.initialTab = 0});

  @override
  State<DentalAccountsScreen> createState() => _DentalAccountsScreenState();
}

enum _Period { today, month, lastMonth, all }

class _DentalAccountsScreenState extends State<DentalAccountsScreen> {
  late int _tab = widget.initialTab;
  _Period _period = _Period.month;
  String _search = '';
  final DoctorShareStore _shares = DoctorShareStore();

  @override
  void initState() {
    super.initState();
    _shares.addListener(_onShares);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final clinicId = context.read<PermissionProvider>().currentUser?.clinicId ?? 'main_clinic';
      _shares.load(clinicId);
    });
  }

  void _onShares() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _shares.removeListener(_onShares);
    super.dispose();
  }

  bool get _ar => context.read<L10nProvider>().isArabic;
  String _t(String ar, String en) => _ar ? ar : en;

  @override
  Widget build(BuildContext context) {
    context.watch<L10nProvider>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('حسابات عيادة الأسنان', 'Dental clinic accounts')),
        actions: [
          IconButton(
            tooltip: _t('تحديث', 'Refresh'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              context.read<CostProvider>().fetchInitialCosts();
              final clinicId = context.read<PermissionProvider>().currentUser?.clinicId ?? 'main_clinic';
              _shares.load(clinicId);
            },
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? const [Color(0xFF151C22), Color(0xFF1B252E)]
                : const [Color(0xFFEAF4FB), Color(0xFFF7FBFE), Color(0xFFEAF4FB)],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: _TabSwitch(
                  index: _tab,
                  labels: [_t('المديونون', 'Debtors'), _t('نسب الأطباء', "Doctors' shares")],
                  icons: const [Icons.account_balance_wallet_rounded, Icons.medical_services_rounded],
                  onChanged: (i) => setState(() => _tab = i),
                ),
              ),
              Expanded(child: _tab == 0 ? _buildDebtors(context) : _buildDoctors(context)),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------- helpers ---

  String _money(double v) {
    final cur = context.read<CostProvider>().currency;
    return '${NumberFormat('#,##0', 'en').format(v.round())} $cur';
  }

  String _patientName(String id) {
    final p = context.read<PatientProvider>().getPatientById(id);
    if (p != null && p.name.trim().isNotEmpty) return p.name;
    return _t('مريض', 'Patient');
  }

  String? _patientPhone(String id) => context.read<PatientProvider>().getPatientById(id)?.phone;

  List<ClinicUser> _doctorUsers() {
    final users = context.read<PermissionProvider>().users;
    return users
        .where((u) => u.isActive && (u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist))
        .toList();
  }

  String _doctorName(String id) {
    final users = context.read<PermissionProvider>().users;
    for (final u in users) {
      if (u.id == id) return u.username;
    }
    // Older records kept whatever was typed in the doctor field.
    return id;
  }

  bool _inPeriod(DateTime d) {
    final now = DateTime.now();
    switch (_period) {
      case _Period.today:
        return d.year == now.year && d.month == now.month && d.day == now.day;
      case _Period.month:
        return d.year == now.year && d.month == now.month;
      case _Period.lastMonth:
        final lm = DateTime(now.year, now.month - 1);
        return d.year == lm.year && d.month == lm.month;
      case _Period.all:
        return true;
    }
  }

  // ------------------------------------------------------------- debtors ---

  Widget _buildDebtors(BuildContext context) {
    final costs = context.watch<CostProvider>().costs;
    context.watch<PatientProvider>();
    final byPatient = <String, List<Cost>>{};
    for (final c in costs) {
      byPatient.putIfAbsent(c.patientId, () => []).add(c);
    }
    final debtors = <_Debtor>[];
    byPatient.forEach((pid, list) {
      final total = list.fold(0.0, (s, c) => s + c.totalAmount);
      final paid = list.fold(0.0, (s, c) => s + c.paidAmount);
      final owed = total - paid;
      if (owed > 0.5) {
        list.sort((a, b) => a.date.compareTo(b.date));
        debtors.add(_Debtor(pid, _patientName(pid), _patientPhone(pid), total, paid, owed, list));
      }
    });
    debtors.sort((a, b) => b.owed.compareTo(a.owed));
    final q = _search.trim().toLowerCase();
    final shown = q.isEmpty
        ? debtors
        : debtors.where((d) => d.name.toLowerCase().contains(q) || (d.phone ?? '').contains(q)).toList();
    final totalOwed = debtors.fold(0.0, (s, d) => s + d.owed);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      children: [
        _GlassCard(
          child: Row(
            children: [
              Expanded(
                child: _Stat(
                  label: _t('مجموع الديون', 'Total owed'),
                  value: _money(totalOwed),
                  color: const Color(0xFFD64545),
                  big: true,
                ),
              ),
              Container(width: 1, height: 48, color: const Color(0x225B7A99)),
              Expanded(
                child: _Stat(
                  label: _t('عدد المديونين', 'Debtors'),
                  value: '${debtors.length}',
                  color: const Color(0xFF0F766E),
                  big: true,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: TextField(
            decoration: InputDecoration(
              border: InputBorder.none,
              icon: const Icon(Icons.search_rounded),
              hintText: _t('ابحث بالاسم أو الهاتف', 'Search name or phone'),
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: [
                const Icon(Icons.verified_rounded, size: 64, color: Color(0xFF14B8A6)),
                const SizedBox(height: 12),
                Text(
                  debtors.isEmpty ? _t('لا توجد ديون، كل المرضى مسددون', 'No debts, everyone has paid') : _t('لا نتائج', 'No results'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        for (final d in shown) ...[
          _DebtorCard(
            debtor: d,
            money: _money,
            t: _t,
            doctorName: _doctorName,
            onPay: context.read<PermissionProvider>().canModifyData ? () => _pay(d) : null,
            onOpen: () => Navigator.pushNamed(context, '/patient_details', arguments: d.patientId),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Future<void> _pay(_Debtor d) async {
    final controller = TextEditingController(text: d.owed.round().toString());
    final amount = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: _SheetFrame(
            child: StatefulBuilder(builder: (ctx, setSheet) {
              void setAmount(double v) {
                controller.text = v.round().toString();
                setSheet(() {});
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_t('تسديد دين', 'Receive payment'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(d.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 4),
                  Text('${_t('المتبقي عليه', 'Still owes')}: ${_money(d.owed)}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD64545), fontWeight: FontWeight.w700)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                    decoration: InputDecoration(
                      filled: true,
                      suffixText: context.read<CostProvider>().currency,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(label: Text(_t('كامل المبلغ', 'All of it')), onPressed: () => setAmount(d.owed)),
                      ActionChip(label: Text(_t('النصف', 'Half')), onPressed: () => setAmount(d.owed / 2)),
                      for (final v in const [5000.0, 10000.0, 25000.0, 50000.0])
                        if (v < d.owed) ActionChip(label: Text(NumberFormat('#,##0', 'en').format(v)), onPressed: () => setAmount(v)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _BigButton(
                    icon: Icons.check_circle_rounded,
                    label: _t('تأكيد التسديد', 'Confirm payment'),
                    color: const Color(0xFF0F766E),
                    onTap: () {
                      final v = double.tryParse(controller.text) ?? 0;
                      if (v <= 0) return;
                      Navigator.pop(ctx, v > d.owed ? d.owed : v);
                    },
                  ),
                ],
              );
            }),
          ),
        );
      },
    );
    if (amount == null || amount <= 0 || !mounted) return;
    final provider = context.read<CostProvider>();
    var left = amount;
    // Oldest unpaid services first.
    for (final c in d.costs) {
      if (left <= 0) break;
      final rem = c.remainingAmount;
      if (rem <= 0) continue;
      final take = rem < left ? rem : left;
      await provider.updateCost(c.copyWith(paidAmount: c.paidAmount + take));
      left -= take;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${_t('تم تسجيل', 'Recorded')} ${_money(amount)} - ${d.name}')));
  }

  // ------------------------------------------------------------- doctors ---

  Widget _buildDoctors(BuildContext context) {
    final perms = context.watch<PermissionProvider>();
    final costs = context.watch<CostProvider>().costs;
    final canSeeAll = perms.canAccess('cost') || perms.canAccess('accountant') || perms.canAccess('system_users');
    final canEdit = perms.canModifyData && (perms.currentUser?.defaultRole == UserRole.admin || perms.canAccess('system_users'));
    final me = perms.currentUser?.id;

    final income = <String, double>{};
    final billed = <String, double>{};
    final visits = <String, int>{};
    var unassigned = 0.0;
    var totalIn = 0.0;
    for (final c in costs) {
      if (!_inPeriod(c.date)) continue;
      totalIn += c.paidAmount;
      final id = c.doctorId?.trim();
      if (id == null || id.isEmpty) {
        unassigned += c.paidAmount;
        continue;
      }
      income[id] = (income[id] ?? 0) + c.paidAmount;
      billed[id] = (billed[id] ?? 0) + c.totalAmount;
      visits[id] = (visits[id] ?? 0) + 1;
    }
    final ids = <String>{..._doctorUsers().map((u) => u.id), ...income.keys};
    var rows = ids
        .map((id) => _DoctorRow(
              id: id,
              name: _doctorName(id),
              percent: _shares.percentFor(id),
              income: income[id] ?? 0,
              billed: billed[id] ?? 0,
              visits: visits[id] ?? 0,
            ))
        .toList()
      ..sort((a, b) => b.income.compareTo(a.income));
    if (!canSeeAll) rows = rows.where((r) => r.id == me).toList();
    final doctorsTotal = rows.fold(0.0, (s, r) => s + r.share);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final p in _Period.values) ...[
                ChoiceChip(
                  label: Text(_periodLabel(p)),
                  selected: _period == p,
                  onSelected: (_) => setState(() => _period = p),
                  labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (canSeeAll)
          _GlassCard(
            child: Column(
              children: [
                _Stat(label: _t('الوارد الكلي', 'Total income'), value: _money(totalIn), color: const Color(0xFF2F6FDB), big: true),
                const SizedBox(height: 12),
                _SplitBar(parts: [
                  _Part(doctorsTotal, const Color(0xFF14B8A6)),
                  _Part((totalIn - doctorsTotal).clamp(0, double.infinity).toDouble(), const Color(0xFF2F6FDB)),
                ]),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _Stat(label: _t('حصص الأطباء', "Doctors' shares"), value: _money(doctorsTotal), color: const Color(0xFF0F766E), dot: const Color(0xFF14B8A6))),
                    Expanded(child: _Stat(label: _t('صافي العيادة', 'Clinic keeps'), value: _money(totalIn - doctorsTotal), color: const Color(0xFF2F6FDB), dot: const Color(0xFF2F6FDB))),
                  ],
                ),
                if (unassigned > 0.5) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${_t('منها بدون طبيب محدد', 'Of which no doctor set')}: ${_money(unassigned)}',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Text(
              _t('لا يوجد أطباء بعد. أضف الأطباء من إدارة المستخدمين، ثم اختر الطبيب عند إضافة خدمة للمريض.',
                  'No doctors yet. Add them under system users, then pick the doctor when adding a service to a patient.'),
              textAlign: TextAlign.center,
            ),
          ),
        for (final r in rows) ...[
          _DoctorCard(
            row: r,
            money: _money,
            t: _t,
            onEditPercent: canEdit ? () => _editPercent(r) : null,
          ),
          const SizedBox(height: 10),
        ],
        if (!_shares.savedOnServer && _shares.loaded)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _t('النسب محفوظة على هذا الجهاز فقط حتى يتصل بالسيرفر.', 'Percentages are saved on this device until the server is reachable.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
          ),
      ],
    );
  }

  String _periodLabel(_Period p) {
    switch (p) {
      case _Period.today:
        return _t('اليوم', 'Today');
      case _Period.month:
        return _t('هذا الشهر', 'This month');
      case _Period.lastMonth:
        return _t('الشهر الماضي', 'Last month');
      case _Period.all:
        return _t('الكل', 'All time');
    }
  }

  Future<void> _editPercent(_DoctorRow r) async {
    var value = r.percent;
    final result = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SheetFrame(
        child: StatefulBuilder(builder: (ctx, setSheet) {
          void set(double v) => setSheet(() => value = v.clamp(0, 100).toDouble());
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${_t('نسبة الطبيب', "Doctor's percentage")} - ${r.name}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _RoundIconButton(icon: Icons.remove_rounded, onTap: () => set(value - 5)),
                  const SizedBox(width: 20),
                  Text('${value.round()}%', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: Color(0xFF0F766E))),
                  const SizedBox(width: 20),
                  _RoundIconButton(icon: Icons.add_rounded, onTap: () => set(value + 5)),
                ],
              ),
              Slider(value: value, min: 0, max: 100, divisions: 100, onChanged: set),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  for (final p in const [20.0, 25.0, 30.0, 35.0, 40.0, 50.0])
                    ChoiceChip(label: Text('${p.round()}%'), selected: value.round() == p.round(), onSelected: (_) => set(p)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${_t('من وارد', 'Of')} ${_money(r.income)} ${_t('يأخذ', 'they get')} ${_money(r.income * value / 100)}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              _BigButton(icon: Icons.save_rounded, label: _t('حفظ', 'Save'), color: const Color(0xFF0F766E), onTap: () => Navigator.pop(ctx, value)),
            ],
          );
        }),
      ),
    );
    if (result == null || !mounted) return;
    final clinicId = context.read<PermissionProvider>().currentUser?.clinicId ?? 'main_clinic';
    await _shares.setPercent(clinicId, r.id, result);
  }
}

// ------------------------------------------------------------------ data ---

class _Debtor {
  final String patientId;
  final String name;
  final String? phone;
  final double total;
  final double paid;
  final double owed;
  final List<Cost> costs;
  _Debtor(this.patientId, this.name, this.phone, this.total, this.paid, this.owed, this.costs);
}

class _DoctorRow {
  final String id;
  final String name;
  final double percent;
  final double income;
  final double billed;
  final int visits;
  _DoctorRow({required this.id, required this.name, required this.percent, required this.income, required this.billed, required this.visits});
  double get share => income * percent / 100;
}

// --------------------------------------------------------------- widgets ---

BoxDecoration glassDecoration(BuildContext context, {double radius = 24}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark ? const [Color(0x33FFFFFF), Color(0x14FFFFFF)] : const [Color(0xE6FFFFFF), Color(0xB3EEF5FA)],
    ),
    border: Border.all(color: dark ? const Color(0x33FFFFFF) : const Color(0xCCFFFFFF), width: 1.2),
    boxShadow: [
      BoxShadow(color: const Color(0xFF5B7A99).withOpacity(dark ? 0.25 : 0.14), blurRadius: 18, offset: const Offset(0, 6)),
    ],
  );
}

class _GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _GlassCard({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(decoration: glassDecoration(context), padding: padding, child: child);
}

class _SheetFrame extends StatelessWidget {
  final Widget child;
  const _SheetFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      decoration: glassDecoration(context, radius: 28).copyWith(
        color: Theme.of(context).colorScheme.surface,
        gradient: null,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0x335B7A99), borderRadius: BorderRadius.circular(3))),
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _TabSwitch extends StatelessWidget {
  final int index;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onChanged;
  const _TabSwitch({required this.index, required this.labels, required this.icons, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: glassDecoration(context, radius: 22),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: i == index ? const LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF14B8A6)]) : null,
                    boxShadow: i == index ? const [BoxShadow(color: Color(0x330F766E), blurRadius: 10, offset: Offset(0, 4))] : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icons[i], size: 20, color: i == index ? Colors.white : const Color(0xFF5B7A99)),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          labels[i],
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: i == index ? Colors.white : null),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool big;
  final Color? dot;
  const _Stat({required this.label, required this.value, required this.color, this.big = false, this.dot});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (dot != null) ...[
              Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Flexible(child: Text(label, style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor, fontWeight: FontWeight.w600))),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: TextStyle(fontSize: big ? 26 : 18, fontWeight: FontWeight.w900, color: color)),
        ),
      ],
    );
  }
}

class _Part {
  final double value;
  final Color color;
  const _Part(this.value, this.color);
}

class _SplitBar extends StatelessWidget {
  final List<_Part> parts;
  const _SplitBar({required this.parts});

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0.0, (s, p) => s + p.value);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 14,
        child: total <= 0
            ? Container(color: const Color(0x225B7A99))
            : Row(
                children: [
                  for (final p in parts)
                    if (p.value > 0) Expanded(flex: (p.value / total * 1000).round().clamp(1, 1000), child: Container(color: p.color)),
                ],
              ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool outlined;
  const _BigButton({required this.icon, required this.label, required this.color, this.onTap, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: outlined ? color.withOpacity(0.08) : (enabled ? color : color.withOpacity(0.4)),
            border: outlined ? Border.all(color: color.withOpacity(0.5), width: 1.4) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: outlined ? color : Colors.white, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: outlined ? color : Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x1A0F766E),
      shape: const CircleBorder(),
      child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(14), child: Icon(icon, size: 28, color: const Color(0xFF0F766E)))),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  final List<Color> colors;
  final IconData? icon;
  const _Avatar({required this.name, required this.colors, this.icon});

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        boxShadow: [BoxShadow(color: colors.last.withOpacity(0.35), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, color: Colors.white, size: 26)
          : Text(letter, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
    );
  }
}

class _DebtorCard extends StatefulWidget {
  final _Debtor debtor;
  final String Function(double) money;
  final String Function(String, String) t;
  final String Function(String) doctorName;
  final VoidCallback? onPay;
  final VoidCallback onOpen;
  const _DebtorCard({required this.debtor, required this.money, required this.t, required this.doctorName, required this.onPay, required this.onOpen});

  @override
  State<_DebtorCard> createState() => _DebtorCardState();
}

class _DebtorCardState extends State<_DebtorCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.debtor;
    final t = widget.t;
    final paidFraction = d.total <= 0 ? 0.0 : (d.paid / d.total).clamp(0.0, 1.0);
    final last = d.costs.isEmpty ? null : d.costs.last.date;
    final days = last == null ? 0 : DateTime.now().difference(last).inDays;
    final ageColor = days > 60 ? const Color(0xFFD64545) : (days > 30 ? const Color(0xFFE08A1E) : const Color(0xFF14B8A6));
    return Container(
      decoration: glassDecoration(context),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                children: [
                  _Avatar(name: d.name, colors: const [Color(0xFFFF9A8B), Color(0xFFD64545)]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: ageColor, shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                [
                                  if ((d.phone ?? '').isNotEmpty) d.phone!,
                                  if (last != null) DateFormat('yyyy/MM/dd', 'en').format(last),
                                ].join('  •  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(t('عليه', 'Owes'), style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
                      Text(widget.money(d.owed), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFFD64545))),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: paidFraction,
                    minHeight: 8,
                    backgroundColor: const Color(0x33D64545),
                    valueColor: const AlwaysStoppedAnimation(Color(0xFF14B8A6)),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text('${t('دفع', 'Paid')} ${widget.money(d.paid)}', style: const TextStyle(fontSize: 12, color: Color(0xFF0F766E), fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text('${t('من', 'of')} ${widget.money(d.total)}', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
                  ],
                ),
              ],
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _open ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Column(
                children: [
                  for (final c in d.costs.reversed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(c.remainingAmount > 0.5 ? Icons.pending_rounded : Icons.check_circle_rounded,
                              size: 18, color: c.remainingAmount > 0.5 ? const Color(0xFFE08A1E) : const Color(0xFF14B8A6)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.serviceName.isEmpty ? '-' : c.serviceName, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  [
                                    DateFormat('yyyy/MM/dd', 'en').format(c.date),
                                    if ((c.doctorId ?? '').trim().isNotEmpty) widget.doctorName(c.doctorId!.trim()),
                                  ].join('  •  '),
                                  style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor),
                                ),
                              ],
                            ),
                          ),
                          Text(widget.money(c.totalAmount), style: const TextStyle(fontWeight: FontWeight.w700)),
                          if (c.remainingAmount > 0.5) ...[
                            const SizedBox(width: 6),
                            Text('(${widget.money(c.remainingAmount)})', style: const TextStyle(fontSize: 12, color: Color(0xFFD64545))),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: _BigButton(icon: Icons.payments_rounded, label: t('تسديد', 'Pay'), color: const Color(0xFF0F766E), onTap: widget.onPay),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _BigButton(icon: Icons.folder_shared_rounded, label: t('الملف', 'File'), color: const Color(0xFF2F6FDB), outlined: true, onTap: widget.onOpen),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DoctorCard extends StatelessWidget {
  final _DoctorRow row;
  final String Function(double) money;
  final String Function(String, String) t;
  final VoidCallback? onEditPercent;
  const _DoctorCard({required this.row, required this.money, required this.t, this.onEditPercent});

  @override
  Widget build(BuildContext context) {
    final r = row;
    return Container(
      decoration: glassDecoration(context),
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              const _Avatar(name: '', colors: [Color(0xFF5EEAD4), Color(0xFF0F766E)], icon: Icons.medical_services_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    Text('${r.visits} ${t('خدمة', 'services')}', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
                  ],
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(30),
                onTap: onEditPercent,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    gradient: const LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF14B8A6)]),
                    boxShadow: const [BoxShadow(color: Color(0x330F766E), blurRadius: 8, offset: Offset(0, 3))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${r.percent.round()}%', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                      if (onEditPercent != null) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.edit_rounded, color: Colors.white, size: 16),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _SplitBar(parts: [
            _Part(r.share, const Color(0xFF14B8A6)),
            _Part(r.income - r.share, const Color(0xFF2F6FDB)),
          ]),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _Stat(label: t('الوارد', 'Income'), value: money(r.income), color: Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF1F2A33))),
              Expanded(child: _Stat(label: t('نسبة الطبيب', "Doctor's share"), value: money(r.share), color: const Color(0xFF0F766E), dot: const Color(0xFF14B8A6))),
              Expanded(child: _Stat(label: t('للعيادة', 'Clinic'), value: money(r.income - r.share), color: const Color(0xFF2F6FDB), dot: const Color(0xFF2F6FDB))),
            ],
          ),
          if (r.billed - r.income > 0.5) ...[
            const SizedBox(height: 8),
            Text('${t('غير مقبوض بعد من مرضاه', 'Not yet collected from their patients')}: ${money(r.billed - r.income)}',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ],
        ],
      ),
    );
  }
}
