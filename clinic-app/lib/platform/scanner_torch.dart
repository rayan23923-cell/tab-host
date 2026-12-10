// Flashlight (torch) for the camera scanner in the browser version. mobile_scanner has no torch
// on the web, so the web file switches it on the camera's own video track, where the browser
// supports it (Chrome / Edge / Samsung Internet on Android). The io stub reports no support:
// on Android/iOS the app uses MobileScannerController.toggleTorch() instead.
export 'scanner_torch_io.dart' if (dart.library.js_interop) 'scanner_torch_web.dart';
