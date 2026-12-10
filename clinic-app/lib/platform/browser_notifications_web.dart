import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// The Notifications API only exists in a secure context: the server's HTTPS address
/// (https://azo-clinic.local:8443 or the DuckDNS name) or localhost — not http://<LAN IP>.
/// Without it the app falls back to its in-app banner.
bool get browserNotificationsSupported =>
    globalContext.has('Notification') && web.window.isSecureContext;

String get browserNotificationPermission =>
    browserNotificationsSupported ? web.Notification.permission : 'unsupported';

Future<String> requestBrowserNotificationPermission() async {
  if (!browserNotificationsSupported) return 'unsupported';
  try {
    final result = await web.Notification.requestPermission().toDart;
    return result.toDart;
  } catch (_) {
    return web.Notification.permission;
  }
}

bool _armed = false;

/// Firefox and Safari only show the permission prompt from a click, so the first tap anywhere in
/// the page asks (once) — and that same tap also unlocks speech for patient calls.
void armBrowserNotificationPermissionOnFirstTap() {
  if (_armed || !browserNotificationsSupported) return;
  if (web.Notification.permission != 'default') return;
  _armed = true;
  late final JSFunction listener;
  listener = ((web.Event _) {
    web.document.removeEventListener('pointerdown', listener);
    requestBrowserNotificationPermission();
  }).toJS;
  web.document.addEventListener('pointerdown', listener);
}

bool get browserPageFocused => web.document.visibilityState == 'visible' && web.document.hasFocus();

final Map<String, web.Notification> _open = {};

/// Shows a system notification; false when the browser can't (no permission / not a secure page).
bool showBrowserNotification({required String title, required String body, String? tag, void Function()? onClick}) {
  if (!browserNotificationsSupported || web.Notification.permission != 'granted') return false;
  try {
    final options = web.NotificationOptions(body: body, icon: 'icons/Icon-192.png', lang: 'ar', dir: 'auto');
    if (tag != null) options.tag = tag;
    final n = web.Notification(title, options);
    if (tag != null) _open[tag] = n;
    n.onclick = ((web.Event _) {
      web.window.focus();
      n.close();
      onClick?.call();
    }).toJS;
    n.onclose = ((web.Event _) {
      if (tag != null && identical(_open[tag], n)) _open.remove(tag);
    }).toJS;
    return true;
  } catch (_) {
    return false;
  }
}

void closeBrowserNotification(String tag) {
  _open.remove(tag)?.close();
}
