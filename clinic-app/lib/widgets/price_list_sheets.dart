part of 'treatment_entry_sheets.dart';

/// The clinic's saved lists that the treatment and add-service windows read from and can edit:
/// services with their prices, and each doctor's fixed percentage.
class PriceLists {
  final ServiceCatalogStore services;
  final DoctorShareStore shares;
  final String clinicId;

  /// Add, change or delete saved services.
  final bool canEditServices;

  /// Change a doctor's fixed percentage (same rule as the clinic accounts screen).
  final bool canEditPercents;

  const PriceLists({
    required this.services,
    required this.shares,
    required this.clinicId,
    this.canEditServices = true,
    this.canEditPercents = true,
  });
}

// ================================================================ services ===

/// Opens the saved services list (add, change price, delete).
Future<void> showServiceCatalogSheet(BuildContext context, {required PriceLists lists, required bool arabic, required String currency}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ServiceCatalogSheet(lists: lists, arabic: arabic, currency: currency),
  );
}

/// Name, price and material cost of one saved service. Returns null when closed.
Future<ServiceItem?> showServiceItemEditor(
  BuildContext context, {
  required bool arabic,
  required String currency,
  ServiceItem? item,
  String? name,
  double? price,
}) {
  String t(String ar, String en) => arabic ? ar : en;
  final nameC = TextEditingController(text: item?.name ?? name ?? '');
  final priceC = TextEditingController(text: (item?.cost ?? price ?? 0) > 0 ? _fmt(item?.cost ?? price!) : '');
  final expenseC = TextEditingController(text: (item?.expense ?? 0) > 0 ? _fmt(item!.expense) : '');
  return showModalBottomSheet<ServiceItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: GlassSheetFrame(
        child: StatefulBuilder(
          builder: (ctx, setLocal) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(item == null ? t('خدمة جديدة في القائمة', 'New saved service') : t('تعديل الخدمة', 'Edit service'),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('catalog-name'),
                controller: nameC,
                autofocus: item == null && (name ?? '').isEmpty,
                decoration: _field(ctx, t('اسم الخدمة', 'Service name'), icon: Icons.edit_note_rounded),
                onChanged: (_) => setLocal(() {}),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('catalog-price'),
                controller: priceC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [GroupedNumberFormatter()],
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                decoration: _field(ctx, t('السعر على المريض', 'Price to patient'), suffix: currency),
                onChanged: (_) => setLocal(() {}),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('catalog-expense'),
                controller: expenseC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [GroupedNumberFormatter()],
                decoration: _field(ctx, t('كلفة المواد على العيادة (اختياري)', 'Material cost to the clinic (optional)'), suffix: currency),
              ),
              const SizedBox(height: 16),
              GlassBigButton(
                icon: Icons.check_circle_rounded,
                label: t('حفظ في القائمة', 'Save to the list'),
                color: kGlassTeal,
                onTap: nameC.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(
                          ctx,
                          item == null
                              ? ServiceItem.create(name: nameC.text.trim(), cost: parseAmount(priceC.text), expense: parseAmount(expenseC.text))
                              : item.copyWith(name: nameC.text.trim(), cost: parseAmount(priceC.text), expense: parseAmount(expenseC.text)),
                        ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ServiceCatalogSheet extends StatefulWidget {
  final PriceLists lists;
  final bool arabic;
  final String currency;

  /// Shown as a full screen (from Settings) instead of a bottom sheet.
  final bool asPage;

  /// Opens the doctors' shares, shown as a row at the top when set.
  final VoidCallback? onOpenShares;
  const ServiceCatalogSheet({super.key, required this.lists, required this.arabic, required this.currency, this.asPage = false, this.onOpenShares});

  @override
  State<ServiceCatalogSheet> createState() => _ServiceCatalogSheetState();
}

class _ServiceCatalogSheetState extends State<ServiceCatalogSheet> {
  final TextEditingController _search = TextEditingController();

  String t(String ar, String en) => widget.arabic ? ar : en;
  ServiceCatalogStore get _store => widget.lists.services;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _edit([ServiceItem? item]) async {
    final updated = await showServiceItemEditor(context, arabic: widget.arabic, currency: widget.currency, item: item);
    if (updated == null || !mounted) return;
    await _store.save(widget.lists.clinicId, updated);
  }

  Future<void> _delete(ServiceItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('حذف ${item.name} من القائمة؟', 'Remove ${item.name} from the list?')),
        content: Text(t('العلاجات المحفوظة سابقاً لا تتغير.', 'Treatments already saved stay as they are.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('حذف', 'Remove'), style: const TextStyle(color: kGlassRed))),
        ],
      ),
    );
    if (ok == true) await _store.remove(widget.lists.clinicId, item.id);
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final q = _search.text.trim().toLowerCase();
    final items = _store.items.where((s) => q.isEmpty || s.name.toLowerCase().contains(q)).toList();
    final canEdit = widget.lists.canEditServices;
    final children = <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
          child: Text(
            t('هذه الأسعار تُضاف تلقائياً في نافذة العلاج الجديد وإضافة الخدمة، ويمكن تغيير السعر لمريض واحد من داخل النافذة.',
                'These prices fill in by themselves in the new treatment and add-service windows. You can still change a price for one patient there.'),
            style: TextStyle(color: hint, fontSize: 13),
          ),
        ),
        if (widget.onOpenShares != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                key: const ValueKey('settings-doctor-shares'),
                leading: const Icon(Icons.percent_rounded, color: kGlassTeal),
                title: Text(t('نسب الأطباء', "Doctors' shares"), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(t('عرض نسبة كل طبيب', "See each doctor's share")),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.onOpenShares,
              ),
            ),
          ),
        if (!_store.savedOnServer)
          _ServerWarning(
            text: _store.serverDropsList
                ? t('الخادم الحالي لا يحفظ هذه القائمة، فهي محفوظة على هذا الجهاز فقط. حدّث تطبيق الخادم وستُرسل القائمة إليه تلقائياً.',
                    'Your server does not keep this list yet, so it is only on this device. Update the server app and the list is sent to it by itself.')
                : t('محفوظة على هذا الجهاز وتُرسل للخادم عند الاتصال', 'Kept on this device and sent to the server when it connects'),
          ),
        if (_store.items.length > 8)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: _search,
              decoration: _field(context, t('بحث', 'Search'), icon: Icons.search_rounded),
              onChanged: (_) => setState(() {}),
            ),
          ),
        if (_store.items.isEmpty)
          GlassEmpty(
            icon: Icons.price_change_outlined,
            text: t('لا توجد خدمات محفوظة بعد. أضف كل خدمة مرة واحدة بسعرها.', 'No saved services yet. Add each service once with its price.'),
          ),
        for (final s in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                onTap: canEdit ? () => _edit(s) : null,
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: s.expense > 0 ? Text('${t('مواد', 'Materials')} ${_fmt(s.expense)} ${widget.currency}') : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${_fmt(s.cost)} ${widget.currency}', style: const TextStyle(fontWeight: FontWeight.w900, color: kGlassTeal)),
                    if (canEdit)
                      IconButton(
                        tooltip: t('حذف', 'Remove'),
                        icon: const Icon(Icons.delete_outline_rounded, color: kGlassRed),
                        onPressed: () => _delete(s),
                      ),
                  ],
                ),
              ),
            ),
          ),
    ];
    final title = t('قائمة الخدمات والأسعار', 'Services and prices');
    final add = GlassBigButton(icon: Icons.add_circle_rounded, label: t('إضافة خدمة للقائمة', 'Add a service'), color: kGlassTeal, onTap: () => _edit());
    if (widget.asPage) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: GlassBackground(
          child: Column(
            children: [
              Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 16), children: children)),
              if (canEdit) SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), child: SizedBox(width: double.infinity, child: add))),
            ],
          ),
        ),
      );
    }
    return _EntrySheet(
      title: title,
      icon: Icons.price_change_rounded,
      bottom: canEdit ? add : GlassBigButton(icon: Icons.check_rounded, label: t('إغلاق', 'Close'), color: kGlassSlate, onTap: () => Navigator.pop(context)),
      children: children,
    );
  }
}

