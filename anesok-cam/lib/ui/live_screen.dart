import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../protocol/button_watcher.dart';
import '../protocol/camera_client.dart';
import '../protocol/camera_control.dart';
import '../protocol/wire.dart';
import 'battery_chip.dart';
import 'lab_screen.dart';
import 'live_frame_view.dart';
import 'settings_screen.dart';

/// Live view of the ANESOK camera: snapshot, light control, mirror/rotate, settings. The tablet
/// must be joined to the camera's own Wi-Fi network.
class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  final _client = CameraClient();
  final _control = CameraControl();
  final _button = CameraButtonWatcher();
  StreamSubscription<int>? _buttonSub;
  StreamSubscription<Uint8List>? _frameSub;
  StreamSubscription<CameraState>? _stateSub;
  StreamSubscription<CameraStatus>? _statusSub;
  Timer? _fpsTimer;

  Uint8List? _frame;
  CameraState _state = CameraState.idle;
  int _lastDelivered = 0;
  double _fps = 0;

  LedState? _led;
  double _sliderLevel = 100;
  bool _ledBusy = false;

  bool _flash = false;
  CameraStatus? _cameraStatus;
  bool _mirror = false;
  bool _rotate180 = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Only remembered for Capture; LiveFrameView draws, so this screen does not rebuild per frame.
    _frameSub = _client.frames.listen((f) => _frame = f);
    _statusSub = _button.status.listen((st) {
      if (mounted) setState(() => _cameraStatus = st);
    });
    _stateSub = _client.state.listen((s) {
      if (!mounted) return;
      final becameLive =
          s == CameraState.streaming && _state != CameraState.streaming;
      setState(() => _state = s);
      if (becameLive) unawaited(_loadLed());
    });
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final delivered = _client.framesDelivered;
      if (mounted) {
        setState(() => _fps = (delivered - _lastDelivered).toDouble());
      }
      _lastDelivered = delivered;
    });
    _buttonSub = _button.presses.listen((_) {
      // Physical button on the camera: same as tapping Capture.
      if (_state == CameraState.streaming) {
        unawaited(_capture(fromCameraButton: true));
      }
    });
    unawaited(_button.start());
    unawaited(_client.start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Free the socket while in the background; the camera keeps sending to a closed port harmlessly
    // and the next start() takes the stream back.
    if (state == AppLifecycleState.resumed) {
      unawaited(_client.start());
      unawaited(_button.start());
    } else if (state == AppLifecycleState.paused) {
      unawaited(_client.stop());
      unawaited(_button.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fpsTimer?.cancel();
    unawaited(_frameSub?.cancel());
    unawaited(_statusSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_buttonSub?.cancel());
    unawaited(_button.dispose());
    unawaited(_client.dispose());
    super.dispose();
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  // ── Light ─────────────────────────────────────────────────────────────────

  Future<void> _loadLed() async {
    try {
      final led = await _control.readLed();
      if (mounted) {
        setState(() {
          _led = led;
          _sliderLevel = led.level.toDouble();
        });
      }
    } on CameraTimeout {
      // The light controls simply stay disabled until the camera answers.
    }
  }

  Future<void> _applyLed({required bool on, required int level}) async {
    if (_ledBusy) return;
    setState(() => _ledBusy = true);
    try {
      final led = await _control.setLed(on: on, level: level);
      if (mounted) setState(() => _led = led);
    } on CameraTimeout catch (e) {
      _toast('$e');
    } on StateError catch (e) {
      _toast(e.message.toString());
    } finally {
      if (mounted) setState(() => _ledBusy = false);
    }
  }

  // ── Snapshot ──────────────────────────────────────────────────────────────

  Future<void> _capture({bool fromCameraButton = false}) async {
    final frame = _frame;
    if (frame == null) {
      _toast('No frame yet');
      return;
    }
    try {
      final dir =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final t = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      // Milliseconds keep names unique when the button is pressed twice within a second.
      final ms = t.millisecond.toString().padLeft(3, '0');
      final name =
          'ANESOK_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}_$ms.jpg';
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(frame, flush: true);
      if (mounted) {
        setState(() => _flash = true);
        Timer(const Duration(milliseconds: 120), () {
          if (mounted) setState(() => _flash = false);
        });
      }
      _toast('${fromCameraButton ? 'Camera button: ' : ''}Saved ${file.path}');
    } on FileSystemException catch (e) {
      _toast('Could not save: ${e.message}');
    }
  }

  String get _statusText => switch (_state) {
    CameraState.idle => 'Stopped',
    CameraState.connecting => 'Connecting to camera… (join the ANESOK Wi-Fi)',
    CameraState.streaming =>
      'Live · ${_fps.toStringAsFixed(0)} fps · dropped ${_client.framesDropped}',
  };

  @override
  Widget build(BuildContext context) {
    final streaming = _state == CameraState.streaming;
    final led = _led;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('ANESOK Cam'),
        actions: [
          IconButton(
            tooltip: 'Mirror',
            isSelected: _mirror,
            icon: const Icon(Icons.flip),
            onPressed: () => setState(() => _mirror = !_mirror),
          ),
          IconButton(
            tooltip: 'Rotate 180°',
            isSelected: _rotate180,
            icon: const Icon(Icons.screen_rotation_alt),
            onPressed: () => setState(() => _rotate180 = !_rotate180),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(
                  control: _control,
                  otherPackets: _client.otherPackets,
                  heartbeats: _button.datagrams,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Protocol lab',
            icon: const Icon(Icons.science_outlined),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const LabScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..rotateZ(_rotate180 ? math.pi : 0)
                        ..scaleByDouble(_mirror ? -1.0 : 1.0, 1.0, 1.0, 1.0),
                      child: LiveFrameView(
                        frames: _client.frames,
                        placeholder: const Center(child: CircularProgressIndicator()),
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(top: 8, start: 8, child: BatteryChip(status: _cameraStatus)),
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _flash ? 0.6 : 0,
                    duration: const Duration(milliseconds: 80),
                    child: const ColoredBox(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Container(
            color: Colors.black87,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: led?.on == true ? 'Light off' : 'Light on',
                      onPressed: led == null || _ledBusy
                          ? null
                          : () => _applyLed(
                              on: !led.on,
                              level: math.max(1, _sliderLevel.round()),
                            ),
                      icon: Icon(
                        led?.on == true
                            ? Icons.lightbulb
                            : Icons.lightbulb_outline,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: _sliderLevel,
                        min: 0,
                        max: 100,
                        divisions: 20,
                        label: '${_sliderLevel.round()}%',
                        onChanged: led == null || _ledBusy
                            ? null
                            : (v) => setState(() => _sliderLevel = v),
                        onChangeEnd: (v) =>
                            _applyLed(on: v > 0, level: v.round()),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        led == null ? '—' : (led.on ? '${led.level}%' : 'off'),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      size: 12,
                      color: streaming
                          ? Colors.greenAccent
                          : Colors.orangeAccent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusText,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: streaming ? _capture : null,
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Capture'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
