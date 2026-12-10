/// A short list of well-known, serious drug interactions, matched by active ingredient words in
/// a drug's name or generic name. It is a reminder at the counter, not a full interaction
/// database: no warning does not mean a combination is safe.
class DrugInteraction {
  final List<String> a;
  final List<String> b;
  /// 'major' or 'moderate'.
  final String severity;
  final String ar;
  final String en;
  const DrugInteraction(this.a, this.b, this.severity, this.ar, this.en);
}

const _nsaidsOnly = ['ibuprofen', 'diclofenac', 'naproxen', 'meloxicam', 'ketoprofen', 'piroxicam', 'celecoxib', 'indomethacin', 'ايبوبروفين', 'بروفين', 'ديكلوفيناك'];
const _nsaids = [..._nsaidsOnly, 'aspirin', 'acetylsalicylic', 'اسبرين'];
const _macrolidesAzoles = ['clarithromycin', 'erythromycin', 'itraconazole', 'ketoconazole'];
const _ssris = ['fluoxetine', 'sertraline', 'paroxetine', 'citalopram', 'escitalopram', 'fluvoxamine'];
const _aceArb = ['captopril', 'enalapril', 'lisinopril', 'ramipril', 'perindopril', 'losartan', 'valsartan', 'irbesartan', 'candesartan', 'telmisartan'];
const _opioids = ['tramadol', 'codeine', 'morphine', 'oxycodone', 'fentanyl', 'pethidine'];
const _benzos = ['diazepam', 'alprazolam', 'lorazepam', 'clonazepam', 'bromazepam', 'midazolam'];

const drugInteractions = <DrugInteraction>[
  DrugInteraction(['warfarin', 'وارفارين'], _nsaids, 'major', 'خطر نزف: الوارفارين مع مسكنات مضادات الالتهاب أو الأسبرين', 'Bleeding risk: warfarin with an NSAID or aspirin'),
  DrugInteraction(['warfarin', 'وارفارين'], ['metronidazole', 'fluconazole', 'ciprofloxacin', 'clarithromycin', 'erythromycin', 'trimethoprim', 'sulfamethoxazole', 'co-trimoxazole'], 'major',
      'يرفع تأثير الوارفارين (INR) وخطر النزف', 'Raises warfarin effect (INR) and bleeding risk'),
  DrugInteraction(['clopidogrel'], ['omeprazole', 'esomeprazole'], 'moderate', 'يقلل فعالية الكلوبيدوغريل؛ يُفضّل بانتوبرازول', 'Lowers clopidogrel effect; pantoprazole is preferred'),
  DrugInteraction(['simvastatin', 'lovastatin'], _macrolidesAzoles, 'major', 'خطر تلف العضلات (Rhabdomyolysis)', 'Risk of muscle damage (rhabdomyolysis)'),
  DrugInteraction(['sildenafil', 'tadalafil', 'vardenafil'], ['nitroglycerin', 'glyceryl trinitrate', 'isosorbide', 'nitrate'], 'major', 'ممنوع معاً: هبوط ضغط شديد', 'Contraindicated: severe drop in blood pressure'),
  DrugInteraction(['methotrexate'], ['trimethoprim', 'sulfamethoxazole', 'co-trimoxazole'], 'major', 'تثبيط نقي العظم بسبب تراكم الميثوتريكسات', 'Bone marrow suppression from methotrexate build-up'),
  DrugInteraction(_aceArb, ['spironolactone', 'eplerenone', 'potassium chloride', 'amiloride'], 'major', 'خطر ارتفاع البوتاسيوم في الدم', 'Risk of high blood potassium'),
  DrugInteraction(['tramadol'], _ssris, 'major', 'خطر متلازمة السيروتونين والتشنجات', 'Risk of serotonin syndrome and seizures'),
  DrugInteraction(['digoxin'], ['amiodarone', 'clarithromycin', 'verapamil'], 'major', 'يرفع مستوى الديجوكسين (تسمم)', 'Raises digoxin levels (toxicity)'),
  DrugInteraction(['lithium'], [..._nsaidsOnly, ..._aceArb, 'hydrochlorothiazide'], 'major', 'يرفع مستوى الليثيوم (تسمم)', 'Raises lithium levels (toxicity)'),
  DrugInteraction(['theophylline', 'aminophylline'], ['ciprofloxacin', 'clarithromycin', 'erythromycin'], 'major', 'يرفع مستوى الثيوفيلين (تسمم)', 'Raises theophylline levels (toxicity)'),
  DrugInteraction(['colchicine'], ['clarithromycin', 'erythromycin', 'ketoconazole', 'itraconazole'], 'major', 'تسمم بالكولشيسين', 'Colchicine toxicity'),
  DrugInteraction(['carbamazepine'], ['clarithromycin', 'erythromycin'], 'major', 'يرفع مستوى الكاربامازيبين (تسمم)', 'Raises carbamazepine levels (toxicity)'),
  DrugInteraction(['allopurinol'], ['azathioprine', 'mercaptopurine'], 'major', 'تسمم نقي العظم؛ تحتاج تخفيض الجرعة', 'Bone marrow toxicity; dose must be reduced'),
  DrugInteraction(['rifampicin', 'rifampin'], ['ethinylestradiol', 'levonorgestrel', 'desogestrel', 'contraceptive'], 'major', 'يقلل فعالية حبوب منع الحمل', 'Makes the contraceptive pill less effective'),
  DrugInteraction(_opioids, _benzos, 'major', 'خطر تثبيط التنفس والنعاس الشديد', 'Risk of breathing depression and heavy sedation'),
  DrugInteraction(['ciprofloxacin', 'levofloxacin', 'moxifloxacin', 'tetracycline', 'doxycycline'], ['antacid', 'calcium', 'magnesium', 'aluminium', 'aluminum', 'ferrous', 'iron', 'zinc'], 'moderate',
      'يقل امتصاص المضاد الحيوي: افصل بينهما ساعتين على الأقل', 'Less of the antibiotic is absorbed: take them at least 2 hours apart'),
];

/// One warning: the two items and the interaction between them.
class InteractionWarning {
  final String first;
  final String second;
  final DrugInteraction interaction;
  const InteractionWarning(this.first, this.second, this.interaction);
}

/// Warnings for every pair of [items] (name + generic name text, by a display name).
List<InteractionWarning> findInteractions(Map<String, String> items) {
  bool has(String text, List<String> words) => words.any(text.contains);
  final entries = items.entries.map((e) => MapEntry(e.key, e.value.toLowerCase())).toList();
  final out = <InteractionWarning>[];
  for (final rule in drugInteractions) {
    for (var i = 0; i < entries.length; i++) {
      for (var j = 0; j < entries.length; j++) {
        if (i == j) continue;
        if (has(entries[i].value, rule.a) && has(entries[j].value, rule.b) && !(has(entries[i].value, rule.b) && has(entries[j].value, rule.a) && i > j)) {
          out.add(InteractionWarning(entries[i].key, entries[j].key, rule));
        }
      }
    }
  }
  return out;
}
