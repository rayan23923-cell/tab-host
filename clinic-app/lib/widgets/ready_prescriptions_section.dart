import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/ready_prescriptions.dart';
import '../models/drug.dart';
import '../providers/prescription_provider.dart';
import '../providers/ready_prescription_provider.dart';

String _norm(String name) => name.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

/// "Ready prescriptions by diagnosis": one chip per diagnosis. A tap adds its drugs (with form,
/// dose, how often and duration already written) to the prescription, where each one can still be
/// changed; tapping a chip that is already on the prescription takes its drugs off again.
/// Long-press shows what is inside, and the doctor can save the current prescription as a new one.
class ReadyPrescriptionsSection extends StatelessWidget {
  final bool isArabic;
  final bool canModify;

  /// The patient's allergies as written in their file, to flag e.g. penicillin before adding.
  final String patientAllergies;

  const ReadyPrescriptionsSection({
    super.key,
    required this.isArabic,
    required this.canModify,
    this.patientAllergies = '',
  });

  String t(String ar, String en) => isArabic ? ar : en;

  /// On the prescription: every drug of [rx] is there with the directions [rx] gives it. A drug
  /// whose dose the doctor changed afterwards no longer counts, so the chip stops looking chosen.
  static bool isApplied(ReadyPrescription rx, List<Drug> selected, bool arabic) {
    if (rx.drugs.isEmpty) return false;
    final have = selected.map((d) => '${_norm(d.name)}|${d.instructions.trim()}').toSet();
    return rx.drugs.every((d) => have.contains('${_norm(d.name)}|${d.directions(arabic).trim()}'));
  }

  /// Puts the prescription back as it was (drugs in order, edited doses, notes).
  static void _restore(PrescriptionProvider provider, List<Drug> drugs, String notes) {
    for (final d in List.of(provider.selectedDrugs)) {
      provider.toggleDrug(d);
    }
    for (final d in drugs) {
      provider.insertDrug(provider.selectedDrugs.length, d);
    }
    provider.setNotes(notes);
  }

  /// The allergy tags of [rx] that match the patient's allergies.
  bool _hasAllergyConflict(ReadyPrescription rx) {
    final allergies = patientAllergies.toLowerCase();
    if (allergies.trim().isEmpty) return false;
    return rx.drugs.any((d) => d.allergyTags.any((tag) => allergies.contains(tag.toLowerCase())));
  }

