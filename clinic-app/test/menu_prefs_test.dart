import 'package:azo_clinic/providers/menu_prefs_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each user picks their sections once, and the choice is kept per user', () async {
    SharedPreferences.setMockInitialValues({});
    final menu = MenuPrefsProvider();
    await menu.loadFor('u1');
    expect(menu.needsSetup, isTrue);
    expect(menu.isVisible('pharmacy'), isTrue); // nothing chosen yet: everything shows

    await menu.save({'pharmacy', 'patients'});
    expect(menu.needsSetup, isFalse);
    expect(menu.isVisible('pharmacy'), isTrue);
    expect(menu.isVisible('cost'), isFalse);

    await menu.loadFor('u2');
    expect(menu.needsSetup, isTrue);

    final again = MenuPrefsProvider();
    await again.loadFor('u1');
    expect(again.needsSetup, isFalse);
    expect(again.visible, {'pharmacy', 'patients'});
  });

  test('no signed-in user never asks', () async {
    SharedPreferences.setMockInitialValues({});
    final menu = MenuPrefsProvider();
    await menu.loadFor(null);
    expect(menu.needsSetup, isFalse);
  });
}
