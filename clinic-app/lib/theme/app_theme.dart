import 'package:flutter/material.dart';

/// The app's accent colours. Appearance is two simple, independent choices:
/// light / dark / automatic, plus one of these accents. Every screen is built from
/// the same [AppTheme.build] so buttons, cards, fields and dialogs look the same
/// everywhere, whichever accent is picked.
enum AppAccent { blue, teal, violet, graphite }

extension AppAccentInfo on AppAccent {
  /// Main colour in light mode.
  Color get color => switch (this) {
        AppAccent.blue => const Color(0xFF1565C0),
        AppAccent.teal => const Color(0xFF00796B),
        AppAccent.violet => const Color(0xFF5E35B1),
        AppAccent.graphite => const Color(0xFF37474F),
      };

  /// A lighter tone of the same hue that reads well on dark backgrounds.
  Color get darkColor => switch (this) {
        AppAccent.blue => const Color(0xFF7FB3F5),
        AppAccent.teal => const Color(0xFF5FCFBF),
        AppAccent.violet => const Color(0xFFB39DDB),
        AppAccent.graphite => const Color(0xFFB0BEC5),
      };

  String label(bool arabic) => switch (this) {
        AppAccent.blue => arabic ? 'أزرق طبي' : 'Medical blue',
        AppAccent.teal => arabic ? 'فيروزي' : 'Teal',
        AppAccent.violet => arabic ? 'بنفسجي' : 'Violet',
        AppAccent.graphite => arabic ? 'رمادي داكن' : 'Graphite',
      };
}

/// Neutral colours shared by both modes, picked so the accent is the only strong colour on screen.
class _Neutrals {
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color text;
  final Color textMuted;

  const _Neutrals({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.text,
    required this.textMuted,
  });

  static const light = _Neutrals(
    background: Color(0xFFF4F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEEF1F4),
    border: Color(0xFFE1E5EA),
    text: Color(0xFF1B1F24),
    textMuted: Color(0xFF66707A),
  );

  static const dark = _Neutrals(
    background: Color(0xFF0F1215),
    surface: Color(0xFF181C20),
    surfaceAlt: Color(0xFF22272C),
    border: Color(0xFF2E343A),
    text: Color(0xFFE7EAED),
    textMuted: Color(0xFF9AA4AE),
  );
}

/// Colours of the current theme for screens that paint their own cards (the home screen and
/// the main frame). Set by [AppTheme.build], so it always matches the theme in use.
class AppPalette {
  final bool isDark;
  final Color primary;
  final Color primarySoft;
  final Color background;
  final Color card;
  final Color cardAlt;
  final Color border;
  final Color text;
  final Color textMuted;

  const AppPalette({
    required this.isDark,
    required this.primary,
    required this.primarySoft,
    required this.background,
    required this.card,
    required this.cardAlt,
    required this.border,
    required this.text,
    required this.textMuted,
  });
}

class AppTheme {
  AppTheme._();

  /// Brand blue, kept for the few screens that use it directly.
  static const primaryColor = Color(0xFF1565C0);

  /// Arabic is the default language, so the whole app uses the bundled Cairo font: it covers
  /// Arabic and Latin, looks the same on every platform and needs no internet.
  static const fontFamily = 'Cairo';

  static const double radius = 14;
  static const double radiusLarge = 20;

  /// Palette of the theme that was built last (the one on screen).
  static AppPalette palette = paletteFor(AppAccent.blue, Brightness.light);

  static AppPalette paletteFor(AppAccent accent, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final n = dark ? _Neutrals.dark : _Neutrals.light;
    final primary = dark ? accent.darkColor : accent.color;
    return AppPalette(
      isDark: dark,
      primary: primary,
      primarySoft: Color.alphaBlend(primary.withValues(alpha: dark ? 0.18 : 0.10), n.surface),
      background: n.background,
      card: n.surface,
      cardAlt: n.surfaceAlt,
      border: n.border,
      text: n.text,
      textMuted: n.textMuted,
    );
  }

