import 'package:azo_clinic/widgets/anesok_zoomable_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(CameraZoomController zoom) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 400,
          height: 300,
          child: ZoomableFrame(controller: zoom, child: const ColoredBox(key: Key('picture'), color: Colors.red)),
        ),
      ),
    );

Matrix4 _matrix(WidgetTester tester) => tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value;

void main() {
  group('CameraZoomController', () {
    test('each press multiplies by 1.25 and is clamped to 1x..5x', () {
      final z = CameraZoomController();
      expect(z.zoom, 1.0);
      z.zoomIn();
      expect(z.zoom, 1.25);
      z.zoomIn(2);
      expect(z.zoom, closeTo(1.25 * 1.25 * 1.25, 1e-9));
      z.zoomIn(50);
      expect(z.zoom, CameraZoomController.maxZoom);
      expect(z.canZoomIn, isFalse);
      z.zoomOut(50);
      expect(z.zoom, CameraZoomController.minZoom);
      expect(z.canZoomOut, isFalse);
    });

    test('the camera key cycles through the levels and wraps to 1x after the biggest', () {
      final z = CameraZoomController();
      final seen = <double>[];
      for (var i = 0; i < 9; i++) {
        z.cycle();
        seen.add(z.zoom);
      }
      expect(seen, [1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 1.0, 1.5, 2.0]);
    });

    test('several presses at once are applied one after another, including the wrap', () {
      final z = CameraZoomController()..cycle(7);
      expect(z.zoom, 1.0);
      z.cycle(3); // 1.5, 2, 2.5
      expect(z.zoom, 2.5);
    });

    test('from a pinched zoom the key goes to the next level above it', () {
      final z = CameraZoomController()..reportGesture(2.2);
      z.cycle();
      expect(z.zoom, 2.5);
      z.reportGesture(4.7);
      z.cycle();
      expect(z.zoom, 5.0);
      z.cycle();
      expect(z.zoom, 1.0);
    });

    test('notifies only when the zoom actually changes', () {
      final z = CameraZoomController();
      var n = 0;
      z.addListener(() => n++);
      z.zoomOut(); // already at 1x
      z.reset();
      expect(n, 0);
      z.zoomIn();
      z.reset();
      expect(n, 2);
    });
  });

  group('ZoomableFrame', () {
    testWidgets('a zoom-in press enlarges the picture about its centre', (tester) async {
      final zoom = CameraZoomController();
      await tester.pumpWidget(_host(zoom));
      final before = tester.getRect(find.byKey(const Key('picture')));

      zoom.zoomIn(2); // 1.5625x
      await tester.pump();

      final m = _matrix(tester);
      expect(m.getMaxScaleOnAxis(), closeTo(1.5625, 1e-6));
      // The centre of the viewport maps to itself: zoom about the middle, not the corner.
      final centre = before.center - before.topLeft;
      final mapped = MatrixUtils.transformPoint(m, centre);
      expect(mapped.dx, closeTo(centre.dx, 1e-6));
      expect(mapped.dy, closeTo(centre.dy, 1e-6));
      // The enlarged picture still covers the whole viewport (no gap at an edge).
      expect(MatrixUtils.transformPoint(m, Offset.zero).dx, lessThanOrEqualTo(0));
      expect(MatrixUtils.transformPoint(m, Offset.zero).dy, lessThanOrEqualTo(0));
    });

    testWidgets('zooming back out and reset return to the untouched picture', (tester) async {
      final zoom = CameraZoomController();
      await tester.pumpWidget(_host(zoom));
      zoom.zoomIn(3);
      await tester.pump();
      zoom.zoomOut(3);
      await tester.pump();
      expect(_matrix(tester).getMaxScaleOnAxis(), closeTo(1.0, 1e-6));

      zoom.zoomIn(4);
      await tester.pump();
      zoom.reset();
      await tester.pump();
      expect(_matrix(tester).storage, Matrix4.identity().storage);
    });

    testWidgets('a pinch updates the controller, so the buttons and readout follow it', (tester) async {
      final zoom = CameraZoomController();
      await tester.pumpWidget(_host(zoom));
      final centre = tester.getCenter(find.byKey(const Key('picture')));

      final a = await tester.startGesture(centre + const Offset(-20, 0));
      final b = await tester.startGesture(centre + const Offset(20, 0));
      await tester.pump();
      await a.moveTo(centre + const Offset(-80, 0));
      await b.moveTo(centre + const Offset(80, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();

      expect(zoom.zoom, greaterThan(1.5), reason: 'the fingers moved 4x further apart');
      expect(zoom.zoom, closeTo(_matrix(tester).getMaxScaleOnAxis(), 1e-6));
    });

    testWidgets('double tap resets the zoom', (tester) async {
      final zoom = CameraZoomController()..zoomIn(3);
      await tester.pumpWidget(_host(zoom));
      await tester.pump();
      await tester.tap(find.byKey(const Key('picture')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('picture')));
      await tester.pumpAndSettle();
      expect(zoom.zoom, 1.0);
    });

    testWidgets('a zoom requested before the first layout is applied once the view exists', (tester) async {
      final zoom = CameraZoomController()..zoomIn(2);
      await tester.pumpWidget(_host(zoom));
      await tester.pump();
      expect(_matrix(tester).getMaxScaleOnAxis(), closeTo(1.5625, 1e-6));
    });
  });
}
