import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:azo_clinic/widgets/anesok_live_frame_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A PNG that is [width] x 1, so different frames are told apart by their width.
Future<Uint8List> _png(int width) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), 1), Paint());
  final image = await recorder.endRecording().toImage(width, 1);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  return bytes.buffer.asUint8List();
}

void main() {
  testWidgets('shows the placeholder, then the newest frame when several arrive at once', (tester) async {
    await tester.runAsync(() async {
      final frames = StreamController<Uint8List>.broadcast();
      addTearDown(frames.close);
      final pngs = [for (var w = 1; w <= 5; w++) await _png(w)];

      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: LiveFrameView(frames: frames.stream, placeholder: const Text('waiting')),
      ));
      expect(find.text('waiting'), findsOneWidget);

      // Five frames in one burst: decoding is slower than that, so the intermediate ones must be skipped.
      for (final p in pngs) {
        frames.add(p);
      }
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        final raw = find.byType(RawImage);
        if (raw.evaluate().isNotEmpty && tester.widget<RawImage>(raw).image?.width == 5) break;
      }
      expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 5, reason: 'the newest frame wins');
      expect(find.text('waiting'), findsNothing);

      await tester.pumpWidget(const SizedBox()); // disposes without touching a freed image
    });
  });

  testWidgets('a corrupt frame is ignored and the next good one is shown', (tester) async {
    await tester.runAsync(() async {
      final frames = StreamController<Uint8List>.broadcast();
      addTearDown(frames.close);
      final good = await _png(3);

      await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: LiveFrameView(frames: frames.stream)));
      frames.add(Uint8List.fromList([1, 2, 3, 4]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      frames.add(good);
      for (var i = 0; i < 100 && find.byType(RawImage).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 3);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
