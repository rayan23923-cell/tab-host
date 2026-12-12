import 'package:azo_clinic/models/perio_exam.dart';
import 'package:azo_clinic/widgets/perio/perio_chart_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<GlobalKey<PerioChartTabState>> pumpTab(
    WidgetTester tester, {
    List<PerioExam> exams = const [],
    Map<String, String> dentalChart = const {},
    required List<PerioExam> saved,
    List<String>? deleted,
  }) async {
    tester.view.physicalSize = const Size(1400, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<PerioChartTabState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PerioChartTab(
            key: key,
            patientName: 'Test',
            exams: exams,
            dentalChart: dentalChart,
            examinerName: 'Dr A',
            saveDelay: const Duration(milliseconds: 50),
            onSave: (e) async => saved.add(e),
            onDelete: (id) async => deleted?.add(id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return key;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pump();
  }

  testWidgets('first exam, probing depths go in with the pad and move on by themselves', (tester) async {
    final saved = <PerioExam>[];
    final key = await pumpTab(tester, saved: saved);
    expect(find.text('ابدأ أول فحص'), findsOneWidget);

    await tester.tap(find.text('ابدأ أول فحص'));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    expect(saved.single.examiner, 'Dr A');

    // The cursor starts at the upper right third molar, cheek side, distal.
    await tapKey(tester, 'perio-pad-5');
    await tapKey(tester, 'perio-pad-3');
    await tapKey(tester, 'perio-pad-4');
    final exam = key.currentState!.currentExam!;
    expect(exam.tooth(18).probing, {'BD': 5, 'BC': 3, 'BM': 4});

    // Changes are saved shortly after the last tap.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(saved.last.tooth(18).probing, {'BD': 5, 'BC': 3, 'BM': 4});
  });

  testWidgets('tapping a cell picks the site; bleeding and gum margin are entered there', (tester) async {
    final saved = <PerioExam>[];
    final key = await pumpTab(
      tester,
      saved: saved,
      exams: [PerioExam(id: 'e1', date: DateTime(2026, 12, 1))],
      dentalChart: const {'17': 'missing'},
    );

    await tapKey(tester, 'perio-cell-16-BM-probing');
    await tapKey(tester, 'perio-pad-7');
    expect(key.currentState!.currentExam!.tooth(16).probing, {'BM': 7});

    // Margin: a negative value means gum over the crown.
    await tapKey(tester, 'perio-cell-26-BC-margin');
    await tapKey(tester, 'perio-pad-negative');
    await tapKey(tester, 'perio-pad-2');
    expect(key.currentState!.currentExam!.tooth(26).margin, {'BC': -2});

    // Bleeding: tapping the marks cell toggles it.
    await tapKey(tester, 'perio-cell-36-LD-marks');
    expect(key.currentState!.currentExam!.tooth(36).bleeding, {'LD'});
    await tapKey(tester, 'perio-cell-36-LD-marks');
    expect(key.currentState!.currentExam!.tooth(36).bleeding, isEmpty);

    // Suppuration from the pad.
    await tapKey(tester, 'perio-mode-suppuration');
    await tapKey(tester, 'perio-cell-46-BC-marks'); // toggles pus on
    expect(key.currentState!.currentExam!.tooth(46).suppuration, {'BC'});

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(saved.last.id, 'e1');
  });

  testWidgets('a tooth missing on the dental chart is skipped by the pad', (tester) async {
    final saved = <PerioExam>[];
    final key = await pumpTab(
      tester,
      saved: saved,
      exams: [PerioExam(id: 'e1', date: DateTime(2026, 12, 1))],
      dentalChart: const {'17': 'missing'},
    );
    await tapKey(tester, 'perio-cell-18-BM-probing');
    await tapKey(tester, 'perio-pad-2');
    await tapKey(tester, 'perio-pad-3');
    final exam = key.currentState!.currentExam!;
    expect(exam.tooth(18).probing, {'BM': 2});
    expect(exam.tooth(17).probing, isEmpty);
    expect(exam.tooth(16).probing, {'BD': 3});
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
  });

  testWidgets('comparing two exams shows how many sites got better or worse', (tester) async {
    final saved = <PerioExam>[];
    await pumpTab(
      tester,
      saved: saved,
      exams: [
        PerioExam(id: 'a', date: DateTime(2026, 1, 5), teeth: {'16': const PerioTooth(probing: {'BD': 6, 'BC': 4})}),
        PerioExam(id: 'b', date: DateTime(2026, 6, 5), teeth: {'16': const PerioTooth(probing: {'BD': 4, 'BC': 5})}),
      ],
    );
    expect(find.text('قارن مع فحص آخر'), findsOneWidget);
    await tester.tap(find.text('قارن مع فحص آخر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قارن مع 2026-01-05').last);
    await tester.pumpAndSettle();
    expect(find.text('تحسّن: 1'), findsOneWidget);
    expect(find.text('ساء: 1'), findsOneWidget);
  });
}
