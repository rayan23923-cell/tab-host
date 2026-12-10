// System notifications in the browser version (the Notifications API). The app itself uses
// flutter_local_notifications, which has no web implementation, so on the web
// `NotificationService` routes through here instead. The io stub does nothing.
export 'browser_notifications_io.dart' if (dart.library.js_interop) 'browser_notifications_web.dart';
