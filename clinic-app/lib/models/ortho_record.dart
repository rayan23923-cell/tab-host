import 'dart:math' as math;

/// Teeth of the orthodontic chart, in FDI numbering, as they sit on the screen from the
/// dentist's view (the patient's right on the left).
class OrthoTeeth {
  OrthoTeeth._();

  static const upperPermanent = [18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28];
  static const lowerPermanent = [48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38];
  static const upperPrimary = [55, 54, 53, 52, 51, 61, 62, 63, 64, 65];
  static const lowerPrimary = [85, 84, 83, 82, 81, 71, 72, 73, 74, 75];

  /// Mixed dentition: permanent incisors and molars, primary canines and molars.
  static List<int> _mixed(List<int> permanent) => [
    for (final t in permanent)
      if (t % 10 >= 3 && t % 10 <= 5) (t ~/ 10 + 4) * 10 + t % 10 else if (t % 10 <= 7) t,
  ];

  static List<int> upper(OrthoDentition d) {
    switch (d) {
      case OrthoDentition.primary:
        return upperPrimary;
      case OrthoDentition.mixed:
        return _mixed(upperPermanent);
      case OrthoDentition.permanent:
        return upperPermanent;
    }
  }

  static List<int> lower(OrthoDentition d) {
    switch (d) {
      case OrthoDentition.primary:
        return lowerPrimary;
      case OrthoDentition.mixed:
        return _mixed(lowerPermanent);
      case OrthoDentition.permanent:
        return lowerPermanent;
    }
  }

  static bool isUpper(int tooth) {
    final q = tooth ~/ 10;
    return q == 1 || q == 2 || q == 5 || q == 6;
  }

  static bool isPrimary(int tooth) => tooth ~/ 10 >= 5;

  /// Patient's left side (quadrants 2, 3, 6, 7): drawn mirrored.
  static bool isMirrored(int tooth) {
    final q = tooth ~/ 10;
    return q == 2 || q == 3 || q == 6 || q == 7;
  }

  /// Teeth of one jaw from [from] to [to] (either order) along the arch, as listed in [row].
  static List<int> span(List<int> row, int from, int to) {
    final a = row.indexOf(from);
    final b = row.indexOf(to);
    if (a < 0 || b < 0) return const [];
    return a <= b ? row.sublist(a, b + 1) : row.sublist(b, a + 1);
  }
}

enum OrthoDentition { permanent, mixed, primary }

/// Kinds of things placed on the teeth at a visit.
class OrthoItemType {
  OrthoItemType._();
  static const bracket = 'bracket';
  static const band = 'band';
  static const chain = 'chain';
  static const coil = 'coil';
  static const elastic = 'elastic';
  static const ligature = 'ligature';
  static const extraction = 'extraction';

  static const all = [bracket, band, chain, coil, elastic, ligature, extraction];

  /// Types placed on one tooth (the rest join two or more teeth).
  static bool singleTooth(String type) => type == bracket || type == band || type == extraction;
}

/// Kinds of inter-arch elastics and how many teeth each one joins.
class OrthoElastic {
  OrthoElastic._();
  static const class2 = 'class2';
  static const class3 = 'class3';
  static const box = 'box';
  static const triangle = 'triangle';
  static const cross = 'cross';
  static const vertical = 'vertical';

  static const all = [class2, class3, box, triangle, cross, vertical];

  static int teethNeeded(String kind) {
    switch (kind) {
      case box:
        return 4;
      case triangle:
        return 3;
      default:
        return 2;
    }
  }
}

/// An arch wire on one jaw.
class OrthoWire {
  final String material; // niti, ss, tma, thermal, copper_niti, beta_ti
  final String section; // round, rect, square
  final String size; // 0.016, 0.019x0.025 ...
  final int from;
  final int to;

  const OrthoWire({required this.material, required this.section, required this.size, required this.from, required this.to});

  static const materials = ['niti', 'thermal', 'copper_niti', 'ss', 'tma', 'beta_ti'];
  static const sections = ['round', 'rect', 'square'];
  static const sizes = {
    'round': ['0.012', '0.014', '0.016', '0.018', '0.020'],
    'rect': ['0.016x0.022', '0.016x0.025', '0.017x0.025', '0.018x0.025', '0.019x0.025', '0.021x0.025'],
    'square': ['0.016x0.016', '0.018x0.018'],
  };

