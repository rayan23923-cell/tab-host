import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:flutter/services.dart';

/// What actually happened after asking to join/leave a Wi-Fi network. The two platforms cannot
/// promise the same thing (see [WifiSwitchService]'s doc comment), so callers should show
/// different guidance depending on which one they get back rather than treating both as success.
enum WifiSwitchOutcome {
  /// iOS only: the device is now actually on (or off) that network.
  applied,

  /// Android only: the system's quick Wi-Fi panel was opened; the user still has to tap the
  /// network themselves.
  openedPanel,

  /// The platform call itself failed (see the thrown exception's message for why).
  failed,
}

/// Switches to the ANESOK camera's own Wi-Fi and back, without sending the doctor to the full
/// system Settings app.
///
/// The two platforms are genuinely not equally capable here, not by an oversight in this app:
/// - **iOS** exposes `NEHotspotConfiguration`, which lets an app join or drop a *specific* Wi-Fi
///   network by SSID with at most one system confirmation, no Settings app involved. That is a
///   real, silent switch (see AppDelegate.swift).
/// - **Android** has not allowed a regular (non device-owner) app to do the equivalent since
///   Android 10 — this was a deliberate Google privacy change, not something a clinic app can
///   route around. The best still available is opening the system's own quick Wi-Fi panel (a
///   bottom-sheet, not the full Settings screen) so the user taps the network without leaving this
///   app's task (see MainActivity.kt).
///
/// [leaveOpenNetwork] never touches the clinic Wi-Fi's password — on iOS it only removes *this
/// app's own* configuration for the camera's SSID, which lets iOS fall back to whatever network it
/// already trusted before; on Android it is the same quick panel as joining.
class WifiSwitchService {
  static const MethodChannel _channel = MethodChannel('com.example.mikrotik_manager/wifi');

  Future<WifiSwitchOutcome> joinOpenNetwork(String ssid) async {
    try {
      final r = await _channel.invokeMethod<String>('joinOpenNetwork', {'ssid': ssid});
      return _outcomeOf(r);
    } on PlatformException {
      return WifiSwitchOutcome.failed;
    }
  }

  Future<WifiSwitchOutcome> leaveOpenNetwork(String ssid) async {
    try {
      final r = await _channel.invokeMethod<String>('leaveNetwork', {'ssid': ssid});
      return _outcomeOf(r);
    } on PlatformException {
      return WifiSwitchOutcome.failed;
    }
  }

  WifiSwitchOutcome _outcomeOf(String? raw) {
    switch (raw) {
      case 'joined':
      case 'left':
        return WifiSwitchOutcome.applied;
      case 'opened_panel':
        return WifiSwitchOutcome.openedPanel;
      default:
        return WifiSwitchOutcome.failed;
    }
  }

  /// Whether [joinOpenNetwork]/[leaveOpenNetwork] can silently apply the change on this platform
  /// (iOS) or only open a picker for the user to finish (Android) — lets the UI phrase its
  /// confirmation/snackbar text correctly before even making the call.
  bool get switchesSilently => Platform.isIOS;
}

/// Keeps the app's traffic to the camera on the camera's own Wi-Fi.
///
/// The ANESOK Wi-Fi has no internet, so Android leaves mobile data (or another network) as the
/// default and the camera's start command goes out there: the live view then waits forever even
/// though the phone shows it is on the camera's Wi-Fi. [use] binds the app to the Wi-Fi network that
/// holds the camera's subnet (Android only; elsewhere it does nothing) and [release] undoes it, so the
/// rest of the app is back on the normal network as soon as the live view closes.
class CameraNetworkBinder {
  static const MethodChannel _channel = MethodChannel('com.example.mikrotik_manager/wifi');

  /// True when the app was just moved onto the camera's Wi-Fi, so sockets made before must be made
  /// again to use it. False when nothing changed (already bound, no such Wi-Fi yet, or not Android).
  Future<bool> use(String cameraIp) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<String>('bindCameraNetwork', {'cameraIp': cameraIp}) == 'bound';
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> release() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<String>('unbindCameraNetwork');
    } on PlatformException {
      // Nothing was bound.
    } on MissingPluginException {
      // Not on a device.
    }
  }
}
