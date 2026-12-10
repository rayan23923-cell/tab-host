/// Not a browser: system notifications go through flutter_local_notifications instead.
bool get browserNotificationsSupported => false;

/// 'granted', 'denied', 'default', or 'unsupported'.
String get browserNotificationPermission => 'unsupported';

Future<String> requestBrowserNotificationPermission() async => 'unsupported';

void armBrowserNotificationPermissionOnFirstTap() {}

bool get browserPageFocused => true;

bool showBrowserNotification({required String title, required String body, String? tag, void Function()? onClick}) => false;

void closeBrowserNotification(String tag) {}
