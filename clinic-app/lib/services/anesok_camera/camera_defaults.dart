/// Addresses of the ANESOK-401 WiFi dental camera (it hosts its own network, "ANESOK-401-xxxx").
/// Everything here was confirmed on hardware; see the protocol notes in the ANESOK camera project
/// (`docs/PROTOCOL.md`) for how each value was established.
class CameraDefaults {
  static const cameraIp = '192.168.1.1';

  /// UDP command ports on the camera: 10005 general (device info, light), 10006 stream control and
  /// the source port of video datagrams.
  static const generalCommandPort = 10005;
  static const videoCommandPort = 10006;

  /// Common prefix of every unit's SSID — the suffix (e.g. "-12e5") is per physical camera, derived
  /// from its own MAC/serial, so this is the only part safe to hardcode. Used to join the camera's
  /// network without knowing which exact unit a given clinic has (see WifiSwitchService).
  static const ssidPrefix = 'ANESOK-401';
}
