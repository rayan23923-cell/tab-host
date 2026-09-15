import 'package:flutter/material.dart';

/// Lets a descendant far from [MainShell] (the dashboard's own hamburger button, in particular)
/// open the Settings side panel it owns, without needing a direct reference to the
/// `GlobalKey<SidePushMenuState>` that lives in `_MainShellState`.
class ShellMenuScope extends InheritedWidget {
  final VoidCallback openSettings;

  const ShellMenuScope({super.key, required this.openSettings, required super.child});

  /// Returns null when there's no enclosing [MainShell] — e.g. Settings reached by a direct
  /// `Navigator.pushNamed('/settings')` rather than through the shell's side panel.
  static VoidCallback? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellMenuScope>()?.openSettings;
  }

  @override
  bool updateShouldNotify(ShellMenuScope oldWidget) => openSettings != oldWidget.openSettings;
}
