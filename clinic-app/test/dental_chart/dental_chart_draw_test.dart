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
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });
}
