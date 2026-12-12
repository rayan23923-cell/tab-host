// Full screen and screen orientation in the browser version. The dental chart's full-screen
// page asks the browser for real full screen and a landscape lock (Chrome / Edge / Samsung
// Internet on Android). Where the browser refuses the lock (iPhone Safari, desktop browsers),
// the chart turns itself instead. The io stub does nothing: Android/iOS use SystemChrome.
export 'browser_screen_io.dart' if (dart.library.js_interop) 'browser_screen_web.dart';
