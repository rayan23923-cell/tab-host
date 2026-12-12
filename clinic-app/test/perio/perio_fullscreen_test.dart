import 'package:azo_clinic/models/perio_exam.dart';
import 'package:azo_clinic/widgets/chart_focus.dart';
import 'package:azo_clinic/widgets/perio/perio_chart_tab.dart';
import 'package:azo_clinic/widgets/perio/perio_chart_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('full screen shows one jaw fitted beside the entry pad, and follows the entry to the lower jaw',
      (tester) async {
    tester.view.physicalSize = const Size(800, 380); // a phone on its side
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final saved = <PerioExam>[];
    final key = GlobalKey<PerioChartTabState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('علي حسين')),
          body: PerioChartTab(
            key: key,
            patientName: 'علي حسين',
            exams: const [],
            dentalChart: const {},
            examinerName: 'Dr A',
            saveDelay: const Duration(milliseconds: 50),
            onSave: (e) async => saved.add(e),
            onDelete: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ابدأ أول فحص'));
    await tester.pumpAndSettle();

    final open = find.byKey(const ValueKey('perio-fullscreen'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();

    final state = key.currentState!;
    expect(state.isFullscreen, isTrue);
    expect(state.fullscreenJaw, 'upper');
    expect(find.text('علي حسين'), findsNothing);

    // The jaw on screen fits whole, beside the rail and the pad.
    final screen = Offset.zero & const Size(800, 380);
    final chart = tester.getRect(find.byType(PerioChartView));
    expect(screen.contains(chart.topLeft) && screen.contains(chart.bottomRight - const Offset(1, 1)), isTrue,
        reason: 'chart $chart');
    expect(tester.getRect(find.byType(ChartFocusRail)).overlaps(chart), isFalse);

    // The pad is on screen with the chart: no scrolling between them.
    final pad = find.byKey(const ValueKey('perio-pad-5'));
    expect(screen.contains(tester.getCenter(pad)), isTrue);
    await tester.tap(pad);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('perio-pad-3')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('perio-pad-4')));
    await tester.pumpAndSettle();
    expect(state.currentExam!.tooth(18).probing, {'BD': 5, 'BC': 3, 'BM': 4});

    // Jaw buttons switch what is shown.
    await tester.tap(find.byKey(const ValueKey('perio-focus-lower')));
    await tester.pumpAndSettle();
    expect(state.fullscreenJaw, 'lower');
    await tester.tap(find.byKey(const ValueKey('perio-focus-both')));
    await tester.pumpAndSettle();
    expect(state.fullscreenJaw, 'both');
    final both = tester.getRect(find.byType(PerioChartView));
    expect(both.bottom, lessThanOrEqualTo(380.5));

    await tester.tap(find.byKey(const ValueKey('perio-focus-exit')));
    await tester.pumpAndSettle();
    expect(state.isFullscreen, isFalse);
    expect(find.text('علي حسين'), findsWidgets);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(saved.last.tooth(18).probing, {'BD': 5, 'BC': 3, 'BM': 4});
    expect(tester.takeException(), isNull);
  });
}
