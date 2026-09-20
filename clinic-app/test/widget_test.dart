import 'package:azo_clinic/providers/clinic_provider.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:azo_clinic/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Smoke test: the first screen a user sees (login) builds with its real providers and does not throw.
/// It replaces the old test that still looked for the "MikroTik Manager" screen this app used to be, and
/// pumped `AZOApp` without any providers.
///
/// `AZOApp` itself is not pumped here: it starts the window manager, the system tray and notification plugins,
/// which do not exist in a test environment.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'language_code': 'en'}));

  testWidgets('login screen builds and shows the credential fields', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => L10nProvider()),
          ChangeNotifierProvider(create: (_) => ClinicProvider()),
          ChangeNotifierProvider(create: (_) => PermissionProvider()),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(tester.takeException(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(TextField), findsAtLeastNWidgets(2), reason: 'username/email and password');
  });
}
