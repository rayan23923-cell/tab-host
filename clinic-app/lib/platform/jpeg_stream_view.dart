/// Shows a live stream of JPEG pictures as fast as the platform allows.
///
/// In the browser the pictures go straight into an HTML `<img>`, which the browser decodes off the
/// page's main thread; decoding them through the app's own renderer (one thread in a browser) could
/// not keep up and made the server's camera stream stutter and lag. Elsewhere it is [LiveFrameView].
library;

export 'jpeg_stream_view_io.dart' if (dart.library.js_interop) 'jpeg_stream_view_web.dart';
