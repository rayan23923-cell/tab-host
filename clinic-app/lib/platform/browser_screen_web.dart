import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Asks the browser to show the page in full screen. Must run while the button press that asked
/// for it is still being handled, or the browser refuses. iPhone Safari has no full screen for
/// pages and answers false.
Future<bool> enterBrowserFullscreen() async {
  try {
    final doc = web.document;
    if (doc.fullscreenElement != null) return true;
    final root = doc.documentElement;
    if (root == null || !doc.fullscreenEnabled) return false;
    await root.requestFullscreen().toDart;
    return true;
  } catch (_) {
    return false;
  }
}

/// Leaves the browser's full screen if the page is in it.
Future<void> exitBrowserFullscreen() async {
  try {
    if (web.document.fullscreenElement != null) await web.document.exitFullscreen().toDart;
  } catch (_) {
    // already out
  }
}

/// Locks the screen to landscape (or portrait). Chrome on Android allows it only in full screen
/// or in an installed web app; Safari and desktop browsers refuse, and this returns false.
Future<bool> lockBrowserOrientation({required bool landscape}) async {
  try {
    await web.window.screen.orientation.lock(landscape ? 'landscape' : 'portrait').toDart;
    return true;
  } catch (_) {
    return false;
  }
}

/// Lets the screen turn with the device again.
void unlockBrowserOrientation() {
  try {
    web.window.screen.orientation.unlock();
  } catch (_) {
    // nothing locked
  }
}
