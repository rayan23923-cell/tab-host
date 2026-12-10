import '../models/drug.dart';

/// One drug of a ready-made prescription, with its directions in Arabic and English.
class ReadyDrug {
  /// Name as printed, with the form word in it ("... Tablet", "... Mouthwash") so the dose
  /// editor recognises the form when the doctor changes the dose.
  final String name;
  final String category;
  final String ar;
  final String en;
  final List<String> allergyTags;

  const ReadyDrug(this.name, this.ar, this.en, {this.category = '', this.allergyTags = const []});

  String directions(bool arabic) => arabic ? ar : en;

  /// The same drug from two ready prescriptions gets the same id, so it is only added once.
  String get drugId => 'rx_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

  Drug toDrug(bool arabic) => Drug(
        id: drugId,
        name: name,
        instructions: directions(arabic),
        category: category,
        allergyTags: allergyTags,
      );

  Map<String, dynamic> toJson() => {'name': name, 'category': category, 'ar': ar, 'en': en, 'allergyTags': allergyTags};

  factory ReadyDrug.fromJson(Map<String, dynamic> j) => ReadyDrug(
        j['name']?.toString() ?? '',
        j['ar']?.toString() ?? '',
        j['en']?.toString() ?? '',
        category: j['category']?.toString() ?? '',
        allergyTags: List<String>.from(j['allergyTags'] ?? const []),
      );

  /// A drug from the prescription being written, saved as part of the doctor's own template.
  /// Its directions are kept as typed, for both languages.
  factory ReadyDrug.fromDrug(Drug d) => ReadyDrug(
        d.name.replaceAll(RegExp(r'[\r\n]+'), ' ').trim(),
        d.instructions,
        d.instructions,
        category: d.category,
        allergyTags: d.allergyTags,
      );
}

/// A set of drugs for one diagnosis, added to the prescription in one tap.
class ReadyPrescription {
  final String id;
  final String titleAr;
  final String titleEn;
  final List<ReadyDrug> drugs;

  /// Advice added to the prescription's notes (empty for none).
  final String notesAr;
  final String notesEn;
  final bool builtIn;

  const ReadyPrescription({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.drugs,
    this.notesAr = '',
    this.notesEn = '',
    this.builtIn = true,
  });

