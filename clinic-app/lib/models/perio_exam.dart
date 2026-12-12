import 'package:uuid/uuid.dart';

/// Periodontal chart (periodontogram) data: one [PerioExam] per examination, kept on the patient
/// record (`Patient.perioExams`) so each visit's measurements stay and can be compared.
///
/// Sites: every tooth is measured at three points on each side, distal (D), central (C) and
/// mesial (M), on the buccal side (B) and the lingual/palatal side (L). A site key is the side
/// letter followed by the point letter, e.g. `BM` = buccal mesial, `LD` = lingual distal.
class PerioSites {
  PerioSites._();

  static const sides = ['B', 'L'];
  static const points = ['D', 'C', 'M'];
  static const all = ['BD', 'BC', 'BM', 'LD', 'LC', 'LM'];

  /// Permanent teeth in chart order, FDI numbering, from the patient's right to left.
  static const upperTeeth = [18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28];
  static const lowerTeeth = [48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38];
  static const allTeeth = [...upperTeeth, ...lowerTeeth];

  static bool isUpper(int tooth) => tooth ~/ 10 == 1 || tooth ~/ 10 == 2;

  /// Teeth on the patient's left (quadrants 2 and 3) are drawn mirrored, mesial side on the left.
  static bool isMirrored(int tooth) => tooth ~/ 10 == 2 || tooth ~/ 10 == 3;

  /// The three point letters of one side in screen order, left to right, as the chart draws them
  /// (patient's right on the left of the screen): distal first on the right side of the mouth,
  /// mesial first on the left side.
  static List<String> pointsLeftToRight(int tooth) => isMirrored(tooth) ? const ['M', 'C', 'D'] : const ['D', 'C', 'M'];

  /// Furcation entrances that a tooth has: molars, and the upper first premolars (mesial and
  /// distal only). Upper molars: buccal, mesial and distal (the last two read from the palate);
  /// lower molars: buccal and lingual.
  static List<String> furcationsOf(int tooth) {
    final pos = tooth % 10;
    final upper = isUpper(tooth);
    if (pos >= 6) return upper ? const ['B', 'M', 'D'] : const ['B', 'L'];
    if (pos == 4 && upper) return const ['M', 'D'];
    return const [];
  }

  /// The furcation entrances read from one side of the tooth.
  static List<String> furcationsOnSide(int tooth, String side) {
    final f = furcationsOf(tooth);
    if (side == 'B') return f.where((e) => e == 'B').toList();
    return f.where((e) => e != 'B').toList();
  }
}

/// What was measured on one tooth in one exam.
class PerioTooth {
  /// Probing depth in mm, from the gingival margin to the bottom of the pocket, per site.
  final Map<String, int> probing;

  /// Position of the gingival margin relative to the cemento-enamel junction, in mm, per site:
  /// positive = recession (margin towards the root), negative = enlargement (margin over the crown).
  final Map<String, int> margin;

  /// Sites that bled on probing.
  final Set<String> bleeding;

  /// Sites with pus (suppuration).
  final Set<String> suppuration;

  /// Sites with plaque.
  final Set<String> plaque;

  /// Furcation involvement grade 1..3 per entrance (see [PerioSites.furcationsOf]).
  final Map<String, int> furcation;

  /// Distance in mm from the gingival margin to the mucogingival junction, per side (B, L).
  final Map<String, int> mucogingival;

  /// Mobility grade 0..3.
  final int mobility;

  /// Marked missing in this exam (teeth missing on the main dental chart are missing too).
  final bool missing;

  final String note;

  const PerioTooth({
    this.probing = const {},
    this.margin = const {},
    this.bleeding = const {},
    this.suppuration = const {},
    this.plaque = const {},
    this.furcation = const {},
    this.mucogingival = const {},
    this.mobility = 0,
    this.missing = false,
    this.note = '',
  });

  static const empty = PerioTooth();

  /// Clinical attachment level at [site]: probing depth plus recession (a negative margin value,
  /// gingival enlargement, lowers it). Null until the depth is measured.
  int? attachmentLevel(String site) {
    final pd = probing[site];
    if (pd == null) return null;
    return pd + (margin[site] ?? 0);
  }

  bool get isEmpty =>
      probing.isEmpty &&
      margin.isEmpty &&
      bleeding.isEmpty &&
      suppuration.isEmpty &&
      plaque.isEmpty &&
      furcation.isEmpty &&
      mucogingival.isEmpty &&
      mobility == 0 &&
      !missing &&
      note.isEmpty;

