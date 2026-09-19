import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../protocol/camera_control.dart';
import 'events_screen.dart';

/// Camera settings: device information (read from the camera), the light, and diagnostics.
///
/// Changing the camera's Wi-Fi name / password is intentionally NOT offered: no such command exists
/// in the camera's protocol as far as it has been decoded (the vendor app for this model does not
/// have it either), and guessing a write could leave the camera unreachable.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.control, required this.otherPackets, required this.heartbeats});

  final CameraControl control;
  final Stream<Uint8List> otherPackets;
  final Stream<Datagram> heartbeats;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  DeviceInfo? _info;
  String? _infoError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final info = await widget.control.readDeviceInfo();
      if (mounted) setState(() => _info = info);
    } on CameraTimeout catch (e) {
      if (mounted) setState(() => _infoError = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(title: const Text('Camera settings')),
      body: ListView(
        children: [
          const _Header('Device'),
          if (info == null)
            ListTile(
              leading: _infoError == null ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.error_outline),
              title: Text(_infoError ?? 'Reading device information…'),
              trailing: _infoError == null ? null : TextButton(onPressed: () { setState(() => _infoError = null); unawaited(_load()); }, child: const Text('Retry')),
            )
          else ...[
            _Row('Model', info.model),
            _Row('Firmware', info.firmware),
            _Row('Wi-Fi name (SSID)', info.ssid),
            _Row('MAC address', info.mac),
          ],
          const _Header('Wi-Fi'),
          const ListTile(
            enabled: false,
            leading: Icon(Icons.wifi_password),
            title: Text('Change Wi-Fi name and password'),
            subtitle: Text('Not available: this camera model exposes no such command that could be found, and a wrong write could make the camera unreachable.'),
          ),
          const _Header('Diagnostics'),
          ListTile(
            leading: const Icon(Icons.radar),
            title: const Text('Camera events'),
            subtitle: const Text('See what the camera sends, e.g. when its button is pressed'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EventsScreen(otherPackets: widget.otherPackets, heartbeats: widget.heartbeats))),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) => ListTile(dense: true, title: Text(label), trailing: Text(value ?? '—'));
}