  String title(bool arabic) => arabic ? titleAr : titleEn;
  String notes(bool arabic) => arabic ? notesAr : notesEn;

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleAr': titleAr,
        'titleEn': titleEn,
        'notesAr': notesAr,
        'notesEn': notesEn,
        'drugs': drugs.map((d) => d.toJson()).toList(),
      };

  factory ReadyPrescription.fromJson(Map<String, dynamic> j) => ReadyPrescription(
        id: j['id']?.toString() ?? '',
        titleAr: j['titleAr']?.toString() ?? '',
        titleEn: j['titleEn']?.toString() ?? '',
        notesAr: j['notesAr']?.toString() ?? '',
        notesEn: j['notesEn']?.toString() ?? '',
        drugs: (j['drugs'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => ReadyDrug.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        builtIn: false,
      );
}

const _penicillin = ['penicillin', 'amoxicillin', 'بنسلين', 'البنسلين', 'اموكسيسيلين', 'أموكسيسيلين'];

const _ibuprofen = ReadyDrug(
  'Ibuprofen 400 mg Tablet (Brufen)',
  'حبة واحدة 3 مرات يومياً بعد الأكل لمدة 3 أيام',
  '1 tablet 3 times daily after meals for 3 days',
  category: 'Analgesic',
);
const _ibuprofen5 = ReadyDrug(
  'Ibuprofen 400 mg Tablet (Brufen)',
  'حبة واحدة 3 مرات يومياً بعد الأكل لمدة 5 أيام',
  '1 tablet 3 times daily after meals for 5 days',
  category: 'Analgesic',
);
const _paracetamol = ReadyDrug(
  'Paracetamol 500 mg Tablet (Panadol)',
  'حبتان كل 8 ساعات عند الحاجة للألم',
  '2 tablets every 8 hours when needed for pain',
  category: 'Analgesic',
);
const _amoxicillin = ReadyDrug(
  'Amoxicillin 500 mg Capsule (Amoxil)',
  'كبسولة واحدة 3 مرات يومياً لمدة 5 أيام',
  '1 capsule 3 times daily for 5 days',
  category: 'Antibiotic',
  allergyTags: _penicillin,
);
const _metronidazole = ReadyDrug(
  'Metronidazole 500 mg Tablet (Flagyl)',
  'حبة واحدة 3 مرات يومياً بعد الأكل لمدة 5 أيام',
  '1 tablet 3 times daily after meals for 5 days',
  category: 'Antibiotic',
);
const _clindamycin = ReadyDrug(
  'Clindamycin 300 mg Capsule (Dalacin C)',
  'كبسولة واحدة كل 6 ساعات لمدة 5 أيام',
  '1 capsule every 6 hours for 5 days',
  category: 'Antibiotic',
);
const _chlorhexidine7 = ReadyDrug(
  'Chlorhexidine 0.12% Mouthwash',
  'مضمضة 10 مل لمدة 30 ثانية مرتين يومياً لمدة 7 أيام',
  'Rinse with 10 ml for 30 seconds twice daily for 7 days',
  category: 'Antiseptic',
);

const _antibioticNoteAr = 'أكمل كورس المضاد الحيوي كاملاً حتى لو زال الألم.';
const _antibioticNoteEn = 'Finish the whole antibiotic course even if the pain goes away.';

/// The ready-made prescriptions that come with the app, for common dental diagnoses. Usual adult
/// doses: the doctor can change any dose after adding them.
const List<ReadyPrescription> kBuiltInReadyPrescriptions = [
  ReadyPrescription(
    id: 'pulpitis',
    titleAr: 'ألم السن / التهاب العصب',
    titleEn: 'Toothache / pulpitis',
    drugs: [_ibuprofen, _paracetamol],
  ),
  ReadyPrescription(
    id: 'abscess',
    titleAr: 'خراج مع تورم أو حرارة',
    titleEn: 'Abscess with swelling or fever',
    drugs: [_amoxicillin, _metronidazole, _ibuprofen5],
    notesAr: _antibioticNoteAr,
    notesEn: _antibioticNoteEn,
  ),
  ReadyPrescription(
    id: 'abscess_penicillin_allergy',
    titleAr: 'خراج مع حساسية البنسلين',
    titleEn: 'Abscess, penicillin allergy',
    drugs: [_clindamycin, _ibuprofen5],
    notesAr: _antibioticNoteAr,
    notesEn: _antibioticNoteEn,
  ),
  ReadyPrescription(
    id: 'extraction',
    titleAr: 'بعد القلع',
    titleEn: 'After extraction',
    drugs: [
      _ibuprofen,
      _paracetamol,
      ReadyDrug(
        'Chlorhexidine 0.12% Mouthwash',
        'مضمضة خفيفة 10 مل مرتين يومياً لمدة 7 أيام، تبدأ بعد 24 ساعة من القلع',
        'Gently rinse with 10 ml twice daily for 7 days, starting 24 hours after the extraction',
        category: 'Antiseptic',
      ),
    ],
    notesAr: 'اضغط على الشاش 30 دقيقة. تجنّب المضمضة والبصق والمشروبات الساخنة والتدخين أول 24 ساعة.',
    notesEn: 'Bite on the gauze for 30 minutes. No rinsing, spitting, hot drinks or smoking for the first 24 hours.',
  ),
  ReadyPrescription(
    id: 'gingivitis',
    titleAr: 'التهاب لثة / بعد التنظيف',
    titleEn: 'Gingivitis / after scaling',
    drugs: [
      ReadyDrug(
        'Chlorhexidine 0.12% Mouthwash',
        'مضمضة 15 مل لمدة 30 ثانية مرتين يومياً بعد تنظيف الأسنان لمدة 14 يوماً',
        'Rinse with 15 ml for 30 seconds twice daily after brushing for 14 days',
        category: 'Antiseptic',
      ),
      ReadyDrug(
        'Metronidazole + Chlorhexidine Dental Gel (Metrogyl Denta)',
        'يُدهن على اللثة مرتين يومياً لمدة 7 أيام',
        'Apply to the gums twice daily for 7 days',
        category: 'Antiseptic',
      ),
    ],
    notesAr: 'تفريش الأسنان مرتين يومياً واستعمال خيط الأسنان.',
    notesEn: 'Brush twice a day and floss.',
  ),
  ReadyPrescription(
    id: 'pericoronitis',
    titleAr: 'التهاب حول ضرس العقل',
    titleEn: 'Wisdom tooth pericoronitis',
    drugs: [_amoxicillin, _metronidazole, _chlorhexidine7, _ibuprofen5],
    notesAr: _antibioticNoteAr,
    notesEn: _antibioticNoteEn,
  ),
  ReadyPrescription(
    id: 'oral_thrush',
    titleAr: 'فطريات الفم',
    titleEn: 'Oral thrush',
    drugs: [
      ReadyDrug(
        'Nystatin 100,000 IU/ml Suspension (Mycostatin)',
        '5 مل يُحرَّك داخل الفم أطول مدة ممكنة ثم يُبلع، 4 مرات يومياً بعد الأكل لمدة 14 يوماً',
        '5 ml, swish around the mouth as long as possible then swallow, 4 times daily after meals for 14 days',
        category: 'Antifungal',
      ),
    ],
    notesAr: 'يُنظَّف طقم الأسنان (إن وُجد) ويُخلع أثناء النوم.',
    notesEn: 'Clean the denture (if any) and leave it out at night.',
  ),
  ReadyPrescription(
    id: 'mouth_ulcer',
    titleAr: 'قرحة الفم',
    titleEn: 'Mouth ulcer',
    drugs: [
      ReadyDrug(
        'Triamcinolone 0.1% Oral Paste (Kenalog in Orabase)',
        'يُدهن على القرحة 3 مرات يومياً بعد الأكل وقبل النوم لمدة 5 أيام',
        'Apply to the ulcer 3 times daily after meals and at bedtime for 5 days',
        category: 'Corticosteroid',
      ),
      ReadyDrug(
        'Benzydamine 0.15% Mouthwash (Tantum Verde)',
        'مضمضة 15 مل 3 مرات يومياً لمدة 7 أيام',
        'Rinse with 15 ml 3 times daily for 7 days',
        category: 'Anti-inflammatory',
      ),
    ],
  ),
  ReadyPrescription(
    id: 'dry_socket',
    titleAr: 'التهاب السنخ الجاف',
    titleEn: 'Dry socket',
    drugs: [_ibuprofen5, _paracetamol, _chlorhexidine7],
    notesAr: 'مراجعة العيادة بعد يومين إلى 3 أيام لتغيير الضماد.',
    notesEn: 'Come back in 2 to 3 days to change the dressing.',
  ),
];
