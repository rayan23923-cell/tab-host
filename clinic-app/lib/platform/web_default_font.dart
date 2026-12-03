import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';

/// In the browser, any text whose style names no font family (a `TextStyle(...)` passed straight
/// to a widget, which many screens do) is drawn with the engine's default family, "Roboto", which
/// Flutter downloads from fonts.gstatic.com. On a clinic network with no internet that download
/// fails and such text simply doesn't appear. Registering the bundled Cairo font (Arabic + Latin)
/// under that default name means the engine always finds it locally. No-op outside the web.
Future<void> registerWebDefaultFont() async {
  if (!kIsWeb) return;
  try {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await loader.load();
  } catch (e) {
    debugPrint('Web default font registration failed: $e');
  }
}