// ======================================================== doctor shares ===

/// Opens the doctors' fixed percentages.
Future<void> showDoctorSharesSheet(BuildContext context, {required PriceLists lists, required List<DoctorOption> doctors, required bool arabic}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DoctorSharesSheet(lists: lists, doctors: doctors, arabic: arabic),
  );
}

class DoctorSharesSheet extends StatefulWidget {
  final PriceLists lists;
  final List<DoctorOption> doctors;
  final bool arabic;

  /// Shown as a full screen (from Settings) instead of a bottom sheet.
  final bool asPage;
  const DoctorSharesSheet({super.key, required this.lists, required this.doctors, required this.arabic, this.asPage = false});

  @override
  State<DoctorSharesSheet> createState() => _DoctorSharesSheetState();
}

class _DoctorSharesSheetState extends State<DoctorSharesSheet> {
  final Map<String, double> _edits = {};
  bool _saving = false;

  String t(String ar, String en) => widget.arabic ? ar : en;
  List<DoctorOption> get _accounts => uniqueDoctors(widget.doctors.where((d) => d.id != null));

  @override
  void initState() {
    super.initState();
    widget.lists.shares.addListener(_changed);
  }

  @override
  void dispose() {
    widget.lists.shares.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }
  double _value(String id) => _edits[id] ?? widget.lists.shares.percentFor(id);

