import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:azo_clinic/services/stl/prepared_mesh.dart';
import 'package:azo_clinic/services/stl/stl_parser.dart';
import 'package:azo_clinic/widgets/stl_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stl_test_helpers.dart';

const _size = 200;

/// Renders [mesh] with [MeshPainter] into RGBA bytes (no background: uncovered pixels stay transparent).
Future<Uint8List> render(PreparedMesh mesh, {double yaw = 0, double pitch = 0, double zoom = 1}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  MeshPainter(
    mesh: mesh,
    scratch: MeshRenderScratch(mesh),
    yaw: yaw,
    pitch: pitch,
    zoom: zoom,
    pan: Offset.zero,
    baseColor: const Color(0xFFEFE6D2),
  ).paint(canvas, Size(_size.toDouble(), _size.toDouble()));
  final image = await recorder.endRecording().toImage(_size, _size);
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

List<int> pixel(Uint8List rgba, int x, int y) {
  final o = (y * _size + x) * 4;
  return [rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3]];
}

int covered(Uint8List rgba) {
  var n = 0;
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] > 0) n++;
  }
  return n;
}

PreparedMesh cube({bool inverted = false}) => prepareMesh(parseStl(binaryStl(cubeTriangles(inverted: inverted))));

void main() {
  testWidgets('a cube seen from the front fills the middle of the view and leaves the corners empty', (tester) async {
    await tester.runAsync(() async {
      final img = await render(cube());
      final centre = pixel(img, 100, 100);
      expect(centre[3], 255, reason: 'centre is covered');
      // Lit ivory: bright, warm (red >= blue), never black.
      expect(centre[0], greaterThan(120));
      expect(centre[0], greaterThanOrEqualTo(centre[2]));
      expect(pixel(img, 2, 2)[3], 0, reason: 'corner is outside the model');
      expect(pixel(img, 197, 197)[3], 0);
      // A unit cube spans 2 * 0.45 * 200 = 180 px: ~81% of the view.
      final ratio = covered(img) / (_size * _size);
      expect(ratio, inInclusiveRange(0.75, 0.85));
    });
  });

  testWidgets('rotating changes the picture, zooming in covers more of the view', (tester) async {
    await tester.runAsync(() async {
      final m = cube();
      final front = await render(m);
      final turned = await render(m, yaw: 0.7, pitch: 0.4);
      expect(turned, isNot(equals(front)));
      final small = covered(await render(m, zoom: 0.5));
      final big = covered(await render(m, zoom: 1.0));
      expect(big, greaterThan(small * 2));
    });
  });

  testWidgets('a model whose triangles are wound the other way renders the same as a normal one', (tester) async {
    await tester.runAsync(() async {
      final a = await render(cube(), yaw: 0.6, pitch: -0.4);
      final b = await render(cube(inverted: true), yaw: 0.6, pitch: -0.4);
      expect((covered(a) - covered(b)).abs(), lessThan(_size), reason: 'same silhouette');
      // Same shading at the centre within a few levels (two-sided lighting).
      final ca = pixel(a, 100, 100), cb = pixel(b, 100, 100);
      for (var k = 0; k < 3; k++) {
        expect((ca[k] - cb[k]).abs(), lessThan(12));
      }
    });
  });

  testWidgets('the sample tooth is drawn with depth: from another side the picture is different but not empty', (tester) async {
    await tester.runAsync(() async {
      final mesh = prepareMesh(parseStl(File('test/fixtures/sample_tooth.stl').readAsBytesSync()));
      final a = await render(mesh, yaw: 0.6, pitch: -0.45);
      final b = await render(mesh, yaw: 2.4, pitch: -0.45);
      expect(covered(a), greaterThan(_size * 20));
      expect(covered(b), greaterThan(_size * 20));
      expect(a, isNot(equals(b)));
    });
  });

  testWidgets('StlViewer shows its size overlay and survives drag, pinch-free zoom and double tap', (tester) async {
    final mesh = cube();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 300, height: 300, child: StlViewer(model: PreparedModel.single(mesh))))));
    expect(find.textContaining('12 triangles'), findsOneWidget);
    expect(find.textContaining('1.0 × 1.0 × 1.0'), findsOneWidget);

    await tester.drag(find.byType(StlViewer), const Offset(60, 20));
    await tester.pump();
    await tester.drag(find.byType(StlViewer), const Offset(-30, -50));
    await tester.pump();
    await tester.tap(find.byType(StlViewer));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byType(StlViewer));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