  OrthoWire copyWith({String? material, String? section, String? size, int? from, int? to}) => OrthoWire(
    material: material ?? this.material,
    section: section ?? this.section,
    size: size ?? this.size,
    from: from ?? this.from,
    to: to ?? this.to,
  );

  Map<String, dynamic> toJson() => {'material': material, 'section': section, 'size': size, 'from': from, 'to': to};

  static OrthoWire? fromJson(dynamic json) {
    if (json is! Map) return null;
    final from = _int(json['from']);
    final to = _int(json['to']);
    if (from == null || to == null) return null;
    return OrthoWire(
      material: '${json['material'] ?? 'niti'}',
      section: '${json['section'] ?? 'round'}',
      size: '${json['size'] ?? ''}',
      from: from,
      to: to,
    );
  }

  /// Same wire, ignoring where it runs.
  bool sameKind(OrthoWire o) => material == o.material && section == o.section && size == o.size;

  @override
  bool operator ==(Object other) =>
      other is OrthoWire && sameKind(other) && from == other.from && to == other.to;

  @override
  int get hashCode => Object.hash(material, section, size, from, to);
}

/// One thing placed on the teeth: a bracket, band, chain, coil spring, elastic, ligature tie or
/// a planned extraction. [teeth] is one tooth for the single-tooth kinds, the two ends for chains,
/// springs and ties, and the hooks in order for elastics. [props] holds the details that depend
/// on the kind (material, colour, open or closed, elastic kind, size, force), so new kinds need
/// no change in how visits are stored.
class OrthoItem {
  final String id;
  final String type;
  final List<int> teeth;
  final Map<String, String> props;

  const OrthoItem({required this.id, required this.type, required this.teeth, this.props = const {}});

  String? prop(String key) => props[key];

  OrthoItem copyWith({List<int>? teeth, Map<String, String>? props}) =>
      OrthoItem(id: id, type: type, teeth: teeth ?? this.teeth, props: props ?? this.props);

  /// Two items are the same appliance when kind and teeth match (used for the visit log).
  String get identity => '$type:${teeth.join('-')}';

  bool sameAs(OrthoItem o) => identity == o.identity && _mapEquals(props, o.props);

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'teeth': teeth,
    if (props.isNotEmpty) 'props': props,
  };

  static OrthoItem? fromJson(dynamic json) {
    if (json is! Map) return null;
    final type = json['type'];
    if (type is! String || type.isEmpty) return null;
    final teeth = <int>[
      for (final t in (json['teeth'] is List ? json['teeth'] as List : const []))
        if (_int(t) != null) _int(t)!,
    ];
    if (teeth.isEmpty) return null;
    final props = <String, String>{};
    if (json['props'] is Map) {
      (json['props'] as Map).forEach((k, v) {
        if (v != null) props['$k'] = '$v';
      });
    }
    return OrthoItem(id: '${json['id'] ?? newOrthoId()}', type: type, teeth: teeth, props: props);
  }
}

/// One orthodontic visit: everything on the teeth that day, the arch wires, notes and a star.
class OrthoVisit {
  final String id;
  final DateTime date;
  final String doctor;
  final bool starred;
  final String notes;
  final OrthoDentition dentition;
  final OrthoWire? upperWire;
  final OrthoWire? lowerWire;
  final List<OrthoItem> items;
  final DateTime updatedAt;

