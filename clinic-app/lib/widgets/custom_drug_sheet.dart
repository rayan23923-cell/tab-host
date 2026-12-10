import 'package:flutter/material.dart';

import '../models/drug.dart';

/// One dosage form (tablet, syrup, ...) with the dose amounts that make sense for it.
class DrugForm {
  final String key;
  final String en; // also the word added to the drug name, like the national catalog does
  final String ar;
  final IconData icon;
  final List<DoseOption> doses;
  final bool topical; // creams etc.: "apply" instead of "take"
  final List<String> keywords;

  const DrugForm(this.key, this.en, this.ar, this.icon, this.doses, this.keywords, {this.topical = false});
}

class DoseOption {
  final String ar;
  final String en;
  const DoseOption(this.ar, this.en);
}

class _Choice {
  final String ar;
  final String en;
  const _Choice(this.ar, this.en);
}

const List<DrugForm> kDrugForms = [
  DrugForm('tablet', 'Tablet', 'حبوب', Icons.circle_outlined, [
    DoseOption('نصف حبة', '½ tablet'),
    DoseOption('حبة واحدة', '1 tablet'),
    DoseOption('حبتان', '2 tablets'),
  ], ['tab', 'tablet', 'حبوب', 'حبة', 'اقراص', 'أقراص', 'قرص']),
  DrugForm('capsule', 'Capsule', 'كبسول', Icons.medication_outlined, [
    DoseOption('كبسولة واحدة', '1 capsule'),
    DoseOption('كبسولتان', '2 capsules'),
  ], ['cap', 'capsule', 'كبسول']),
  DrugForm('syrup', 'Syrup', 'شراب', Icons.local_drink_outlined, [
    DoseOption('2.5 مل', '2.5 ml'),
    DoseOption('5 مل', '5 ml'),
    DoseOption('7.5 مل', '7.5 ml'),
    DoseOption('10 مل', '10 ml'),
  ], ['syr', 'syrup', 'شراب']),
  DrugForm('suspension', 'Suspension', 'معلق', Icons.science_outlined, [
    DoseOption('2.5 مل', '2.5 ml'),
    DoseOption('5 مل', '5 ml'),
    DoseOption('7.5 مل', '7.5 ml'),
    DoseOption('10 مل', '10 ml'),
  ], ['susp', 'suspension', 'معلق']),
  DrugForm('drops', 'Drops', 'قطرة', Icons.water_drop_outlined, [
    DoseOption('قطرة واحدة', '1 drop'),
    DoseOption('قطرتان', '2 drops'),
    DoseOption('3 قطرات', '3 drops'),
    DoseOption('5 قطرات', '5 drops'),
  ], ['drop', 'drops', 'gtt', 'قطرة', 'قطره']),
  DrugForm('spray', 'Spray', 'بخاخ', Icons.air, [
    DoseOption('بخة واحدة', '1 puff'),
    DoseOption('بختان', '2 puffs'),
  ], ['spray', 'inhaler', 'puff', 'بخاخ']),
  DrugForm('cream', 'Cream', 'كريم', Icons.back_hand_outlined, [
    DoseOption('طبقة رقيقة', 'a thin layer'),
  ], ['cream', 'كريم'], topical: true),
  DrugForm('ointment', 'Ointment', 'مرهم', Icons.back_hand_outlined, [
    DoseOption('طبقة رقيقة', 'a thin layer'),
  ], ['oint', 'ointment', 'paste', 'orabase', 'مرهم', 'معجون'], topical: true),
  DrugForm('gel', 'Gel', 'جل', Icons.back_hand_outlined, [
    DoseOption('طبقة رقيقة', 'a thin layer'),
  ], ['gel', 'جل', 'جيل'], topical: true),
  DrugForm('mouthwash', 'Mouthwash', 'غسول فم', Icons.wash_outlined, [
    DoseOption('مضمضة 10 مل', 'rinse with 10 ml'),
    DoseOption('مضمضة 15 مل', 'rinse with 15 ml'),
  ], ['mouthwash', 'wash', 'غسول', 'مضمضة'], topical: true),
  DrugForm('suppository', 'Suppository', 'تحاميل', Icons.straighten, [
    DoseOption('تحميلة واحدة', '1 suppository'),
  ], ['supp', 'suppository', 'تحاميل', 'تحميلة']),
  DrugForm('injection', 'Injection', 'حقن', Icons.vaccines_outlined, [
    DoseOption('حقنة واحدة', '1 injection'),
    DoseOption('أمبولة واحدة', '1 ampoule'),
  ], ['inj', 'injection', 'amp', 'ampoule', 'vial', 'حقن', 'حقنة', 'ابرة', 'إبرة']),
  DrugForm('sachet', 'Sachet', 'أكياس', Icons.inventory_2_outlined, [
    DoseOption('كيس واحد', '1 sachet'),
  ], ['sachet', 'sach', 'أكياس', 'اكياس', 'كيس']),
];

