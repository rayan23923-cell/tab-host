import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart' as gf;

/// Drop-in for the few `GoogleFonts` calls the app makes, imported in place of
/// package:google_fonts.
///
/// google_fonts downloads its fonts from fonts.gstatic.com when they're first used. The browser
/// version is opened from the clinic server over the clinic's own network, which often has no
/// internet at all, and in a browser a font that can't be downloaded means text that doesn't
/// render (Arabic especially). So on the web every one of these returns the Cairo font bundled
/// in assets/fonts instead, which covers both Arabic and Latin text. Native builds are unchanged.
class GoogleFonts {
  GoogleFonts._();

  static const String _bundledFamily = 'Cairo';

  static TextStyle inter({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    TextDecoration? decoration,
  }) {
    if (kIsWeb) return _bundled(fontSize, fontWeight, color, decoration);
    return gf.GoogleFonts.inter(fontSize: fontSize, fontWeight: fontWeight, color: color, decoration: decoration);
  }

  static TextStyle cairo({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    TextDecoration? decoration,
  }) {
    if (kIsWeb) return _bundled(fontSize, fontWeight, color, decoration);
    return gf.GoogleFonts.cairo(fontSize: fontSize, fontWeight: fontWeight, color: color, decoration: decoration);
  }

  static TextTheme interTextTheme([TextTheme? textTheme]) {
    if (kIsWeb) {
      return (textTheme ?? ThemeData.light().textTheme).apply(fontFamily: _bundledFamily);
    }
    return gf.GoogleFonts.interTextTheme(textTheme);
  }

  static TextStyle _bundled(double? fontSize, FontWeight? fontWeight, Color? color, TextDecoration? decoration) =>
      TextStyle(
        fontFamily: _bundledFamily,
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        decoration: decoration,
      );
}
