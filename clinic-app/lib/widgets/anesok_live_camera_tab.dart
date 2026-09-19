import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../services/anesok_camera/button_watcher.dart';
import '../services/anesok_camera/camera_client.dart';
import '../services/anesok_camera/camera_control.dart';
import '../services/anesok_camera/wire.dart';
import 'anesok_battery_chip.dart';
import 'anesok_live_frame_view.dart';

enum _ShotState { saving, saved, failed }

class _Shot {
  _Shot(this.bytes);
  final Uint8List bytes;
  _ShotState state = _ShotState.saving;
}

/// Live view of the ANESOK WiFi dental camera inside a patient's record.
///
/// Every capture (the on-screen button or the physical button on the camera) is stored in this
/// patient's photos through [PatientProvider.uploadImage], the same path the Photos tab uses, so it is
/// saved locally and synced to the server like any other photo.
///
/// [active] must be true only while this tab is the visible one: the widget then owns the camera
/// socket and reacts to the camera's button. When another tab is showing it releases both, so a stray
/// press on the camera can never add a photo to a patient the doctor is not looking at.
class AnesokLiveCameraTab extends StatefulWidget {
  const AnesokLiveCameraTab({
    super.key,
    required this.patientId,
    required this.active,
    @visibleForTesting this.client,
    @visibleForTesting this.control,
    @visibleForTesting this.button,
    @visibleForTesting this.tempDirectory,
  });

  final String patientId;
  final bool active;

  // Test seams: production code leaves these null and gets the real camera on 192.168.1.1.
  final CameraClient? client;
  final CameraControl? control;
  final CameraButtonWatcher? button;
  final Future<Directory> Function()? tempDirectory;

  @override
  State<AnesokLiveCameraTab> createState() => _AnesokLiveCameraTabState();
}

class _AnesokLiveCameraTabState extends State<AnesokLiveCameraTab> {
  static const _maxThumbs = 12;

  late final CameraClient _client = widget.client ?? CameraClient();
  late final CameraControl _control = widget.control ?? CameraControl();
  late final CameraButtonWatcher _button = widget.button ?? CameraButtonWatcher();
  StreamSubscription<Uint8List>? _frameSub;
  StreamSubscription<CameraState>? _stateSub;
  StreamSubscription<int>? _buttonSub;
  StreamSubscription<CameraStatus>? _statusSub;
  Timer? _fpsTimer;

  Uint8List? _frame;
  CameraState _state = CameraState.idle;
  int _lastDelivered = 0;
  int _fps = 0;

  CameraStatus? _cameraStatus;
  LedState? _led;
  double _sliderLevel = 100;
  bool _ledBusy = false;

  bool _mirror = false;
  bool _rotate180 = false;
  bool _flash = false;

  final _shots = <_Shot>[];

  /// Uploads run one after another so several quick presses keep their order and never race.
  Future<void> _uploads = Future<void>.value();

