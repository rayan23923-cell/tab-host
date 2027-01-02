// Windows notifications (toasts). flutter_local_notifications 17 has no Windows side, so
// `NotificationService` routes through here there. The web stub does nothing.
export 'windows_toast_io.dart' if (dart.library.js_interop) 'windows_toast_web.dart';
