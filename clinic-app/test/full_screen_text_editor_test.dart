import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/widgets/full_screen_text_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('expand button edits notes in a full-screen editor that fits above the keyboard', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController(text: 'old');
    String? saved;
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => L10nProvider(),
      child: MaterialApp(
        home: Scaffold(
          body: TextField(
            controller: controller,
            decoration: InputDecoration(
              suffixIcon: ExpandEditorButton(controller: controller, title: 'Notes', onSaved: (v) => saved = v),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byIcon(Icons.open_in_full));
    await tester.pumpAndSettle();
    // Keyboard up: 350 px of the 800 px screen.
    tester.view.viewInsets = const FakeViewPadding(bottom: 350);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final editor = find.byType(TextField).last;
    expect(tester.getRect(editor).bottom, lessThanOrEqualTo(450));
    await tester.enterText(editor, 'new long note');
    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();
    expect(controller.text, 'new long note');
    expect(saved, 'new long note');
  });
}
