// tflite_flutter is pure dart:ffi and can't compile for the browser. The web build gets a stub
// whose model never loads, which DentalAiService already treats as "use mock mode".
export 'tflite_io.dart' if (dart.library.js_interop) 'tflite_web.dart';