const List<_Choice> _kFrequencies = [
  _Choice('مرة يومياً', 'once daily'),
  _Choice('مرتين يومياً', 'twice daily'),
  _Choice('3 مرات يومياً', '3 times daily'),
  _Choice('4 مرات يومياً', '4 times daily'),
  _Choice('كل 6 ساعات', 'every 6 hours'),
  _Choice('كل 8 ساعات', 'every 8 hours'),
  _Choice('كل 12 ساعة', 'every 12 hours'),
  _Choice('عند الحاجة', 'when needed'),
];

const List<_Choice> _kTimings = [
  _Choice('قبل الأكل', 'before meals'),
  _Choice('بعد الأكل', 'after meals'),
  _Choice('مع الأكل', 'with meals'),
  _Choice('قبل النوم', 'at bedtime'),
];

const List<_Choice> _kDurations = [
  _Choice('لمدة 3 أيام', 'for 3 days'),
  _Choice('لمدة 5 أيام', 'for 5 days'),
  _Choice('لمدة 7 أيام', 'for 7 days'),
  _Choice('لمدة 10 أيام', 'for 10 days'),
  _Choice('لمدة 14 يوماً', 'for 14 days'),
];

/// Guesses the dosage form from words in the drug name ("Augmentin syrup" -> syrup).
DrugForm? guessDrugForm(String name) {
  final words = name.toLowerCase().split(RegExp(r'[\s\.,()\-/]+')).where((w) => w.isNotEmpty).toSet();
  for (final form in kDrugForms) {
    for (final k in form.keywords) {
      if (words.contains(k)) return form;
    }
  }
  return null;
}

class CustomDrugResult {
  final Drug drug;
  final bool saveToCatalog;
  const CustomDrugResult(this.drug, this.saveToCatalog);
}

/// Bottom sheet for a drug that isn't in any list (or to change the dose of one already on the
/// prescription): pick the form, dose, how many times a day, timing and duration, and the
/// instructions line is written for you (and can still be edited by hand).
Future<CustomDrugResult?> showCustomDrugSheet(
  BuildContext context, {
  required String initialName,
  required bool isArabic,
  Drug? existing,
  bool allowSaveToCatalog = true,
}) {
  return showModalBottomSheet<CustomDrugResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _CustomDrugSheet(
      initialName: initialName,
      isArabic: isArabic,
      existing: existing,
      allowSaveToCatalog: allowSaveToCatalog,
    ),
  );
}

class _CustomDrugSheet extends StatefulWidget {
  final String initialName;
  final bool isArabic;
  final Drug? existing;
  final bool allowSaveToCatalog;

  const _CustomDrugSheet({
    required this.initialName,
    required this.isArabic,
    this.existing,
    required this.allowSaveToCatalog,
  });

  @override
  State<_CustomDrugSheet> createState() => _CustomDrugSheetState();
}

class _CustomDrugSheetState extends State<_CustomDrugSheet> {
  late final TextEditingController _name;
  late final TextEditingController _instructions;
  DrugForm? _form;
  DoseOption? _dose;
  _Choice? _frequency;
  _Choice? _timing;
  _Choice? _duration;
  bool _saveToCatalog = false;

