import 'package:azo_clinic/models/ortho_record.dart';
import 'package:azo_clinic/models/patient.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:azo_clinic/widgets/ortho/ortho_labels.dart';
import 'package:flutter_test/flutter_test.dart';

OrthoVisit _visit(String id, DateTime date, {List<OrthoItem> items = const [], OrthoWire? upper, String notes = ''}) {
  final v = OrthoVisit(id: id, date: date, doctor: 'Dr A', items: items, notes: notes);
  return upper == null ? v : v.withWire(true, upper);
}

void main() {
  const niti = OrthoWire(material: 'niti', section: 'round', size: '0.016', from: 16, to: 26);

  test('teeth rows follow the arch, with a mixed dentition in between', () {
    expect(OrthoTeeth.upper(OrthoDentition.permanent).first, 18);
    expect(OrthoTeeth.upper(OrthoDentition.permanent).last, 28);
    expect(OrthoTeeth.upper(OrthoDentition.primary), [55, 54, 53, 52, 51, 61, 62, 63, 64, 65]);
    expect(OrthoTeeth.lower(OrthoDentition.mixed), [47, 46, 85, 84, 83, 42, 41, 31, 32, 73, 74, 75, 36, 37]);
    expect(OrthoTeeth.span(OrthoTeeth.lower(OrthoDentition.permanent), 33, 43), [43, 42, 41, 31, 32, 33]);
    expect(OrthoTeeth.isUpper(63), isTrue);
    expect(OrthoTeeth.isMirrored(36), isTrue);
  });

  test('a visit survives the trip through JSON and the patient record', () {
    final v = _visit(
      'v1',
      DateTime(2026, 3, 1),
      upper: niti,
      notes: 'rotate #13',
      items: [
        const OrthoItem(id: 'a', type: OrthoItemType.bracket, teeth: [13], props: {'material': 'ceramic'}),
        const OrthoItem(id: 'b', type: OrthoItemType.chain, teeth: [33, 43], props: {'color': 'pink'}),
        const OrthoItem(id: 'c', type: OrthoItemType.elastic, teeth: [13, 46], props: {'kind': 'class2'}),
      ],
    ).copyWith(starred: true, dentition: OrthoDentition.mixed);
    final patient = Patient(
      id: 'p1',
      name: 'X',
      age: '12',
      sex: 'F',
      createdAt: DateTime(2026),
      orthoRecord: OrthoRecord(visits: [v], extra: const {'futureField': 1}),
    );
    final back = Patient.fromJson(patient.toJson()).orthoRecord;
    expect(back.extra['futureField'], 1);
    final b = back.visits.single;
    expect(b.id, 'v1');
    expect(b.doctor, 'Dr A');
    expect(b.starred, isTrue);
    expect(b.dentition, OrthoDentition.mixed);
    expect(b.upperWire, niti);
    expect(b.lowerWire, isNull);
    expect(b.items.map((i) => i.identity), ['bracket:13', 'chain:33-43', 'elastic:13-46']);
    expect(b.items.first.prop('material'), 'ceramic');
    expect(b.taggedTeeth, {13});
  });

  test('visits go to the server inside the clinical data, and old patients still load', () {
    expect(kPatientClinicalDataKeys, contains('orthoRecord'));
    final json = Patient(id: 'p1', name: 'X', age: '40', sex: 'M', createdAt: DateTime(2026)).toJson();
    expect(json.containsKey('orthoRecord'), isFalse);
    expect(Patient.fromJson(json).orthoRecord.visits, isEmpty);
  });

  test('a new visit copies the last one with new ids and no notes', () {
    final v = _visit('v1', DateTime(2026, 3, 1), upper: niti, notes: 'x', items: [
      const OrthoItem(id: 'a', type: OrthoItemType.bracket, teeth: [11]),
    ]).copyWith(starred: true);
    final n = v.copyAsNew(doctor: 'Dr B', date: DateTime(2026, 4, 1));
    expect(n.id, isNot(v.id));
    expect(n.doctor, 'Dr B');
    expect(n.notes, '');
    expect(n.starred, isFalse);
    expect(n.upperWire, niti);
    expect(n.items.single.identity, 'bracket:11');
    expect(n.items.single.id, isNot('a'));
    expect(OrthoLog.between(v, n), isEmpty);
  });

  test('a tooth carries a bracket or a band, and one of each kind', () {
    var v = _visit('v', DateTime(2026));
    v = v.withItem(const OrthoItem(id: '1', type: OrthoItemType.bracket, teeth: [16]));
    v = v.withItem(const OrthoItem(id: '2', type: OrthoItemType.band, teeth: [16]));
    expect(v.items.map((i) => i.identity), ['band:16']);
    v = v.withItem(const OrthoItem(id: '3', type: OrthoItemType.band, teeth: [16]));
    expect(v.items, hasLength(1));
  });

  test('the log lists what was added, removed and changed since the visit before', () {
    final a = _visit('a', DateTime(2026, 1, 1), upper: niti, items: [
      const OrthoItem(id: '1', type: OrthoItemType.bracket, teeth: [13]),
      const OrthoItem(id: '2', type: OrthoItemType.coil, teeth: [14, 16], props: {'kind': 'open'}),
      const OrthoItem(id: '3', type: OrthoItemType.chain, teeth: [33, 43], props: {'color': 'grey'}),
    ]);
    final b = _visit('b', DateTime(2026, 2, 1), upper: niti.copyWith(material: 'ss', section: 'rect', size: '0.019x0.025'), items: [
      const OrthoItem(id: '1', type: OrthoItemType.bracket, teeth: [13]),
      const OrthoItem(id: '3', type: OrthoItemType.chain, teeth: [33, 43], props: {'color': 'pink'}),
      const OrthoItem(id: '4', type: OrthoItemType.ligature, teeth: [12, 22]),
    ]);
    final log = OrthoLog.between(a, b);
    const l = OrthoLabels(true);
    final lines = log.map(l.logLine).toList();
    expect(lines, contains('(تغيير) سلك ستانلس ستيل مستطيل 0.019x0.025 علوي 16 إلى 26'));
    expect(lines, contains('(تغيير) سلسلة مطاطية وردي 33 إلى 43'));
    expect(lines, contains('(+) ربط سلكي 12 إلى 22'));
    expect(lines, contains('(−) نابض مفتوح 14 إلى 16'));
    expect(lines, hasLength(4));

    final first = OrthoLog.between(null, a);
    expect(first.where((e) => e.action == OrthoLogEntry.added), hasLength(4));

    final record = OrthoRecord(visits: [b, a]);
    expect(record.previousOf(b)?.id, 'a');
    expect(record.previousOf(a), isNull);
    expect(record.sortedVisits.map((v) => v.id), ['a', 'b']);
  });

  test('# tags in the notes mark teeth', () {
    expect(OrthoVisit.tagsIn('rotate #13 and # 46, watch #99 and #19 and #55'), {13, 46, 55});
    expect(OrthoVisit.tagsIn('#57'), isEmpty);
  });
}
