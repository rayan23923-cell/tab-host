import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../protocol/camera_control.dart';
import '../protocol/camera_events.dart';

/// Shows everything the camera sends besides video, so an unknown signal can be identified.
/// Use it to find out what the physical button on the camera sends: open this screen, press the
/// button a few times and look at the lines that appear (heartbeats are only listed when their
/// content changes). Every line is also printed to logcat with the `CAMEVENT` prefix.
class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key, required this.otherPackets, required this.heartbeats});

  /// Non-video datagrams received by the live-view socket.
  final Stream<Uint8List> otherPackets;

  /// Datagrams on the heartbeat port (owned by the live screen's button watcher).
  final Stream<Datagram> heartbeats;

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  final _monitor = CameraEventMonitor(bindHeartbeatSocket: false);
  final _lines = <CameraEvent>[];
  StreamSubscription<CameraEvent>? _sub;
  StreamSubscription<Uint8List>? _otherSub;
  StreamSubscription<Datagram>? _hbSub;
  String _status = 'Starting…';

  @override
  void initState() {
    super.initState();
    _sub = _monitor.events.listen((e) {
      debugPrint('CAMEVENT $e');
      if (!mounted) return;
      setState(() {
        _lines.add(e);
        if (_lines.length > 500) _lines.removeAt(0);
      });
    });
    _otherSub = widget.otherPackets.listen(_monitor.addDatagram);
    _hbSub = widget.heartbeats.listen(_monitor.handleDatagram);
    unawaited(_begin());
  }

  Future<void> _begin() async {
    await _monitor.start();
    try {
      // Same registration the vendor app sends at start-up; lets the camera dial back on TCP 6789.
      await CameraControl().registerNotifyPort(6789);
      if (mounted) setState(() => _status = 'Listening. Press the button on the camera now.');
    } on CameraTimeout {
      if (mounted) setState(() => _status = 'Listening (camera did not confirm notify registration).');
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_otherSub?.cancel());
    unawaited(_hbSub?.cancel());
    unawaited(_monitor.dispose());
    super.dispose();
  }

  Color _color(CameraEventKind k) => switch (k) {
        CameraEventKind.heartbeatChange => Colors.orangeAccent,
        CameraEventKind.datagram => Colors.amberAccent,
        CameraEventKind.tcpConnected || CameraEventKind.tcpData => Colors.cyanAccent,
        CameraEventKind.tcpClosed => Colors.grey,
        CameraEventKind.note => Colors.greenAccent,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Camera events'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () => Clipboard.setData(ClipboardData(text: _lines.join('\n'))),
          ),
          IconButton(tooltip: 'Clear', icon: const Icon(Icons.delete_sweep), onPressed: () => setState(_lines.clear)),
        ],
      ),
      body: Column(
        children: [
          Padding(padding: const EdgeInsets.all(12), child: Text(_status)),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _lines.length,
              itemBuilder: (_, i) => Text(
                '${_lines[i]}',
                style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: _color(_lines[i].kind)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
