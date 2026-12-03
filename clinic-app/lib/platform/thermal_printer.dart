// The thermal-printer plugin's main library pulls in its Windows backend (package:win32, i.e.
// dart:ffi), which can't compile for the browser. The web build gets a stub that finds no
// printers, so the printer screens still open and simply show nothing to connect to.
export 'thermal_printer_io.dart' if (dart.library.js_interop) 'thermal_printer_web.dart';