  @override
  void initState() {
    super.initState();
    // Only remembered for Capture; AnesokLiveFrameView draws, so this tab does not rebuild per frame.
    _frameSub = _client.frames.listen((f) => _frame = f);
    _statusSub = _button.status.listen((st) {
      if (mounted) setState(() => _cameraStatus = st);
    });
    _stateSub = _client.state.listen((s) {
      if (!mounted) return;
      final becameLive = s == CameraState.streaming && _state != CameraState.streaming;
      setState(() => _state = s);
      if (becameLive) unawaited(_loadLed());
    });
    _buttonSub = _button.presses.listen((_) {
      if (widget.active && _state == CameraState.streaming) unawaited(_capture());
    });
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final delivered = _client.framesDelivered;
      if (mounted) setState(() => _fps = delivered - _lastDelivered);
      _lastDelivered = delivered;
    });
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant AnesokLiveCameraTab old) {
    super.didUpdateWidget(old);
    if (widget.active == old.active) return;
    if (widget.active) {
      _start();
    } else {
      _stop();
    }
  }

  void _start() {
    unawaited(_client.start());
    unawaited(_button.start());
  }

  void _stop() {
    unawaited(_client.stop());
    unawaited(_button.stop());
  }

  @override
  void dispose() {
    _fpsTimer?.cancel();
    unawaited(_frameSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_buttonSub?.cancel());
    unawaited(_statusSub?.cancel());
    unawaited(_button.dispose());
    unawaited(_client.dispose());
    super.dispose();
  }

  // ── Light ───────────────────────────────────────────────────────────────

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
      // Light controls stay disabled until the camera answers.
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

  // ── Capture ─────────────────────────────────────────────────────────────

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Future<void> _capture() async {
    final frame = _frame;
    if (frame == null || !mounted) return;
    final permissions = context.read<PermissionProvider>();
    final l10n = context.read<L10nProvider>();
    if (!permissions.canModifyData) {
      _toast(l10n.translate('camera_no_permission'));
      return;
    }
    final provider = context.read<PatientProvider>();
    final patientId = widget.patientId;

    final shot = _Shot(frame);
    setState(() {
      _shots.insert(0, shot);
      if (_shots.length > _maxThumbs) _shots.removeLast();
      _flash = true;
    });
    Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _flash = false);
    });

    _uploads = _uploads.then((_) async {
      File? temp;
      try {
        final dir = await (widget.tempDirectory ?? getTemporaryDirectory)();
        temp = File('${dir.path}/anesok_${DateTime.now().microsecondsSinceEpoch}.jpg');
        await temp.writeAsBytes(frame, flush: true);
        await provider.uploadImage(patientId, temp);
        shot.state = _ShotState.saved;
        _toast(l10n.translate('camera_saved_to_record'));
      } catch (e) {
        debugPrint('ANESOK capture upload failed: $e');
        shot.state = _ShotState.failed;
        _toast(l10n.translate('camera_save_failed'));
      } finally {
        try {
          await temp?.delete();
        } catch (_) {}
        if (mounted) setState(() {});
      }
    });
  }

  // ── UI ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final canModify = context.watch<PermissionProvider>().canModifyData;
    final streaming = _state == CameraState.streaming;
    final led = _led;

    final statusText = switch (_state) {
      CameraState.idle => '—',
      CameraState.connecting => l10n.translate('camera_connecting'),
      CameraState.streaming => '${l10n.translate('camera_live')} · $_fps fps',
    };

    return Column(
      children: [
        Expanded(
          child: Container(
            color: Colors.black,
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
                PositionedDirectional(
                  top: 8,
                  start: 8,
                  child: BatteryChip(status: _cameraStatus, label: l10n.translate('camera_battery')),
                ),
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _flash ? 0.6 : 0,
                    duration: const Duration(milliseconds: 80),
                    child: const ColoredBox(color: Colors.white),
                  ),
                ),
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: Row(
                    children: [
                      _overlayButton(Icons.flip, _mirror, () => setState(() => _mirror = !_mirror)),
                      const SizedBox(width: 8),
                      _overlayButton(Icons.screen_rotation_alt, _rotate180, () => setState(() => _rotate180 = !_rotate180)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_shots.isNotEmpty) _thumbnails(),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: l10n.translate('camera_light'),
                    onPressed: led == null || _ledBusy ? null : () => _applyLed(on: !led.on, level: math.max(1, _sliderLevel.round())),
                    icon: Icon(led?.on == true ? Icons.lightbulb : Icons.lightbulb_outline),
                  ),
                  Expanded(
                    child: Slider(
                      value: _sliderLevel,
                      min: 0,
                      max: 100,
                      divisions: 20,
                      label: '${_sliderLevel.round()}%',
                      onChanged: led == null || _ledBusy ? null : (v) => setState(() => _sliderLevel = v),
                      onChangeEnd: (v) => _applyLed(on: v > 0, level: v.round()),
                    ),
                  ),
                  SizedBox(width: 44, child: Text(led == null ? '—' : (led.on ? '${led.level}%' : 'off'), textAlign: TextAlign.end)),
                ],
              ),
              Row(
                children: [
                  Icon(Icons.circle, size: 12, color: streaming ? Colors.green : Colors.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(streaming ? '$statusText\n${l10n.translate('camera_button_hint')}' : statusText, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ),
                  FilledButton.icon(
                    onPressed: streaming && canModify ? _capture : null,
                    icon: const Icon(Icons.camera_alt),
                    label: Text(l10n.translate('camera_capture_to_record')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _overlayButton(IconData icon, bool selected, VoidCallback onTap) => Material(
        color: selected ? Colors.white : Colors.black54,
        shape: const CircleBorder(),
        child: IconButton(
          icon: Icon(icon, color: selected ? Colors.black87 : Colors.white),
          onPressed: onTap,
        ),
      );

  Widget _thumbnails() => Container(
        height: 64,
        color: Colors.black,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: _shots.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final shot = _shots[i];
            return ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(
                children: [
                  Image.memory(shot.bytes, width: 80, height: 56, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black26)),
                  PositionedDirectional(
                    end: 2,
                    bottom: 2,
                    child: switch (shot.state) {
                      _ShotState.saving => const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                      _ShotState.saved => const Icon(Icons.check_circle, size: 16, color: Colors.greenAccent),
                      _ShotState.failed => const Icon(Icons.error, size: 16, color: Colors.redAccent),
                    },
                  ),
                ],
              ),
            );
          },
        ),
      );
}