  OrthoVisit({
    required this.id,
    required this.date,
    this.doctor = '',
    this.starred = false,
    this.notes = '',
    this.dentition = OrthoDentition.permanent,
    this.upperWire,
    this.lowerWire,
    this.items = const [],
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? date;

  factory OrthoVisit.create({String doctor = '', DateTime? date}) {
    final now = DateTime.now();
    return OrthoVisit(id: newOrthoId(), date: date ?? now, doctor: doctor, updatedAt: now);
  }

  /// The next visit: a copy of this one's appliances and wires, with a new id, today's date and
  /// empty notes, so the doctor only changes what changed.
  OrthoVisit copyAsNew({String doctor = '', DateTime? date}) {
    final now = DateTime.now();
    return OrthoVisit(
      id: newOrthoId(),
      date: date ?? now,
      doctor: doctor,
      dentition: dentition,
      upperWire: upperWire,
      lowerWire: lowerWire,
      items: [for (final i in items) OrthoItem(id: newOrthoId(), type: i.type, teeth: i.teeth, props: i.props)],
      updatedAt: now,
    );
  }

  OrthoWire? wire(bool upper) => upper ? upperWire : lowerWire;

  OrthoVisit withWire(bool upper, OrthoWire? wire) => OrthoVisit(
    id: id,
    date: date,
    doctor: doctor,
    starred: starred,
    notes: notes,
    dentition: dentition,
    upperWire: upper ? wire : upperWire,
    lowerWire: upper ? lowerWire : wire,
    items: items,
    updatedAt: DateTime.now(),
  );

  OrthoVisit copyWith({
    DateTime? date,
    String? doctor,
    bool? starred,
    String? notes,
    OrthoDentition? dentition,
    List<OrthoItem>? items,
  }) =>
      OrthoVisit(
        id: id,
        date: date ?? this.date,
        doctor: doctor ?? this.doctor,
        starred: starred ?? this.starred,
        notes: notes ?? this.notes,
        dentition: dentition ?? this.dentition,
        upperWire: upperWire,
        lowerWire: lowerWire,
        items: items ?? this.items,
        updatedAt: DateTime.now(),
      );

  /// Adds an item, replacing one of the same kind already on the same single tooth.
  OrthoVisit withItem(OrthoItem item) {
    final rest = items.where((i) {
      if (i.id == item.id) return false;
      if (OrthoItemType.singleTooth(item.type) && i.type == item.type && i.teeth.first == item.teeth.first) return false;
      // A tooth carries a bracket or a band, not both.
      if ((item.type == OrthoItemType.bracket && i.type == OrthoItemType.band ||
              item.type == OrthoItemType.band && i.type == OrthoItemType.bracket) &&
          i.teeth.first == item.teeth.first) {
        return false;
      }
      return true;
    }).toList();
    return copyWith(items: [...rest, item]);
  }

  OrthoVisit withoutItem(String itemId) => copyWith(items: items.where((i) => i.id != itemId).toList());

  List<OrthoItem> itemsOn(int tooth) => items.where((i) => i.teeth.contains(tooth)).toList();

  /// Teeth tagged in the notes with # and an FDI number, like "#13".
  Set<int> get taggedTeeth => tagsIn(notes);

  static Set<int> tagsIn(String text) {
    final out = <int>{};
    for (final m in RegExp(r'#\s?([1-8][1-8])\b').allMatches(text)) {
      final n = int.parse(m.group(1)!);
      final q = n ~/ 10;
      final p = n % 10;
      if (q <= 4 || p <= 5) out.add(n);
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    if (doctor.isNotEmpty) 'doctor': doctor,
    if (starred) 'starred': true,
    if (notes.isNotEmpty) 'notes': notes,
    if (dentition != OrthoDentition.permanent) 'dentition': dentition.name,
    if (upperWire != null) 'upperWire': upperWire!.toJson(),
    if (lowerWire != null) 'lowerWire': lowerWire!.toJson(),
    'items': [for (final i in items) i.toJson()],
    'updatedAt': updatedAt.toIso8601String(),
  };

  static OrthoVisit? fromJson(dynamic json) {
    if (json is! Map) return null;
    final date = DateTime.tryParse('${json['date']}');
    if (date == null) return null;
    final d = '${json['dentition'] ?? ''}';
    return OrthoVisit(
      id: '${json['id'] ?? newOrthoId()}',
      date: date,
      doctor: '${json['doctor'] ?? ''}',
      starred: json['starred'] == true,
      notes: '${json['notes'] ?? ''}',
      dentition: OrthoDentition.values.firstWhere((e) => e.name == d, orElse: () => OrthoDentition.permanent),
      upperWire: OrthoWire.fromJson(json['upperWire']),
      lowerWire: OrthoWire.fromJson(json['lowerWire']),
      items: [
        for (final i in (json['items'] is List ? json['items'] as List : const []))
          if (OrthoItem.fromJson(i) != null) OrthoItem.fromJson(i)!,
      ],
      updatedAt: DateTime.tryParse('${json['updatedAt']}') ?? date,
    );
  }
}

/// A patient's orthodontic record: the visits, oldest first. Keys this version does not know are
/// kept as they are, so a later version's extra details survive a save from this one.
class OrthoRecord {
  final List<OrthoVisit> visits;
  final Map<String, dynamic> extra;

  const OrthoRecord({this.visits = const [], this.extra = const {}});

  static const empty = OrthoRecord();

  bool get isEmpty => visits.isEmpty && extra.isEmpty;

  List<OrthoVisit> get sortedVisits => List<OrthoVisit>.from(visits)..sort((a, b) => a.date.compareTo(b.date));

  OrthoRecord withVisit(OrthoVisit visit) {
    final list = visits.where((v) => v.id != visit.id).toList()..add(visit);
    list.sort((a, b) => a.date.compareTo(b.date));
    return OrthoRecord(visits: list, extra: extra);
  }

  OrthoRecord withoutVisit(String id) => OrthoRecord(visits: visits.where((v) => v.id != id).toList(), extra: extra);

  /// The visit before [visit] by date, if any.
  OrthoVisit? previousOf(OrthoVisit visit) {
    OrthoVisit? best;
    for (final v in visits) {
      if (v.id == visit.id) continue;
      final earlier = v.date.isBefore(visit.date) || (v.date.isAtSameMomentAs(visit.date) && v.id.compareTo(visit.id) < 0);
      if (earlier && (best == null || v.date.isAfter(best.date))) best = v;
    }
    return best;
  }

  Map<String, dynamic> toJson() => {
    ...extra,
    'visits': [for (final v in sortedVisits) v.toJson()],
  };

  static OrthoRecord fromJson(dynamic json) {
    if (json is! Map) return empty;
    final extra = <String, dynamic>{};
    json.forEach((k, v) {
      if (k != 'visits') extra['$k'] = v;
    });
    return OrthoRecord(
      visits: [
        for (final v in (json['visits'] is List ? json['visits'] as List : const []))
          if (OrthoVisit.fromJson(v) != null) OrthoVisit.fromJson(v)!,
      ],
      extra: extra,
    );
  }
}

/// One line of the visit log: what was added, removed or changed since the visit before.
class OrthoLogEntry {
  final String action; // added, removed, changed
  final String kind; // an OrthoItemType, or 'wire'
  final List<int> teeth;
  final OrthoItem? item;
  final OrthoWire? wire;
  final bool? upper; // for wires

  const OrthoLogEntry({required this.action, required this.kind, required this.teeth, this.item, this.wire, this.upper});

  static const added = 'added';
  static const removed = 'removed';
  static const changed = 'changed';
}

class OrthoLog {
  OrthoLog._();

  /// What changed from [before] to [after]. With no earlier visit, everything counts as added.
  static List<OrthoLogEntry> between(OrthoVisit? before, OrthoVisit after) {
    final out = <OrthoLogEntry>[];
    for (final upper in [true, false]) {
      final a = before?.wire(upper);
      final b = after.wire(upper);
      if (a == null && b != null) {
        out.add(OrthoLogEntry(action: OrthoLogEntry.added, kind: 'wire', teeth: [b.from, b.to], wire: b, upper: upper));
      } else if (a != null && b == null) {
        out.add(OrthoLogEntry(action: OrthoLogEntry.removed, kind: 'wire', teeth: [a.from, a.to], wire: a, upper: upper));
      } else if (a != null && b != null && a != b) {
        out.add(OrthoLogEntry(action: OrthoLogEntry.changed, kind: 'wire', teeth: [b.from, b.to], wire: b, upper: upper));
      }
    }
    final old = <String, OrthoItem>{for (final i in before?.items ?? const <OrthoItem>[]) i.identity: i};
    final now = <String, OrthoItem>{for (final i in after.items) i.identity: i};
    for (final e in now.entries) {
      final o = old[e.key];
      if (o == null) {
        out.add(OrthoLogEntry(action: OrthoLogEntry.added, kind: e.value.type, teeth: e.value.teeth, item: e.value));
      } else if (!o.sameAs(e.value)) {
        out.add(OrthoLogEntry(action: OrthoLogEntry.changed, kind: e.value.type, teeth: e.value.teeth, item: e.value));
      }
    }
    for (final e in old.entries) {
      if (!now.containsKey(e.key)) {
        out.add(OrthoLogEntry(action: OrthoLogEntry.removed, kind: e.value.type, teeth: e.value.teeth, item: e.value));
      }
    }
    return out;
  }
}

final _rand = math.Random();

String newOrthoId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 30).toRadixString(36)}';

int? _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));

bool _mapEquals(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (b[e.key] != e.value) return false;
  }
  return true;
}