  static ThemeData build(AppAccent accent, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final n = dark ? _Neutrals.dark : _Neutrals.light;
    final p = paletteFor(accent, brightness);
    final primary = p.primary;
    final onPrimary = dark ? const Color(0xFF0B1117) : Colors.white;

    final scheme = ColorScheme.fromSeed(
      seedColor: accent.color,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: p.primarySoft,
      onPrimaryContainer: dark ? accent.darkColor : accent.color,
      secondary: primary,
      onSecondary: onPrimary,
      surface: n.surface,
      onSurface: n.text,
      onSurfaceVariant: n.textMuted,
      surfaceContainerLowest: n.surface,
      surfaceContainerLow: n.surface,
      surfaceContainer: n.surfaceAlt,
      surfaceContainerHigh: n.surfaceAlt,
      surfaceContainerHighest: n.surfaceAlt,
      outline: n.textMuted,
      outlineVariant: n.border,
      error: dark ? const Color(0xFFF2857B) : const Color(0xFFC62828),
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
    );

    final text = base.textTheme
        .apply(bodyColor: n.text, displayColor: n.text, fontFamily: fontFamily)
        .copyWith(
          titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: n.text),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: n.text),
          labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        );

    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 14);
    const buttonText = TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 15);
    OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius - 2),
          borderSide: BorderSide(color: c, width: w),
        );
    // The bar is the accent colour in light mode and a quiet surface in dark mode.
    final barBg = dark ? n.surface : primary;
    final barFg = dark ? n.text : Colors.white;

    return base.copyWith(
      textTheme: text,
      primaryColor: primary,
      scaffoldBackgroundColor: n.background,
      canvasColor: n.background,
      dividerColor: n.border,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: barBg,
        foregroundColor: barFg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: dark ? 0 : 2,
        shadowColor: Colors.black26,
        centerTitle: true,
        iconTheme: IconThemeData(color: barFg),
        actionsIconTheme: IconThemeData(color: barFg),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: barFg,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: barFg,
        unselectedLabelColor: barFg.withValues(alpha: 0.7),
        indicatorColor: dark ? primary : Colors.white,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w500),
      ),
      cardTheme: CardThemeData(
        color: n.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: n.border),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          elevation: 0,
          padding: buttonPadding,
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          padding: buttonPadding,
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: n.border, width: 1.2),
          padding: buttonPadding,
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(shape: shape),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusLarge - 2)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: n.surfaceAlt,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: field(Colors.transparent),
        enabledBorder: field(Colors.transparent),
        focusedBorder: field(primary, 1.6),
        errorBorder: field(scheme.error),
        focusedErrorBorder: field(scheme.error, 1.6),
        labelStyle: TextStyle(fontFamily: fontFamily, color: n.textMuted),
        hintStyle: TextStyle(fontFamily: fontFamily, color: n.textMuted),
        prefixIconColor: n.textMuted,
        suffixIconColor: n.textMuted,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: n.surfaceAlt,
        selectedColor: p.primarySoft,
        side: BorderSide(color: n.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: TextStyle(fontFamily: fontFamily, color: n.text, fontWeight: FontWeight.w500),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: n.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusLarge)),
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 18, fontWeight: FontWeight.w700, color: n.text),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: n.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusLarge + 4)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: n.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: n.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? n.surfaceAlt : const Color(0xFF23292F),
        contentTextStyle: const TextStyle(fontFamily: fontFamily, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 2)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: n.textMuted,
        textColor: n.text,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius - 2)),
      ),
      dividerTheme: DividerThemeData(color: n.border, thickness: 1, space: 1),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onPrimary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? primary : null,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: n.surface,
        indicatorColor: p.primarySoft,
        surfaceTintColor: Colors.transparent,
      ),
      drawerTheme: DrawerThemeData(backgroundColor: n.surface, surfaceTintColor: Colors.transparent),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? n.surfaceAlt : const Color(0xFF23292F),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(fontFamily: fontFamily, color: Colors.white, fontSize: 12),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