  bool get ar => widget.isArabic;
  String t(String a, String e) => ar ? a : e;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName.trim());
    _instructions = TextEditingController(text: widget.existing?.instructions ?? '');
    _setForm(guessDrugForm(widget.initialName), regenerate: false);
  }

  @override
  void dispose() {
    _name.dispose();
    _instructions.dispose();
    super.dispose();
  }

  void _setForm(DrugForm? form, {bool regenerate = true}) {
    _form = form;
    final doses = form?.doses ?? const <DoseOption>[];
    // Keep a dose with the same wording if the new form has it, else pick the usual one.
    if (_dose == null || !doses.any((d) => d.en == _dose!.en)) {
      _dose = doses.isEmpty ? null : doses[doses.length > 1 && doses.first.en.startsWith('½') ? 1 : 0];
      if (form != null && (form.key == 'syrup' || form.key == 'suspension')) _dose = doses[1]; // 5 ml
    }
    if (regenerate) _regenerate();
  }

  void _regenerate() {
    final parts = <String>[];
    final form = _form;
    if (form != null && form.topical && form.key != 'mouthwash') {
      parts.add(t('يُدهن', 'Apply'));
    }
    if (_dose != null) parts.add(ar ? _dose!.ar : _dose!.en);
    if (_frequency != null) parts.add(ar ? _frequency!.ar : _frequency!.en);
    if (_timing != null) parts.add(ar ? _timing!.ar : _timing!.en);
    if (_duration != null) parts.add(ar ? _duration!.ar : _duration!.en);
    var text = parts.join(' ');
    if (!ar && text.isNotEmpty) text = text[0].toUpperCase() + text.substring(1);
    _instructions.text = text;
  }

  String _finalName() {
    var name = _name.text.trim().replaceAll(RegExp(r'[\r\n]+'), ' ');
    final form = _form;
    // Add the form to the name ("Amoxil" + Syrup -> "Amoxil Syrup") unless it's already there.
    if (form != null && guessDrugForm(name)?.key != form.key) {
      name = '$name ${form.en}';
    }
    return name;
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final base = widget.existing;
    final drug = base != null
        ? base.copyWith(name: _finalName(), instructions: _instructions.text.trim())
        : Drug(
            id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
            name: _finalName(),
            instructions: _instructions.text.trim(),
            category: _form != null ? _form!.en : 'Custom',
          );
    Navigator.pop(context, CustomDrugResult(drug, _saveToCatalog));
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      );

  Widget _chips<T>(List<T> items, T? selected, String Function(T) label, void Function(T?) onPick) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: items
          .map((item) => ChoiceChip(
                label: Text(label(item)),
                selected: identical(item, selected),
                onSelected: (on) => setState(() => onPick(on ? item : null)),
              ))
          .toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.existing != null ? t('الجرعة وطريقة الاستعمال', 'Dose and directions') : t('دواء غير موجود بالقائمة', 'Drug not in the list'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: _name,
                          decoration: InputDecoration(
                            labelText: t('اسم الدواء والتركيز', 'Drug name and strength'),
                            prefixIcon: const Icon(Icons.medication),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) {
                            final guess = guessDrugForm(v);
                            if (guess != null && guess.key != _form?.key) setState(() => _setForm(guess));
                          },
                        ),
                      ),
                      _section(t('النوع', 'Form')),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: kDrugForms
                            .map((f) => ChoiceChip(
                                  avatar: Icon(f.icon, size: 16),
                                  label: Text(ar ? f.ar : f.en),
                                  selected: f.key == _form?.key,
                                  onSelected: (on) => setState(() => _setForm(on ? f : null)),
                                ))
                            .toList(),
                      ),
                      if (_form != null) ...[
                        _section(t('الجرعة', 'Dose')),
                        _chips<DoseOption>(_form!.doses, _dose, (d) => ar ? d.ar : d.en, (v) {
                          _dose = v;
                          _regenerate();
                        }),
                      ],
                      _section(t('مرات الأخذ', 'How often')),
                      _chips<_Choice>(_kFrequencies, _frequency, (c) => ar ? c.ar : c.en, (v) {
                        _frequency = v;
                        _regenerate();
                      }),
                      _section(t('التوقيت', 'When')),
                      _chips<_Choice>(_kTimings, _timing, (c) => ar ? c.ar : c.en, (v) {
                        _timing = v;
                        _regenerate();
                      }),
                      _section(t('المدة', 'Duration')),
                      _chips<_Choice>(_kDurations, _duration, (c) => ar ? c.ar : c.en, (v) {
                        _duration = v;
                        _regenerate();
                      }),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _instructions,
                        minLines: 1,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: t('طريقة الاستعمال (تُكتب تلقائياً ويمكن تعديلها)', 'Directions (filled in for you, you can edit)'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      if (widget.allowSaveToCatalog && widget.existing == null)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _saveToCatalog,
                          onChanged: (v) => setState(() => _saveToCatalog = v ?? false),
                          title: Text(t('احفظه في قائمة الأدوية ليظهر في البحث لاحقاً', 'Save it to the drug list for next time')),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _name,
                    builder: (context, value, _) => FilledButton.icon(
                      onPressed: value.text.trim().isEmpty ? null : _submit,
                      icon: Icon(widget.existing != null ? Icons.check : Icons.add),
                      label: Text(widget.existing != null ? t('حفظ', 'Save') : t('إضافة للوصفة', 'Add to prescription')),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
