import 'package:azo_clinic/widgets/dental_chart_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('full screen shows the chart alone, follows new data and keeps the zoom', (tester) async {
    tester.view.physicalSize = const Size(800, 380); // a phone on its side
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final changes = <String>[];
    var chart = <String, String>{};
    late StateSetter setOuter;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('علي حسين')),
          body: StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return DentalChartWidget(
                dentalChart: chart,
                dentalSurfaces: const {},
                surfaceStatuses: const {},
                teethWithRadiographs: const {},
                onToothTap: (_, __) {},
                onSurfaceTap: (_, __) {},
                onRadiographTap: (_) {},
                onStatusChange: (id, s) async {
                  changes.add('$id:$s');
                  // the provider saves it and the patient screen rebuilds
                  setOuter(() => chart = {...chart, id: s});
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // zoom in once on the patient screen, then open full screen
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    expect(find.text('115%'), findsOneWidget);
    await tester.tap(find.byTooltip('ملء الشاشة'));
    await tester.pumpAndSettle();

    expect(find.text('علي حسين'), findsNothing, reason: 'the patient header is covered');
    expect(find.byTooltip('خروج من ملء الشاشة'), findsOneWidget);
    expect(find.text('115%'), findsOneWidget, reason: 'the zoom carries over');

    // a status saved from the full-screen page shows there right away
    final state = tester.state(find.byType(DentalChartWidget).last);
    expect(state.mounted, isTrue);
    await (tester.widget<DentalChartWidget>(find.byType(DentalChartWidget).last).onStatusChange!('16', 'missing'));
    await tester.pumpAndSettle();
    expect(changes, ['16:missing']);
    expect(tester.widget<DentalChartWidget>(find.byType(DentalChartWidget).last).dentalChart['16'], 'missing');

    // zoom out in full screen, leave, and the patient screen keeps it
    await tester.tap(find.byTooltip('تصغير'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    await tester.tap(find.byTooltip('خروج من ملء الشاشة'));
    await tester.pumpAndSettle();

    expect(find.text('علي حسين'), findsOneWidget);
    expect(find.byTooltip('ملء الشاشة'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rotate button is offered in full screen on phones', (tester) async {
    tester.view.physicalSize = const Size(380, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DentalChartWidget(
            dentalChart: const {},
            dentalSurfaces: const {},
            surfaceStatuses: const {},
            teethWithRadiographs: const {},
            onToothTap: (_, __) {},
            onSurfaceTap: (_, __) {},
            onRadiographTap: (_) {},
            onStatusChange: (_, __) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('تدوير الشاشة'), findsNothing);
    await tester.tap(find.byTooltip('ملء الشاشة'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('تدوير الشاشة'), findsOneWidget);
    await tester.tap(find.byTooltip('تدوير الشاشة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('خروج من ملء الشاشة'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('ملء الشاشة'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