  Future<void> _type(DoctorOption d) async {
    final c = TextEditingController(text: _value(d.id!).round().toString());
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(d.name),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: '%', labelText: t('نسبة الطبيب', "Doctor's share")),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('إلغاء', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.trim())), child: Text(t('تم', 'Done'))),
        ],
      ),
    );
    if (v != null) setState(() => _edits[d.id!] = v.clamp(0, 100).toDouble());
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    for (final e in _edits.entries) {
      if (e.value != widget.lists.shares.percentFor(e.key)) {
        await widget.lists.shares.setPercent(widget.lists.clinicId, e.key, e.value);
      }
    }
    if (!mounted) return;
    if (widget.asPage) {
      setState(() {
        _saving = false;
        _edits.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(widget.lists.shares.savedOnServer
            ? t('حُفظت النسب على الخادم', 'Shares saved on the server')
            : t('حُفظت النسب على هذا الجهاز وتُرسل للخادم عند الاتصال', 'Shares kept on this device and sent to the server when it connects')),
      ));
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final canEdit = widget.lists.canEditPercents;
    final title = t('نسب الأطباء', "Doctors' shares");
    final button = canEdit
        ? GlassBigButton(
            icon: Icons.check_circle_rounded,
            label: _saving ? t('جارٍ الحفظ...', 'Saving...') : t('حفظ النسب', 'Save shares'),
            color: kGlassTeal,
            onTap: _saving || _edits.isEmpty ? null : _save,
          )
        : null;
    final children = <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
          child: Text(
            canEdit
                ? t('نسبة كل طبيب ثابتة وتُختار تلقائياً عند اختياره في العلاج الجديد، ويمكن تغييرها لعلاج واحد من داخل النافذة.',
                    "Each doctor's share is fixed and picked by itself when you choose the doctor in a new treatment. You can still change it for one treatment there.")
                : t('تعديل النسب للمدير فقط.', 'Only an admin can change the shares.'),
            style: TextStyle(color: hint, fontSize: 13),
          ),
        ),
        if (!widget.lists.shares.savedOnServer)
          _ServerWarning(
            text: t('بعض النسب محفوظة على هذا الجهاز فقط وتُرسل للخادم عند الاتصال.',
                'Some shares are only on this device and are sent to the server when it connects.'),
          ),
        if (_accounts.isEmpty)
          GlassEmpty(
            icon: Icons.person_off_rounded,
            text: t('لا يوجد أطباء بحسابات في العيادة بعد.', 'No doctors with clinic accounts yet.'),
          ),
        for (final d in _accounts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  const Icon(Icons.medical_services_rounded, color: kGlassTeal, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w800))),
                  if (canEdit) _RoundStep(icon: Icons.remove_rounded, onTap: () => setState(() => _edits[d.id!] = (_value(d.id!) - 5).clamp(0, 100).toDouble())),
                  InkWell(
                    onTap: canEdit ? () => _type(d) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: Text('${_value(d.id!).round()}%', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: kGlassTeal)),
                    ),
                  ),
                  if (canEdit) _RoundStep(icon: Icons.add_rounded, onTap: () => setState(() => _edits[d.id!] = (_value(d.id!) + 5).clamp(0, 100).toDouble())),
                ],
              ),
            ),
          ),
    ];
    if (widget.asPage) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: GlassBackground(
          child: Column(
            children: [
              Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 16), children: children)),
              if (button != null) SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), child: SizedBox(width: double.infinity, child: button))),
            ],
          ),
        ),
      );
    }
    return _EntrySheet(
      title: title,
      icon: Icons.percent_rounded,
      bottom: button ?? GlassBigButton(icon: Icons.check_rounded, label: t('إغلاق', 'Close'), color: kGlassSlate, onTap: () => Navigator.pop(context)),
      children: children,
    );
  }
}

/// An orange line saying the list is not on the server yet.
class _ServerWarning extends StatelessWidget {
  final String text;
  const _ServerWarning({required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        key: const ValueKey('not-on-server'),
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
        child: Text(text, style: const TextStyle(color: kGlassOrange, fontWeight: FontWeight.w700, fontSize: 13)),
      );
}

