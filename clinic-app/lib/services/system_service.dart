import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class SystemService {
  static const MethodChannel _channel = MethodChannel('com.example.mikrotik_manager/system');

  Future<void> openKeyboardSettings() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('openInputSettings');
      } catch (e) {
        // Fallback or log
        // print("Error opening settings: $e");
      }
    } else if (Platform.isIOS) {
      // Apple gives no deep link straight to Settings > General > Keyboard — `app-settings:` is
      // the one officially documented scheme, and it only opens this app's own Settings page.
      // The keyboard help dialog spells out the rest of the manual path from there.
      final uri = Uri.parse('app-settings:');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } else if (Platform.isWindows) {
      // Try specific keyboard settings first, then region
      final Uri keyboardUrl = Uri.parse('ms-settings:keyboard');
      if (await canLaunchUrl(keyboardUrl)) {
        await launchUrl(keyboardUrl);
      } else {
         final Uri regionUrl = Uri.parse('ms-settings:regionlanguage');
         if (await canLaunchUrl(regionUrl)) {
           await launchUrl(regionUrl);
         }
      }
    }
  }

  Future<void> openInputMethodPicker() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('openInputMethodPicker');
      } catch (e) {
        // print("Error opening picker: $e");
      }
    }
    // Windows doesn't have a direct "picker" usually invoked this way, relies on taskbar
  }

  Future<bool> isAppInstalled(String packageName) async {
    if (Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod('isAppInstalled', {'packageName': packageName});
        return result == true;
      } catch (e) {
        return false;
      }
    }
    return false;
  }

  Future<void> openPlayStore(String packageName) async {
    final uri = Uri.parse("market://details?id=$packageName");
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      final webUri = Uri.parse("https://play.google.com/store/apps/details?id=$packageName");
      if (await canLaunchUrl(webUri)) {
        await launchUrl(webUri);
      }
    }
  }

  /// Opens the App Store search results for [term] — used instead of a specific app id because,
  /// unlike Gboard on Android, there is no single well-known handwriting keyboard for iOS worth
  /// hardcoding: Apple's own Scribble needs an iPad and an Apple Pencil (does not exist on
  /// iPhone), and Gboard's handwriting mode has never shipped on iOS at all, so whoever needs this
  /// has to compare the third-party keyboard apps themselves.
  Future<void> searchAppStore(String term) async {
    final uri = Uri.parse('https://apps.apple.com/search?term=${Uri.encodeComponent(term)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}
