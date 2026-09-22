import Flutter
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    let controller = window?.rootViewController as! FlutterViewController
    let channel = FlutterMethodChannel(name: "com.example.mikrotik_manager/wifi", binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "joinOpenNetwork":
        guard let args = call.arguments as? [String: Any], let ssid = args["ssid"] as? String else {
          result(FlutterError(code: "INVALID_ARGS", message: "ssid is required", details: nil))
          return
        }
        AppDelegate.joinOpenNetwork(ssid: ssid, result: result)
      case "leaveNetwork":
        guard let args = call.arguments as? [String: Any], let ssid = args["ssid"] as? String else {
          result(FlutterError(code: "INVALID_ARGS", message: "ssid is required", details: nil))
          return
        }
        AppDelegate.leaveNetwork(ssid: ssid, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Joins an open (no password) Wi-Fi network by SSID, e.g. the ANESOK camera's own hotspot.
  /// `joinOnce: true` means iOS does not remember it as a normal Wi-Fi network the user would see
  /// and reconnect to later on their own — this app owns that connection and is expected to call
  /// `leaveNetwork` when done, which is exactly the camera-session lifecycle this is built for.
  private static func joinOpenNetwork(ssid: String, result: @escaping FlutterResult) {
    let config = NEHotspotConfiguration(ssidPrefix: ssid)
    config.joinOnce = true
    NEHotspotConfigurationManager.shared.apply(config) { error in
      if let error = error as NSError? {
        // "already associated" is not a failure — we're already on that network.
        if error.domain == NEHotspotConfigurationErrorDomain,
           error.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
          result("joined")
        } else {
          result(FlutterError(code: "JOIN_FAILED", message: error.localizedDescription, details: nil))
        }
      } else {
        result("joined")
      }
    }
  }

  /// Removes this app's configuration for whichever real SSID matched the [ssidPrefix] it was
  /// joined with (`removeConfiguration(forSSID:)` needs the exact name, but we only ever knew a
  /// prefix — every camera unit has its own suffix, e.g. "ANESOK-401-12e5") — so iOS falls back to
  /// whatever network it already trusted before (the clinic Wi-Fi). This app never sees that
  /// network's password; it only ever un-configures its own camera entry.
  private static func leaveNetwork(ssid ssidPrefix: String, result: @escaping FlutterResult) {
    NEHotspotConfigurationManager.shared.getConfiguredSSIDs { ssids in
      for ssid in ssids where ssid.hasPrefix(ssidPrefix) {
        NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
      }
      result("left")
    }
  }
}
