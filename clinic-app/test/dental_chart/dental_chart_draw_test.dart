import 'dart:math' as math;

import 'package:azo_clinic/widgets/dental_chart_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('drawing an X on a tooth in draw mode marks it extracted', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final changes = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DentalChartWidget(
          dentalChart: const {},
          dentalSurfaces: const {},
          surfaceStatuses: const {},
          teethWithRadiographs: const {},
          onToothTap: (_, __) {},
          onSurfaceTap: (_, __) {},
          onRadiographTap: (_) {},
          onStatusChange: (id, s) async => changes.add('$id:$s'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // wide screen -> draw mode is on by default
    final box = tester.getRect(find.text('16'));
    final c = Offset(box.center.dx, box.center.dy + 110); // over the tooth
    Future<void> stroke(Offset a, Offset b) async {
      final g = await tester.startGesture(a);
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(Offset.lerp(a, b, i / 10)!);
      }
      await g.up();
      await tester.pump(const Duration(milliseconds: 100));
    }

    await stroke(c + const Offset(-18, -40), c + const Offset(18, 40));
    await stroke(c + const Offset(18, -40), c + const Offset(-18, 40));
    await tester.pump(const Duration(milliseconds: 800));
    expect(changes, ['16:missing']);

    // a vertical line along the root of 46 = root canal
    final r = tester.getRect(find.text('46'));
    final root = Offset(r.center.dx, r.center.dy - 80);
    await stroke(root + const Offset(0, -45), root + const Offset(2, 45));
    await tester.pump(const Duration(milliseconds: 800));
    expect(changes.last, '46:root_canal');
    await tester.pumpAndSettle(const Duration(seconds: 7));
  });

  Future<List<String>> pumpChart(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final changes = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DentalChartWidget(
          dentalChart: const {},
          dentalSurfaces: const {},
          surfaceStatuses: const {},
          teethWithRadiographs: const {},
          onToothTap: (_, __) {},
          onSurfaceTap: (_, __) {},
          onRadiographTap: (_) {},
          onStatusChange: (id, s) async => changes.add('$id:$s'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return changes;
  }

  Future<void> drawPath(WidgetTester tester, List<Offset> pts) async {
    final g = await tester.startGesture(pts.first);
    for (final p in pts.skip(1)) {
      await g.moveTo(p);
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// An ellipse around the crowns of teeth 13, 12 and 11.
  Future<Offset> circleFrontTeeth(WidgetTester tester) async {
    final a = tester.getRect(find.text('13'));
    final b = tester.getRect(find.text('11'));
    final centre = Offset((a.center.dx + b.center.dx) / 2, a.center.dy + 110);
    final rx = (b.center.dx - a.center.dx) / 2 + 26;
    final pts = List.generate(48, (i) {
      final t = i / 47 * 2 * math.pi * 1.04;
      return centre + Offset(rx * math.cos(t), 80 * math.sin(t));
    });
    await drawPath(tester, pts);
    return centre;
  }

  List<Offset> seg(Offset a, Offset b) => List.generate(11, (i) => Offset.lerp(a, b, i / 10)!);

  testWidgets('circle around several teeth = bridge on all of them', (tester) async {
    final changes = await pumpChart(tester);
    await circleFrontTeeth(tester);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(changes, ['13:bridge', '12:bridge', '11:bridge']);
    await tester.pumpAndSettle(const Duration(seconds: 7));
  });

  testWidgets('circle then X over it = all circled teeth extracted', (tester) async {
    final changes = await pumpChart(tester);
    final c = await circleFrontTeeth(tester);
    await drawPath(tester, seg(c + const Offset(-50, -50), c + const Offset(50, 50)));
    await drawPath(tester, seg(c + const Offset(50, -50), c + const Offset(-50, 50)));
    await tester.pump(const Duration(milliseconds: 800));
    expect(changes, ['13:missing', '12:missing', '11:missing']);
    await tester.pumpAndSettle(const Duration(seconds: 7));
  });

  testWidgets('circle then one slanted line = all circled teeth need extraction', (tester) async {
    final changes = await pumpChart(tester);
    final c = await circleFrontTeeth(tester);
    await drawPath(tester, seg(c + const Offset(-50, 50), c + const Offset(50, -50)));
    await tester.pump(const Duration(milliseconds: 800));
    expect(changes, ['13:to_be_extracted', '12:to_be_extracted', '11:to_be_extracted']);
    await tester.pumpAndSettle(const Duration(seconds: 7));
  });

  testWidgets('floating toggle switches between move and draw', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DentalChartWidget(
          dentalChart: const {},
          dentalSurfaces: const {},
          surfaceStatuses: const {},
          teethWithRadiographs: const {},
          onToothTap: (_, __) {},
          onSurfaceTap: (_, __) {},
          onRadiographTap: (_) {},
          onStatusChange: (id, s) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('وضع التحريك مفعل'), findsOneWidget);
    await tester.tap(find.text('رسم'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('وضع الرسم مفعل'), findsOneWidget);
  });
}
