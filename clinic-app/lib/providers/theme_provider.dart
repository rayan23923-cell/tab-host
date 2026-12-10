import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

/// Appearance = two choices: [mode] (light, dark or follow the device) and [accent] colour.
///
/// Older versions had one list of six mixed options (light, dark, emerald, amethyst, sumerian,
/// system). That choice is carried over once into the new pair, so nobody's app changes look
/// unexpectedly after the update.
class ThemeProvider with ChangeNotifier, WidgetsBindingObserver {
  static const _modeKey = 'appearance_mode';
  static const _accentKey = 'appearance_accent';
  static const _legacyKey = 'app_theme_mode';

  ThemeMode _mode = ThemeMode.light;
  AppAccent _accent = AppAccent.blue;

  ThemeMode get mode => _mode;
  AppAccent get accent => _accent;

  ThemeProvider() {
    _syncPalette();
    _load();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangePlatformBrightness() {
    if (_mode == ThemeMode.system) {
      _syncPalette();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedMode = prefs.getInt(_modeKey);
    final savedAccent = prefs.getInt(_accentKey);
    if (savedMode != null && savedAccent != null) {
      _mode = ThemeMode.values[savedMode.clamp(0, ThemeMode.values.length - 1)];
      _accent = AppAccent.values[savedAccent.clamp(0, AppAccent.values.length - 1)];
    } else {
      // Old single list: 0 light, 1 dark, 2 emerald, 3 amethyst, 4 sumerian, 5 system.
      switch (prefs.getInt(_legacyKey)) {
        case 1:
          _mode = ThemeMode.dark;
        case 2:
        case 4:
          _accent = AppAccent.teal;
        case 3:
          _accent = AppAccent.violet;
        case 5:
          _mode = ThemeMode.system;
      }
      await prefs.setInt(_modeKey, _mode.index);
      await prefs.setInt(_accentKey, _accent.index);
    }
    _syncPalette();
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    _syncPalette();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_modeKey, mode.index);
  }

  Future<void> setAccent(AppAccent accent) async {
    if (accent == _accent) return;
    _accent = accent;
    _syncPalette();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_accentKey, accent.index);
  }

  ThemeData get lightTheme => AppTheme.build(_accent, Brightness.light);
  ThemeData get darkTheme => AppTheme.build(_accent, Brightness.dark);

  /// Whether the app is showing its dark theme right now (chosen, or following the device).
  bool get isDarkMode => switch (_mode) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system =>
          SchedulerBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
      };

  ThemeData get currentTheme => isDarkMode ? darkTheme : lightTheme;

  void _syncPalette() {
    AppTheme.palette = AppTheme.paletteFor(_accent, isDarkMode ? Brightness.dark : Brightness.light);
  }
}
