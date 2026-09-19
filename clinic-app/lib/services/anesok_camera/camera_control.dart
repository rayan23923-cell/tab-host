import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'camera_defaults.dart';
import 'wire.dart';

class CameraTimeout implements Exception {
  const CameraTimeout(this.what);
  final String what;
  @override
  String toString() => 'Camera did not answer ($what)';
}

class LedState {
  const LedState({required this.on, required this.level});
  final bool on;

  /// 0-100.
  final int level;

  @override
  bool operator ==(Object other) => other is LedState && other.on == on && other.level == level;
  @override
  int get hashCode => Object.hash(on, level);
  @override
  String toString() => 'LedState(on: $on, level: $level)';
}

class DeviceInfo {
  const DeviceInfo({this.model, this.ssid, this.mac, this.firmware});
  final String? model;
  final String? ssid;
  final String? mac;
  final String? firmware;

  /// Best-effort parse of the 140-byte reply to command 0x01. The layout is only partly known:
  /// model/SSID/firmware are text fields found by pattern, the MAC by its fixed offset (0x7D).
  static DeviceInfo parse(Uint8List reply) {
    final text = String.fromCharCodes(reply.map((b) => b >= 0x20 && b < 0x7F ? b : 0x20));
    String? match(RegExp re) => re.firstMatch(text)?.group(0);
    String? mac;
    if (reply.length >= 0x83) {
      mac = reply.sublist(0x7D, 0x83).map((b) => b.toRadixString(16).padLeft(2, '0')).join(':');
    }
    return DeviceInfo(
      model: match(RegExp(r'[A-Z]{2}\d{3}-[A-Z]+-\d+')),
      ssid: match(RegExp(r'ANESOK-[A-Za-z0-9-]+')),
      firmware: match(RegExp(r'V\d+(?=\D)')),
      mac: mac,
    );
  }
}

/// Request/response commands on the camera's general port (UDP 10005): light, device info.
/// Every call uses its own short-lived socket, so it never disturbs a running [CameraClient].
class CameraControl {
  CameraControl({
    this.cameraIp = CameraDefaults.cameraIp,
    this.port = CameraDefaults.generalCommandPort,
    this.timeout = const Duration(milliseconds: 700),
    this.attempts = 3,
  });

  final String cameraIp;
  final int port;
  final Duration timeout;
  final int attempts;
  int _counter = 0;

  Future<Uint8List> _transact(Uint8List Function(int counter) build, String what) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final counter = _counter++ & 0xFFFF;
    final packet = build(counter);
    final reply = Completer<Uint8List>();
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? dg;
      while ((dg = socket.receive()) != null) {
        final r = CommandPacket.parseReply(dg!.data);
        if (r != null && r.counter == counter && !reply.isCompleted) reply.complete(dg.data);
      }
    });
    try {
      for (var i = 0; i < attempts; i++) {
        try {
          socket.send(packet, InternetAddress(cameraIp), port);
        } on SocketException {
          // Network is down for a moment; the next attempt may work.
        }
        try {
          return await reply.future.timeout(timeout);
        } on TimeoutException {
          // resend
        }
      }
      throw CameraTimeout(what);
    } finally {
      socket.close();
    }
  }

  Future<LedState> readLed({int channel = 1}) async {
    final r = await _transact((c) => CommandPacket.buildLedGet(counter: c, channel: channel), 'read light');
    if (r.length < CommandPacket.headerLength + 3) throw const CameraTimeout('read light: short reply');
    return LedState(on: r[13] != 0, level: r[14]);
  }

  /// Sets the light and reads it back; throws if the camera reports something different, so the UI
  /// never claims a change that did not happen.
  Future<LedState> setLed({int channel = 1, required bool on, required int level}) async {
    await _transact((c) => CommandPacket.buildLedSet(counter: c, channel: channel, on: on, level: level), 'set light');
    final now = await readLed(channel: channel);
    if (now.on != on || (on && now.level != level.clamp(0, 100))) {
      throw StateError('Camera reports $now after asking for on=$on level=$level');
    }
    return now;
  }

  /// Tells the camera which TCP port on this device to push notifications/files to (command 0x0F,
  /// which the vendor app sends at every start-up). The camera acknowledges it.
  Future<void> registerNotifyPort(int tcpPort) => _transact(
        (c) => CommandPacket.build(0x0F, counter: c, payload: [tcpPort & 0xFF, (tcpPort >> 8) & 0xFF, 0, 0]),
        'register notify port',
      );

  Future<DeviceInfo> readDeviceInfo() async {
    final r = await _transact((c) => CommandPacket.build(CommandPacket.deviceInfo, counter: c), 'device info');
    return DeviceInfo.parse(r);
  }
}
