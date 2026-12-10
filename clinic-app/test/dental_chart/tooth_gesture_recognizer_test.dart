import 'dart:math' as math;
import 'dart:ui';

import 'package:azo_clinic/widgets/dental_chart/tooth_gesture_recognizer.dart';
import 'package:flutter_test/flutter_test.dart';

List<Offset> line(Offset a, Offset b, {int n = 20, double jitter = 0}) => List.generate(n + 1, (i) {
      final t = i / n;
      final j = jitter == 0 ? 0.0 : math.sin(i * 1.7) * jitter;
      return Offset(a.dx + (b.dx - a.dx) * t + j, a.dy + (b.dy - a.dy) * t - j);
    });

void main() {
  test('X (two crossing diagonals) = extracted', () {
    expect(
      ToothGestureRecognizer.recognize([
        line(const Offset(0, 0), const Offset(40, 60), jitter: 1.5),
        line(const Offset(40, 0), const Offset(0, 60), jitter: 1.5),
      ]),
      'missing',
    );
  });

  test('vertical stroke along the root = root canal', () {
    expect(ToothGestureRecognizer.recognize([line(const Offset(20, 0), const Offset(24, 90), jitter: 1)]), 'root_canal');
  });

  test('horizontal stroke = filling', () {
    expect(ToothGestureRecognizer.recognize([line(const Offset(0, 50), const Offset(45, 54))]), 'filled');
  });

  test('single diagonal = needs extraction', () {
    expect(ToothGestureRecognizer.recognize([line(const Offset(0, 60), const Offset(40, 0))]), 'to_be_extracted');
  });

  test('circle = crown', () {
    final pts = List.generate(40, (i) {
      final a = i / 39 * 2 * math.pi * 1.05;
      return Offset(30 + 25 * math.cos(a), 40 + 35 * math.sin(a));
    });
    expect(ToothGestureRecognizer.recognize([pts]), 'crowned');
  });

  test('zig-zag scribble = decay', () {
    final pts = <Offset>[];
    for (var i = 0; i < 8; i++) {
      pts.add(Offset(i.isEven ? 0 : 40, 30 + i * 3.0));
    }
    expect(ToothGestureRecognizer.recognize([pts]), 'decayed');
  });

  test('a tap is not a drawing', () {
    expect(ToothGestureRecognizer.recognize([[const Offset(5, 5), const Offset(6, 6)]]), isNull);
  });

  test('circle then X = extracted, circle then slash = needs extraction', () {
    final circle = List.generate(40, (i) {
      final a = i / 39 * 2 * math.pi * 1.05;
      return Offset(60 + 55 * math.cos(a), 40 + 35 * math.sin(a));
    });
    expect(ToothGestureRecognizer.isClosedLoop(circle), isTrue);
    expect(
      ToothGestureRecognizer.recognize([
        circle,
        line(const Offset(30, 10), const Offset(90, 70)),
        line(const Offset(90, 10), const Offset(30, 70)),
      ]),
      'missing',
    );
    expect(ToothGestureRecognizer.recognize([circle, line(const Offset(30, 70), const Offset(90, 10))]), 'to_be_extracted');
  });
}
