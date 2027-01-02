import 'package:flutter/foundation.dart';
import 'package:local_notifier/local_notifier.dart';

Future<void>? _setup;
final Map<int, LocalNotification> _shown = {};

/// Shows a Windows toast, also while the window is hidden in the tray. False when Windows refused it.
Future<bool> showWindowsToast({required int id, required String title, required String body, void Function()? onClick}) async {
  try {
    await (_setup ??= localNotifier.setup(appName: 'Azo Clinic'));
    await closeWindowsToast(id);
    final toast = LocalNotification(identifier: 'azo-$id', title: title, body: body);
    toast.onClick = onClick;
    _shown[id] = toast;
    // Toasts that were never cancelled explicitly: keep only the newest ones tracked.
    if (_shown.length > 50) await closeWindowsToast(_shown.keys.first);
    await toast.show();
    return true;
  } catch (e) {
    _setup = null;
    debugPrint('Windows toast failed: $e');
    return false;
  }
}

Future<void> closeWindowsToast(int id) async {
  final toast = _shown.remove(id);
  if (toast == null) return;
  try {
    await toast.destroy();
  } catch (e) {
    debugPrint('Windows toast close failed: $e');
  }
}
