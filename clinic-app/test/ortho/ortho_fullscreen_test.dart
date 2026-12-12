import 'package:azo_clinic/models/ortho_record.dart';
import 'package:azo_clinic/widgets/chart_focus.dart';
import 'package:azo_clinic/widgets/ortho/ortho_chart_tab.dart';
import 'package:azo_clinic/widgets/ortho/ortho_chart_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('full screen fits the whole chart beside the tools, with nothing over the teeth', (tester) async {
    tester.view.physicalSize = const Size(800, 380); // a phone on its side
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final saved = <OrthoVisit>[];
    final key = GlobalKey<OrthoChartTabState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('علي حسين')),
          body: OrthoChartTab(
            key: key,
            patientName: 'علي حسين',
            record: OrthoRecord(visits: [OrthoVisit(id: 'a', date: DateTime(2026, 1, 10))]),
            doctorName: 'Dr A',
            saveDelay: const Duration(milliseconds: 50),
            onSave: (v) async => saved.add(v),
            onDelete: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final open = find.byKey(const ValueKey('ortho-fullscreen'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();

    expect(key.currentState!.isFullscreen, isTrue);
    expect(find.text('علي حسين'), findsNothing, reason: 'the patient header is covered');
    expect(find.byKey(const ValueKey('ortho-focus-exit')), findsOneWidget);

    // The whole chart is on the screen, and the rail of buttons is beside it, not over it.
    final screen = Offset.zero & const Size(800, 380);
    var chart = tester.getRect(find.byType(OrthoChartView));
    final rail = tester.getRect(find.byType(ChartFocusRail));
    expect(screen.contains(chart.topLeft) && screen.contains(chart.bottomRight - const Offset(1, 1)), isTrue,
        reason: 'chart $chart');
    expect(rail.overlaps(chart), isFalse);
    final withPanel = chart.width;

    // A tap on a tooth works on the full-screen chart.
    key.currentState!.selectTool(OrthoTool.bracket);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ortho-tooth-11')));
    await tester.pumpAndSettle();
    expect(key.currentState!.currentVisit!.items.map((i) => i.identity), ['bracket:11']);

    // Hiding the tools gives the chart more room.
    await tester.tap(find.byKey(const ValueKey('ortho-focus-panel')));
    await tester.pumpAndSettle();
    chart = tester.getRect(find.byType(OrthoChartView));
    expect(chart.width, greaterThan(withPanel));
    expect(chart.bottom, lessThanOrEqualTo(380.5));

    await tester.tap(find.byKey(const ValueKey('ortho-focus-exit')));
    await tester.pumpAndSettle();
    expect(key.currentState!.isFullscreen, isFalse);
    expect(find.text('علي حسين'), findsWidgets);
    expect(find.byType(OrthoChartView, skipOffstage: false), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(saved.last.items.map((i) => i.identity), ['bracket:11']);
    expect(tester.takeException(), isNull);
  });
}
