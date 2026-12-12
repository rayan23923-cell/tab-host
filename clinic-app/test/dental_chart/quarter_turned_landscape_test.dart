import 'package:azo_clinic/widgets/dental_chart_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('on an upright screen the chart is laid out as landscape and taps land where they show', (tester) async {
    tester.view.physicalSize = const Size(390, 844); // an iPhone held upright
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Size? seen;
    Size? mediaSize;
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: QuarterTurnedLandscape(
          child: Builder(
            builder: (context) {
              mediaSize = MediaQuery.sizeOf(context);
              return LayoutBuilder(
                builder: (context, box) {
                  seen = box.biggest;
                  return Row(
                    children: [
                      Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps.add('left'), child: const ColoredBox(color: Colors.red))),
                      Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps.add('right'), child: const ColoredBox(color: Colors.blue))),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    expect(seen, const Size(844, 390), reason: 'the chart gets the long side as its width');
    expect(mediaSize, const Size(844, 390));
    expect(MediaQuery.of(tester.element(find.byType(Row))).orientation, Orientation.landscape);

    // turned a quarter clockwise: the chart's left half is the top of the screen
    await tester.tapAt(const Offset(195, 200));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(const Offset(195, 650));
    await tester.pump(const Duration(milliseconds: 500));
    expect(taps, ['left', 'right']);
  });
}