  Future<void> _toggle(BuildContext context, ReadyPrescription rx) async {
    if (!canModify) return;
    final provider = context.read<PrescriptionProvider>();
    if (isApplied(rx, provider.selectedDrugs, isArabic)) {
      _remove(context, rx);
      return;
    }
    if (_hasAllergyConflict(rx)) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: AlertDialog(
            icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 40),
            title: Text(t('تنبيه حساسية', 'Allergy warning')),
            content: Text(t(
              'في ملف المريض حساسية ($patientAllergies) وهذه الوصفة فيها دواء قد يسببها. هل تريد إضافتها رغم ذلك؟',
              'The patient\'s file lists an allergy ($patientAllergies) and this set has a drug that may cause it. Add it anyway?',
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء', 'Cancel'))),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.orange),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(t('إضافة رغم ذلك', 'Add anyway')),
              ),
            ],
          ),
        ),
      );
      if (go != true || !context.mounted) return;
    }
    _apply(context, rx);
  }

  void _apply(BuildContext context, ReadyPrescription rx) {
    final provider = context.read<PrescriptionProvider>();
    final before = List.of(provider.selectedDrugs);
    final notesBefore = provider.notes;
    var added = 0;
    var updated = 0;
    for (final d in rx.drugs) {
      final directions = d.directions(isArabic);
      // Already prescribed (say ibuprofen from another diagnosis): one line, with this diagnosis' dose.
      final i = provider.selectedDrugs.indexWhere((s) => _norm(s.name) == _norm(d.name));
      if (i >= 0) {
        final current = provider.selectedDrugs[i];
        if (current.instructions.trim() != directions.trim()) {
          provider.replaceDrug(i, current.copyWith(instructions: directions));
          updated++;
        }
        continue;
      }
      final drug = d.toDrug(isArabic);
      // Another drug with the same id would be taken off by toggleDrug, so give it its own.
      final unique = provider.isSelected(drug.id)
          ? Drug(id: '${drug.id}_${DateTime.now().microsecondsSinceEpoch}', name: drug.name, instructions: drug.instructions, category: drug.category, allergyTags: drug.allergyTags)
          : drug;
      provider.insertDrug(provider.selectedDrugs.length, unique);
      added++;
    }
    final advice = rx.notes(isArabic).trim();
    if (advice.isNotEmpty && !provider.notes.contains(advice)) {
      provider.setNotes(provider.notes.trim().isEmpty ? advice : '${provider.notes.trimRight()}\n$advice');
    }

    final changed = added + updated;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
      content: Text(changed == 0
          ? t('أدوية «${rx.title(true)}» موجودة بالوصفة', 'The drugs of "${rx.title(false)}" are already on the prescription')
          : t('«${rx.title(true)}»: أُضيف $added${updated > 0 ? ' وعُدّلت جرعة $updated' : ''}. اضغط على أي دواء لتعديل جرعته.',
              '"${rx.title(false)}": added $added${updated > 0 ? ', updated $updated' : ''}. Tap a drug to change its dose.')),
      action: changed == 0
          ? null
          : SnackBarAction(
              label: t('تراجع', 'Undo'),
              onPressed: () => _restore(provider, before, notesBefore),
            ),
    ));
  }

  void _remove(BuildContext context, ReadyPrescription rx) {
    final provider = context.read<PrescriptionProvider>();
    final names = rx.drugs.map((d) => _norm(d.name)).toSet();
    final before = List.of(provider.selectedDrugs);
    final notesBefore = provider.notes;
    for (final d in before) {
      if (names.contains(_norm(d.name))) provider.toggleDrug(d);
    }
    final advice = rx.notes(isArabic).trim();
    if (advice.isNotEmpty && provider.notes.contains(advice)) {
      provider.setNotes(provider.notes.replaceAll('\n$advice', '').replaceAll(advice, '').trim());
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
      content: Text(t('حُذفت أدوية «${rx.title(true)}» من الوصفة', 'Removed the drugs of "${rx.title(false)}"')),
      action: SnackBarAction(
        label: t('تراجع', 'Undo'),
        onPressed: () => _restore(provider, before, notesBefore),
      ),
    ));
  }

  void _showDetails(BuildContext context, ReadyPrescription rx) {
    final ready = context.read<ReadyPrescriptionProvider>();
    final applied = isApplied(rx, context.read<PrescriptionProvider>().selectedDrugs, isArabic);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 8, 4),
                  child: Row(
                    children: [
                      Icon(rx.builtIn ? Icons.auto_awesome : Icons.bookmark, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(rx.title(isArabic), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    children: [
                      for (var i = 0; i < rx.drugs.length; i++)
                        Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              radius: 14,
                              backgroundColor: scheme.primaryContainer,
                              child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer)),
                            ),
                            title: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(rx.drugs[i].name,
                                  textAlign: isArabic ? TextAlign.right : TextAlign.left,
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                            ),
                            subtitle: Text(rx.drugs[i].directions(isArabic)),
                          ),
                        ),
                      if (rx.notes(isArabic).isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.info_outline, size: 18, color: scheme.secondary),
                              const SizedBox(width: 8),
                              Expanded(child: Text(rx.notes(isArabic))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Row(
                    children: [
                      if (canModify)
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await ready.remove(rx);
                          },
                          icon: Icon(rx.builtIn ? Icons.visibility_off_outlined : Icons.delete_outline, color: Colors.red),
                          label: Text(rx.builtIn ? t('إخفاء', 'Hide') : t('حذف', 'Delete'), style: const TextStyle(color: Colors.red)),
                        ),
                      const Spacer(),
                      if (canModify)
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _toggle(context, rx);
                          },
                          icon: Icon(applied ? Icons.remove_circle_outline : Icons.add),
                          label: Text(applied ? t('إزالة من الوصفة', 'Take off the prescription') : t('إضافة للوصفة', 'Add to prescription')),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _saveCurrent(BuildContext context) async {
    final provider = context.read<PrescriptionProvider>();
    final ready = context.read<ReadyPrescriptionProvider>();
    if (provider.selectedDrugs.isEmpty) return;
    final name = TextEditingController();
    var withNotes = provider.notes.trim().isNotEmpty;
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Text(t('حفظ كوصفة جاهزة', 'Save as a ready prescription')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('ستُحفظ الأدوية الحالية (${provider.selectedDrugs.length}) بجرعاتها، وتظهر كزر في أعلى الوصفة.',
                        'The ${provider.selectedDrugs.length} drugs on the prescription are saved with their doses and shown as a chip.'),
                    style: TextStyle(color: Theme.of(ctx).hintColor, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: t('التشخيص / اسم الوصفة', 'Diagnosis / name'),
                      hintText: t('مثلاً: بعد سحب العصب', 'e.g. After root canal'),
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (v) => Navigator.pop(ctx, v),
                  ),
                  if (provider.notes.trim().isNotEmpty)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: withNotes,
                      onChanged: (v) => setState(() => withNotes = v ?? false),
                      title: Text(t('احفظ الملاحظات معها', 'Keep the notes with it')),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('إلغاء', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, name.text), child: Text(t('حفظ', 'Save'))),
            ],
          ),
        ),
      ),
    );
    if (title == null || title.trim().isEmpty || !context.mounted) return;
    final replacing = ready.hasCustomTitled(title);
    await ready.saveCustom(title, provider.selectedDrugs, notes: withNotes ? provider.notes : '');
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(replacing
          ? t('حُدّثت الوصفة الجاهزة «${title.trim()}»', 'Updated "${title.trim()}"')
          : t('حُفظت «${title.trim()}» في الوصفات الجاهزة', 'Saved "${title.trim()}" to ready prescriptions')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final ready = context.watch<ReadyPrescriptionProvider>();
    final selected = context.watch<PrescriptionProvider>().selectedDrugs;
    final scheme = Theme.of(context).colorScheme;
    final items = ready.visible;

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.primary.withOpacity(0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => ready.setCollapsed(!ready.collapsed),
              child: Container(
                color: scheme.primary.withOpacity(0.07),
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 10),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, color: scheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t('وصفات جاهزة حسب التشخيص', 'Ready prescriptions by diagnosis'),
                              style: TextStyle(fontWeight: FontWeight.bold, color: scheme.primary)),
                          if (!ready.collapsed)
                            Text(
                              t('تُضاف أدويتها بجرعاتها ويمكنك تعديلها · اضغط مطوّلاً للتفاصيل',
                                  'Adds its drugs with doses, all editable · long-press for details'),
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).hintColor),
                            ),
                        ],
                      ),
                    ),
                    Icon(ready.collapsed ? Icons.expand_more : Icons.expand_less, color: scheme.primary),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              child: ready.collapsed
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final rx in items) _chip(context, rx, isApplied(rx, selected, isArabic), scheme),
                          if (canModify)
                            ActionChip(
                              avatar: Icon(Icons.bookmark_add_outlined, size: 18, color: selected.isEmpty ? null : scheme.primary),
                              label: Text(t('حفظ الحالية كوصفة جاهزة', 'Save current as ready')),
                              tooltip: selected.isEmpty ? t('أضف أدوية أولاً', 'Add drugs first') : null,
                              onPressed: selected.isEmpty ? null : () => _saveCurrent(context),
                              side: BorderSide(color: scheme.primary.withOpacity(0.4), style: BorderStyle.solid),
                            ),
                          if (ready.hiddenCount > 0)
                            ActionChip(
                              avatar: const Icon(Icons.visibility_outlined, size: 18),
                              label: Text(t('إظهار المخفية (${ready.hiddenCount})', 'Show hidden (${ready.hiddenCount})')),
                              onPressed: ready.showHidden,
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, ReadyPrescription rx, bool applied, ColorScheme scheme) {
    final conflict = _hasAllergyConflict(rx);
    return GestureDetector(
        onLongPress: () => _showDetails(context, rx),
        onSecondaryTap: () => _showDetails(context, rx),
        child: FilterChip(
          showCheckmark: false,
          selected: applied,
          avatar: conflict
              ? const Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange)
              : applied
                  ? Icon(Icons.check_circle, size: 18, color: scheme.primary)
                  : (rx.builtIn ? null : Icon(Icons.bookmark, size: 16, color: scheme.primary)),
          label: Text(rx.title(isArabic)),
          labelStyle: TextStyle(
            fontWeight: applied ? FontWeight.bold : FontWeight.w500,
            color: applied ? scheme.primary : null,
          ),
          selectedColor: scheme.primary.withOpacity(0.14),
          side: BorderSide(color: applied ? scheme.primary : scheme.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          onSelected: canModify ? (_) => _toggle(context, rx) : null,
        ),
    );
  }
}
