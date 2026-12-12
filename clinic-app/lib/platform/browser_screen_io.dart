/// Asks the browser to show the page in full screen. Not a browser here.
Future<bool> enterBrowserFullscreen() async => false;

/// Leaves the browser's full screen if the page is in it.
Future<void> exitBrowserFullscreen() async {}

/// Locks the screen to landscape (or portrait). Returns whether the browser did it.
Future<bool> lockBrowserOrientation({required bool landscape}) async => false;

/// Lets the screen turn with the device again.
void unlockBrowserOrientation() {}