  PerioTooth copyWith({
    Map<String, int>? probing,
    Map<String, int>? margin,
    Set<String>? bleeding,
    Set<String>? suppuration,
    Set<String>? plaque,
    Map<String, int>? furcation,
    Map<String, int>? mucogingival,
    int? mobility,
    bool? missing,
    String? note,
  }) {
    return PerioTooth(
      probing: probing ?? this.probing,
      margin: margin ?? this.margin,
      bleeding: bleeding ?? this.bleeding,
      suppuration: suppuration ?? this.suppuration,
      plaque: plaque ?? this.plaque,
      furcation: furcation ?? this.furcation,
      mucogingival: mucogingival ?? this.mucogingival,
      mobility: mobility ?? this.mobility,
      missing: missing ?? this.missing,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
    if (probing.isNotEmpty) 'probing': probing,
    if (margin.isNotEmpty) 'margin': margin,
    if (bleeding.isNotEmpty) 'bleeding': bleeding.toList()..sort(),
    if (suppuration.isNotEmpty) 'suppuration': suppuration.toList()..sort(),
    if (plaque.isNotEmpty) 'plaque': plaque.toList()..sort(),
    if (furcation.isNotEmpty) 'furcation': furcation,
    if (mucogingival.isNotEmpty) 'mucogingival': mucogingival,
    if (mobility != 0) 'mobility': mobility,
    if (missing) 'missing': true,
    if (note.isNotEmpty) 'note': note,
  };

  static Map<String, int> _intMap(dynamic v) {
    if (v is! Map) return const {};
    final out = <String, int>{};
    v.forEach((k, val) {
      final n = val is num ? val.toInt() : int.tryParse('$val');
      if (n != null) out['$k'] = n;
    });
    return out;
  }

  static Set<String> _stringSet(dynamic v) => v is List ? v.map((e) => '$e').toSet() : <String>{};

  factory PerioTooth.fromJson(Map<String, dynamic> json) => PerioTooth(
    probing: _intMap(json['probing']),
    margin: _intMap(json['margin']),
    bleeding: _stringSet(json['bleeding']),
    suppuration: _stringSet(json['suppuration']),
    plaque: _stringSet(json['plaque']),
    furcation: _intMap(json['furcation']),
    mucogingival: _intMap(json['mucogingival']),
    mobility: (json['mobility'] as num?)?.toInt() ?? 0,
    missing: json['missing'] == true,
    note: json['note'] as String? ?? '',
  );
}

/// One periodontal examination.
class PerioExam {
  final String id;
  final DateTime date;
  final String examiner;
  final String notes;

  /// Tooth number (FDI, as text) -> what was measured. Teeth with nothing measured are absent.
  final Map<String, PerioTooth> teeth;
  final DateTime updatedAt;

