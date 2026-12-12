import 'package:azo_clinic/models/patient.dart';
import 'package:azo_clinic/models/perio_exam.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('attachment level is probing depth plus recession', () {
    const t = PerioTooth(probing: {'BM': 5, 'BC': 3}, margin: {'BM': 2, 'BC': -1});
    expect(t.attachmentLevel('BM'), 7);
    expect(t.attachmentLevel('BC'), 2);
    expect(t.attachmentLevel('LD'), isNull);
  });

  test('sites are read distal to mesial on the right, mesial to distal on the left', () {
    expect(PerioSites.pointsLeftToRight(16), ['D', 'C', 'M']);
    expect(PerioSites.pointsLeftToRight(26), ['M', 'C', 'D']);
    expect(PerioSites.pointsLeftToRight(36), ['M', 'C', 'D']);
    expect(PerioSites.pointsLeftToRight(46), ['D', 'C', 'M']);
    expect(PerioSites.furcationsOf(16), ['B', 'M', 'D']);
    expect(PerioSites.furcationsOf(36), ['B', 'L']);
    expect(PerioSites.furcationsOf(14), ['M', 'D']);
    expect(PerioSites.furcationsOf(44), isEmpty);
    expect(PerioSites.furcationsOnSide(16, 'L'), ['M', 'D']);
  });

  test('an exam survives the trip through JSON and the patient record', () {
    final exam = PerioExam(
      id: 'e1',
      date: DateTime(2026, 12, 1),
      examiner: 'Dr A',
      notes: 'deep pockets on 16',
      teeth: {
        '16': const PerioTooth(
          probing: {'BD': 6, 'BC': 4, 'BM': 5},
          margin: {'BD': 1},
          bleeding: {'BD', 'BM'},
          suppuration: {'BD'},
          plaque: {'BC'},
          furcation: {'B': 2},
          mucogingival: {'B': 3},
          mobility: 1,
        ),
        '18': const PerioTooth(missing: true),
      },
    );
    final patient = Patient(id: 'p1', name: 'X', age: '40', sex: 'M', createdAt: DateTime(2026), perioExams: [exam]);
    final back = Patient.fromJson(patient.toJson()).perioExams.single;
    expect(back.id, 'e1');
    expect(back.examiner, 'Dr A');
    expect(back.notes, 'deep pockets on 16');
    final t = back.tooth(16);
    expect(t.probing, {'BD': 6, 'BC': 4, 'BM': 5});
    expect(t.margin, {'BD': 1});
    expect(t.bleeding, {'BD', 'BM'});
    expect(t.suppuration, {'BD'});
    expect(t.plaque, {'BC'});
    expect(t.furcation, {'B': 2});
    expect(t.mucogingival, {'B': 3});
    expect(t.mobility, 1);
    expect(back.tooth(18).missing, isTrue);
    expect(back.tooth(11).isEmpty, isTrue);
  });

  test('exams go to the server inside the clinical data', () {
    expect(kPatientClinicalDataKeys, contains('perioExams'));
  });

  test('a patient saved before this feature still loads', () {
    final json = Patient(id: 'p1', name: 'X', age: '40', sex: 'M', createdAt: DateTime(2026)).toJson()..remove('perioExams');
    expect(Patient.fromJson(json).perioExams, isEmpty);
  });

  test('summary counts present teeth only', () {
    final exam = PerioExam(
      id: 'e',
      date: DateTime(2026),
      teeth: {
        '11': const PerioTooth(
          probing: {'BD': 2, 'BC': 2, 'BM': 4, 'LD': 6, 'LC': 3, 'LM': 3},
          margin: {'BM': 1},
          bleeding: {'BM', 'LD', 'LC'},
          plaque: {'BC'},
          mobility: 2,
        ),
        '12': const PerioTooth(missing: true, probing: {'BD': 9}),
      },
    );
    // 32 teeth, less 12 (missing in this exam) and 48 and 38 (missing on the dental chart).
    final s = exam.stats(missingTeeth: {48, 38});
    expect(s.teethPresent, 29);
    expect(s.sitesMeasured, 6); // tooth 12's reading is left out
    expect(s.meanProbing, closeTo(20 / 6, 0.001));
    expect(s.sitesPd4to5, 1);
    expect(s.sitesPd6Plus, 1);
    expect(s.maxProbing, 6);
    expect(s.maxAttachment, 6);
    expect(s.bleedingPercent, closeTo(3 * 100 / (29 * 6), 0.001));
    expect(s.plaquePercent, closeTo(100 / (29 * 6), 0.001));
    expect(s.mobileTeeth, 1);
  });

  test('comparison counts better and worse sites', () {
    final a = PerioExam(id: 'a', date: DateTime(2026, 1), teeth: {
      '16': const PerioTooth(probing: {'BD': 6, 'BC': 4, 'BM': 3}),
    });
    final b = PerioExam(id: 'b', date: DateTime(2026, 6), teeth: {
      '16': const PerioTooth(probing: {'BD': 4, 'BC': 4, 'BM': 5}),
    });
    final c = PerioComparison.between(a, b);
    expect(c.improvedSites, 1);
    expect(c.worseSites, 1);
    expect(c.sameSites, 1);
    expect(c.probingChange[16], {'BD': -2, 'BC': 0, 'BM': 2});
  });

  test('a new exam can start from the last one', () {
    final a = PerioExam(id: 'a', date: DateTime(2026, 1), teeth: {'16': const PerioTooth(probing: {'BD': 6})});
    final b = a.copyAsNew(examiner: 'Dr B');
    expect(b.id, isNot('a'));
    expect(b.examiner, 'Dr B');
    expect(b.tooth(16).probing, {'BD': 6});
    // Editing the new exam leaves the old one alone.
    final b2 = b.withTooth(16, const PerioTooth(probing: {'BD': 3}));
    expect(a.tooth(16).probing, {'BD': 6});
    expect(b2.tooth(16).probing, {'BD': 3});
    expect(b2.withTooth(16, PerioTooth.empty).teeth.containsKey('16'), isFalse);
  });
}
