import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../protocol/hex.dart';
import '../protocol/jpeg_assembler.dart';
import '../protocol/known_packets.dart';
import '../protocol/probe_session.dart';
import '../protocol/rx_recorder.dart';
import '../protocol/script_runner.dart';

/// Protocol lab: runs a [ProbeSession] against the camera and shows/logs everything that comes
/// back. Every event is also printed with the `ANESOKPROBE` prefix so it can be read from a PC
/// with `adb logcat -s flutter`.
class LabScreen extends StatefulWidget {
  const LabScreen({super.key});

  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  static const _maxLogLines = 600;

  /// Debug aid: if this file exists it is run automatically right after Start. Push it with
  /// `adb shell "run-as com.clinic.anesok_cam sh -c 'cat > files/script.txt'" < script.txt`
  /// (debug builds only; the shell user cannot write into the app's external files dir).
  static const _scriptPath = '/data/user/0/com.clinic.anesok_cam/files/script.txt';

  final _ip = TextEditingController(text: CameraDefaults.cameraIp);
  final _hex = TextEditingController(text: '23 36 00 00 00 00 36 99');
  final _extra = TextEditingController();
  final _fromPort = TextEditingController(text: '${CameraDefaults.udpPortA}');
  final _toPort = TextEditingController(text: '${CameraDefaults.udpPortA}');
  final _log = <ProbeEvent>[];
  final _scroll = ScrollController();
  final _jpeg = JpegAssembler();

  RxRecorder? _rec;
  ProbeSession? _session;
  StreamSubscription<ProbeEvent>? _sub;
  Uint8List? _frame;
  int _frames = 0;
  int _rxBytes = 0;

  bool get _running => _session?.running ?? false;