  PerioExam({
    required this.id,
    required this.date,
    this.examiner = '',
    this.notes = '',
    this.teeth = const {},
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? date;

  factory PerioExam.create({DateTime? date, String examiner = '', Map<String, PerioTooth> teeth = const {}}) {
    final now = DateTime.now();
    return PerioExam(
      id: const Uuid().v4(),
      date: date ?? now,
      examiner: examiner,
      teeth: teeth,
      updatedAt: now,
    );
  }

  /// A new exam that starts from this one's values (the "start from the last exam" option).
  PerioExam copyAsNew({String examiner = ''}) =>
      PerioExam.create(examiner: examiner, teeth: Map<String, PerioTooth>.from(teeth));

  PerioTooth tooth(int number) => teeth['$number'] ?? PerioTooth.empty;

  PerioExam withTooth(int number, PerioTooth value) {
    final next = Map<String, PerioTooth>.from(teeth);
    if (value.isEmpty) {
      next.remove('$number');
    } else {
      next['$number'] = value;
    }
    return copyWith(teeth: next);
  }

  PerioExam copyWith({DateTime? date, String? examiner, String? notes, Map<String, PerioTooth>? teeth}) {
    return PerioExam(
      id: id,
      date: date ?? this.date,
      examiner: examiner ?? this.examiner,
      notes: notes ?? this.notes,
      teeth: teeth ?? this.teeth,
      updatedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'examiner': examiner,
    'notes': notes,
    'teeth': teeth.map((k, v) => MapEntry(k, v.toJson())),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory PerioExam.fromJson(Map<String, dynamic> json) {
    final rawTeeth = json['teeth'];
    final teeth = <String, PerioTooth>{};
    if (rawTeeth is Map) {
      rawTeeth.forEach((k, v) {
        if (v is Map) teeth['$k'] = PerioTooth.fromJson(Map<String, dynamic>.from(v));
      });
    }
    final date = DateTime.tryParse('${json['date']}') ?? DateTime.now();
    return PerioExam(
      id: '${json['id']}',
      date: date,
      examiner: json['examiner'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      teeth: teeth,
      updatedAt: DateTime.tryParse('${json['updatedAt']}') ?? date,
    );
  }

  /// Summary figures over the teeth that are present (not missing in this exam and not in
  /// [missingTeeth], the teeth marked missing on the main dental chart).
  PerioStats stats({Set<int> missingTeeth = const {}}) => PerioStats.of(this, missingTeeth: missingTeeth);
}

/// Summary of one exam, used by the summary card, the comparison and the printout.
class PerioStats {
  final int teethPresent;
  final int sitesMeasured;
  final double? meanProbing;
  final double? meanAttachment;
  final int maxProbing;
  final int maxAttachment;

  /// Sites with a probing depth of 4 or 5 mm, and of 6 mm or more.
  final int sitesPd4to5;
  final int sitesPd6Plus;

  /// Percent of the present teeth's sites (6 per tooth) that bled, had plaque, had pus.
  final double bleedingPercent;
  final double plaquePercent;
  final int suppurationSites;
  final int mobileTeeth;
  final int furcations;

  const PerioStats({
    required this.teethPresent,
    required this.sitesMeasured,
    required this.meanProbing,
    required this.meanAttachment,
    required this.maxProbing,
    required this.maxAttachment,
    required this.sitesPd4to5,
    required this.sitesPd6Plus,
    required this.bleedingPercent,
    required this.plaquePercent,
    required this.suppurationSites,
    required this.mobileTeeth,
    required this.furcations,
  });

  factory PerioStats.of(PerioExam exam, {Set<int> missingTeeth = const {}}) {
    var present = 0;
    var measured = 0;
    var pdSum = 0;
    var calCount = 0;
    var calSum = 0;
    var maxPd = 0;
    var maxCal = 0;
    var pd4 = 0;
    var pd6 = 0;
    var bleeding = 0;
    var plaque = 0;
    var pus = 0;
    var mobile = 0;
    var furcations = 0;
    for (final number in PerioSites.allTeeth) {
      final t = exam.tooth(number);
      if (t.missing || missingTeeth.contains(number)) continue;
      present++;
      for (final site in PerioSites.all) {
        final pd = t.probing[site];
        if (pd != null) {
          measured++;
          pdSum += pd;
          if (pd > maxPd) maxPd = pd;
          if (pd >= 6) {
            pd6++;
          } else if (pd >= 4) {
            pd4++;
          }
        }
        final cal = t.attachmentLevel(site);
        if (cal != null) {
          calCount++;
          calSum += cal;
          if (cal > maxCal) maxCal = cal;
        }
      }
      bleeding += t.bleeding.length;
      plaque += t.plaque.length;
      pus += t.suppuration.length;
      if (t.mobility > 0) mobile++;
      furcations += t.furcation.values.where((g) => g > 0).length;
    }
    final sites = present * PerioSites.all.length;
    return PerioStats(
      teethPresent: present,
      sitesMeasured: measured,
      meanProbing: measured == 0 ? null : pdSum / measured,
      meanAttachment: calCount == 0 ? null : calSum / calCount,
      maxProbing: maxPd,
      maxAttachment: maxCal,
      sitesPd4to5: pd4,
      sitesPd6Plus: pd6,
      bleedingPercent: sites == 0 ? 0 : bleeding * 100 / sites,
      plaquePercent: sites == 0 ? 0 : plaque * 100 / sites,
      suppurationSites: pus,
      mobileTeeth: mobile,
      furcations: furcations,
    );
  }
}

/// Site-by-site change in probing depth between two exams (later minus earlier).
class PerioComparison {
  /// Tooth number -> site -> change in mm. Only sites measured in both exams.
  final Map<int, Map<String, int>> probingChange;
  final int improvedSites;
  final int worseSites;
  final int sameSites;

  const PerioComparison(this.probingChange, this.improvedSites, this.worseSites, this.sameSites);

  factory PerioComparison.between(PerioExam earlier, PerioExam later) {
    final change = <int, Map<String, int>>{};
    var better = 0;
    var worse = 0;
    var same = 0;
    for (final number in PerioSites.allTeeth) {
      final a = earlier.tooth(number);
      final b = later.tooth(number);
      for (final site in PerioSites.all) {
        final before = a.probing[site];
        final after = b.probing[site];
        if (before == null || after == null) continue;
        final d = after - before;
        (change[number] ??= {})[site] = d;
        if (d < 0) {
          better++;
        } else if (d > 0) {
          worse++;
        } else {
          same++;
        }
      }
    }
    return PerioComparison(change, better, worse, same);
  }
}
