import 'platform_io.dart' if (dart.library.js_interop) 'platform_web.dart' as impl;

/// Stand-in for dart:io's `Platform` that is safe to call in the browser.
///
/// In a web build dart:io still compiles, but every `Platform.isAndroid`-style getter throws the
/// moment it runs, which broke whole screens. Files that only need "which OS am I on" import
/// `dart:io` with `hide Platform` plus this file, so their call sites stay unchanged: on the web
/// every `is...` check is simply false.
class Platform {
  Platform._();

  static bool get isAndroid => impl.isAndroid;
  static bool get isIOS => impl.isIOS;
  static bool get isWindows => impl.isWindows;
  static bool get isMacOS => impl.isMacOS;
  static bool get isLinux => impl.isLinux;
  static String get operatingSystem => impl.operatingSystem;
  static String get resolvedExecutable => impl.resolvedExecutable;
}