  @override
  void dispose() {
    unawaited(_stop());
    _ip.dispose();
    _hex.dispose();
    _extra.dispose();
    _fromPort.dispose();
    _toPort.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// rx packets seen per local port, so a 1000 pkt/s video stream is logged as a sample
  /// (first few, then every 250th) instead of drowning the UI and logcat.
  final _rxSeen = <int, int>{};

  bool _shouldLog(ProbeEvent e) {
    if (e.kind != ProbeEventKind.rx || e.localPort == null) return true;
    final n = _rxSeen.update(e.localPort!, (v) => v + 1, ifAbsent: () => 1);
    return n <= 5 || n % 250 == 0;
  }

  void _onEvent(ProbeEvent e) {
    _rec?.add(e);
    if (e.kind == ProbeEventKind.rx && e.data != null) {
      _rxBytes += e.data!.length;
      for (final f in _jpeg.feed(e.data!)) {
        _frame = f;
        _frames++;
      }
    }
    if (!_shouldLog(e)) {
      if (mounted) setState(() {});
      return;
    }
    debugPrint('ANESOKPROBE $e');
    if (e.kind == ProbeEventKind.rx && e.data != null) {
      _rxBytes += e.data!.length;
      for (final f in _jpeg.feed(e.data!)) {
        _frame = f;
        _frames++;
      }
    }
    if (!mounted) return;
    setState(() {
      _log.add(e);
      if (_log.length > _maxLogLines) _log.removeRange(0, _log.length - _maxLogLines);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _start() async {
    await _stop();
    final extra = _extra.text
        .split(RegExp(r'[,\s]+'))
        .map(int.tryParse)
        .whereType<int>()
        .where((p) => p > 0 && p < 65536);
    final session = ProbeSession(ProbeConfig(
      cameraIp: _ip.text.trim(),
      udpListenPorts: [...CameraDefaults.udpListenPorts, ...extra],
    ));
    // Debug builds only: readable with `adb exec-out run-as com.clinic.anesok_cam cat cache/rx_capture.bin`.
    final recFile = File('${Directory.systemTemp.path}/rx_capture.bin');
    debugPrint('ANESOKPROBE recording raw rx packets to ${recFile.path}');
    _rec = RxRecorder(recFile);
    _sub = session.events.listen(_onEvent);
    setState(() {
      _session = session;
      _rxBytes = 0;
      _frames = 0;
      _frame = null;
      _rxSeen.clear();
    });
    await session.start();
    if (mounted) setState(() {});
    await _runScriptIfPresent(session);
  }

  Future<void> _runScriptIfPresent(ProbeSession session) async {
    final f = File(_scriptPath);
    try {
      if (!f.existsSync()) {
        session.note('script: none at $_scriptPath');
        return;
      }
      final steps = parseScript(await f.readAsString());
      session.note('script: running ${steps.length} steps from $_scriptPath');
      await runScript(steps, session);
      session.note('script: done');
    } on FormatException catch (e) {
      session.note('script error: ${e.message}');
    } on FileSystemException catch (e) {
      session.note('script unreadable: ${e.message}');
    }
  }

  Future<void> _stop() async {
    await _sub?.cancel();
    _sub = null;
    final s = _session;
    _session = null;
    await s?.dispose();
    await _rec?.close();
    _rec = null;
    if (mounted) setState(() {});
  }

  void _sendCustom({required bool tcp}) {
    final s = _session;
    if (s == null) return;
    try {
      final bytes = parseHex(_hex.text);
      final to = int.parse(_toPort.text.trim());
      if (tcp) {
        unawaited(s.sendTcp(to, bytes));
      } else {
        s.sendUdp(bytes, fromPort: int.parse(_fromPort.text.trim()), toPort: to);
      }
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bad input: ${e.message}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ANESOK Cam — protocol lab'),
        actions: [
          IconButton(
            tooltip: 'Copy log',
            icon: const Icon(Icons.copy),
            onPressed: () => Clipboard.setData(ClipboardData(text: _log.join('\n'))),
          ),
          IconButton(tooltip: 'Clear', icon: const Icon(Icons.delete_sweep), onPressed: () => setState(_log.clear)),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(child: TextField(controller: _ip, decoration: const InputDecoration(labelText: 'Camera IP', isDense: true))),
              const SizedBox(width: 8),
              FilledButton(onPressed: _running ? _stop : _start, child: Text(_running ? 'Stop' : 'Start')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: TextField(
                controller: _extra,
                decoration: const InputDecoration(labelText: 'Extra UDP listen ports (comma separated)', isDense: true)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              Expanded(
                  child: TextField(
                      controller: _hex,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      decoration: const InputDecoration(labelText: 'Hex payload', isDense: true))),
              const SizedBox(width: 6),
              SizedBox(width: 70, child: TextField(controller: _fromPort, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'From', isDense: true))),
              const SizedBox(width: 6),
              SizedBox(width: 70, child: TextField(controller: _toPort, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'To', isDense: true))),
              const SizedBox(width: 6),
              OutlinedButton(onPressed: _running ? () => _sendCustom(tcp: false) : null, child: const Text('UDP')),
              const SizedBox(width: 4),
              OutlinedButton(onPressed: _running ? () => _sendCustom(tcp: true) : null, child: const Text('TCP')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('rx ${_rxBytes}B · JPEG frames $_frames', style: Theme.of(context).textTheme.bodySmall),
            ),
          ),
          if (_frame != null) SizedBox(height: 180, child: Image.memory(_frame!, gaplessPlayback: true, fit: BoxFit.contain)),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(8),
              itemCount: _log.length,
              itemBuilder: (_, i) {
                final e = _log[i];
                final color = switch (e.kind) {
                  ProbeEventKind.rx => Colors.amberAccent,
                  ProbeEventKind.tx => Colors.lightBlueAccent,
                  ProbeEventKind.error => Colors.redAccent,
                  ProbeEventKind.info => Colors.greenAccent,
                };
                return Text('$e', style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: color));
              },
            ),
          ),
        ],
      ),
    );
  }
}
