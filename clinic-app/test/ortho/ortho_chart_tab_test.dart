import 'package:azo_clinic/models/ortho_record.dart';
import 'package:azo_clinic/widgets/ortho/ortho_chart_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<GlobalKey<OrthoChartTabState>> pumpTab(
    WidgetTester tester, {
    OrthoRecord record = OrthoRecord.empty,
    required List<OrthoVisit> saved,
    List<String>? deleted,
  }) async {
    tester.view.physicalSize = const Size(1400, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<OrthoChartTabState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrthoChartTab(
            key: key,
            patientName: 'Test',
            record: record,
            doctorName: 'Dr A',
            saveDelay: const Duration(milliseconds: 50),
            onSave: (v) async => saved.add(v),
            onDelete: (id) async => deleted?.add(id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return key;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> tapTooth(WidgetTester tester, int tooth) async {
    final f = find.byKey(ValueKey('ortho-tooth-$tooth'));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('first visit, brackets go on with a tap and come off with a second tap', (tester) async {
    final saved = <OrthoVisit>[];
    final key = await pumpTab(tester, saved: saved);
    expect(find.text('ابدأ أول زيارة'), findsOneWidget);
    await tester.tap(find.text('ابدأ أول زيارة'));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    expect(saved.single.doctor, 'Dr A');
    expect(find.text('الزيارة 1 من 1'), findsOneWidget);

    await tapKey(tester, 'ortho-tool-bracket');
    await tapTooth(tester, 13);
    await tapTooth(tester, 23);
    var v = key.currentState!.currentVisit!;
    expect(v.items.map((i) => i.identity), ['bracket:13', 'bracket:23']);
    expect(v.items.first.prop('material'), 'metal');

    await tapTooth(tester, 23);
    v = key.currentState!.currentVisit!;
    expect(v.items.map((i) => i.identity), ['bracket:13']);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(saved.last.items.map((i) => i.identity), ['bracket:13']);
    expect(find.text('(+) حاصرة معدنية 13'), findsOneWidget);
  });

  testWidgets('two-tooth tools: chain by two taps, spring by drawing, elastic by its teeth', (tester) async {
    final saved = <OrthoVisit>[];
    final key = await pumpTab(tester, saved: saved);
    await key.currentState!.newVisit();
    await tester.pumpAndSettle();

    await tapKey(tester, 'ortho-tool-chain');
    await tapTooth(tester, 33);
    await tapTooth(tester, 43);
    var v = key.currentState!.currentVisit!;
    expect(v.items.single.identity, 'chain:33-43');
    expect(v.items.single.prop('color'), 'grey');

    key.currentState!.selectTool(OrthoTool.coil);
    key.currentState!.dragTeeth(14, 16);
    // Two teeth on different jaws make nothing.
    key.currentState!.dragTeeth(14, 46);
    await tester.pumpAndSettle();
    v = key.currentState!.currentVisit!;
    expect(v.items.map((i) => i.identity), ['chain:33-43', 'coil:14-16']);

    await tapKey(tester, 'ortho-tool-elastic');
    await tapTooth(tester, 13);
    await tapTooth(tester, 46);
    v = key.currentState!.currentVisit!;
    final elastic = v.items.last;
    expect(elastic.identity, 'elastic:13-46');
    expect(elastic.prop('kind'), 'class2');

    key.currentState!.selectTool(OrthoTool.wire);
    key.currentState!.dragTeeth(16, 26);
    await tester.pumpAndSettle();
    v = key.currentState!.currentVisit!;
    expect(v.upperWire?.from, 16);
    expect(v.upperWire?.to, 26);
    expect(find.text('سلك نيكل تيتانيوم دائري 0.014'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(saved.last.upperWire?.from, 16);
  });

  testWidgets('a new visit copies the last one and the log shows only what changed', (tester) async {
    final saved = <OrthoVisit>[];
    final first = OrthoVisit(
      id: 'a',
      date: DateTime(2026, 1, 10),
      doctor: 'Dr A',
      items: const [
        OrthoItem(id: '1', type: OrthoItemType.bracket, teeth: [11], props: {'material': 'metal'}),
        OrthoItem(id: '2', type: OrthoItemType.bracket, teeth: [21], props: {'material': 'metal'}),
      ],
    );
    final key = await pumpTab(tester, saved: saved, record: OrthoRecord(visits: [first]));
    expect(find.text('الزيارة 1 من 1'), findsOneWidget);

    await tapKey(tester, 'ortho-new-visit');
    expect(find.text('الزيارة 2 من 2'), findsOneWidget);
    var v = key.currentState!.currentVisit!;
    expect(v.items.map((i) => i.identity), ['bracket:11', 'bracket:21']);
    expect(find.text('لا تغيير عن الزيارة السابقة.'), findsOneWidget);

    key.currentState!.selectTool(OrthoTool.ligature);
    key.currentState!.dragTeeth(11, 21);
    await tester.pumpAndSettle();
    expect(find.text('(+) ربط سلكي 11 إلى 21'), findsOneWidget);

    // Star the visit and tag a tooth with a long press.
    await tapKey(tester, 'ortho-star');
    key.currentState!.tagTooth(11);
    await tester.pumpAndSettle();
    v = key.currentState!.currentVisit!;
    expect(v.starred, isTrue);
    expect(v.notes.trim(), '#11');
    expect(v.taggedTeeth, {11});

    // Back to the first visit: its own items, and the log of a first visit.
    await tapKey(tester, 'ortho-visit-dot-0');
    expect(find.text('الزيارة 1 من 2'), findsOneWidget);
    expect(key.currentState!.currentVisit!.id, 'a');
    expect(find.text('سجل الزيارة (أول زيارة)'), findsOneWidget);
    expect(saved.last.starred, isTrue);
  });

  testWidgets('tapping a tooth shows what is on it, and an item can be removed there', (tester) async {
    final saved = <OrthoVisit>[];
    final visit = OrthoVisit(
      id: 'a',
      date: DateTime(2026, 1, 10),
      items: const [OrthoItem(id: '1', type: OrthoItemType.band, teeth: [16])],
    );
    final key = await pumpTab(tester, saved: saved, record: OrthoRecord(visits: [visit]));
    await tapTooth(tester, 16);
    expect(find.text('السن 16'), findsOneWidget);
    await tester.tap(find.text('طوق مع أنبوب').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إزالة'));
    await tester.pumpAndSettle();
    expect(key.currentState!.currentVisit!.items, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(saved.last.items, isEmpty);
  });
}
