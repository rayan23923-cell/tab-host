import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../services/anesok_camera/button_watcher.dart';
import '../services/anesok_camera/camera_client.dart';
import '../services/anesok_camera/camera_control.dart';
import '../services/anesok_camera/camera_defaults.dart';
import '../services/anesok_camera/wire.dart';
import '../services/wifi_switch_service.dart';
import 'anesok_battery_chip.dart';
import 'anesok_live_frame_view.dart';
import 'anesok_zoomable_frame.dart';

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
    @visibleForTesting this.zoom,
    @visibleForTesting this.tempDirectory,
    @visibleForTesting this.wifiSwitch,
  });

  final String patientId;
  final bool active;

  // Test seams: production code leaves these null and gets the real camera on 192.168.1.1.
  final CameraClient? client;
  final CameraControl? control;
  final CameraButtonWatcher? button;
  final CameraZoomController? zoom;
  final Future<Directory> Function()? tempDirectory;
  final WifiSwitchService? wifiSwitch;

  @override
  State<AnesokLiveCameraTab> createState() => _AnesokLiveCameraTabState();
}

class _AnesokLiveCameraTabState extends State<AnesokLiveCameraTab> {
  static const _maxThumbs = 12;

  // Keeps the camera's traffic on its own Wi-Fi when mobile data is also on (see CameraNetworkBinder).
  final CameraNetworkBinder _network = CameraNetworkBinder();
  late final CameraClient _client = widget.client ?? CameraClient(useCameraNetwork: () => _network.use(CameraDefaults.cameraIp));
  late final CameraControl _control = widget.control ?? CameraControl();
  late final CameraButtonWatcher _button = widget.button ?? CameraButtonWatcher();
  late final CameraZoomController _zoom = widget.zoom ?? CameraZoomController();
  late final WifiSwitchService _wifiSwitch = widget.wifiSwitch ?? WifiSwitchService();
  bool _wifiBusy = false;
  final _fullscreenRev = ValueNotifier<int>(0);
  bool _fullscreen = false;
  StreamSubscription<Uint8List>? _frameSub;
  StreamSubscription<CameraState>? _stateSub;
  StreamSubscription<int>? _buttonSub;
  StreamSubscription<CameraKeyEvent>? _keySub;
  StreamSubscription<CameraStatus>? _statusSub;
  Timer? _fpsTimer;
  Timer? _ledPollTimer;

  Uint8List? _frame;
  CameraState _state = CameraState.idle;
  int _lastDelivered = 0;
  int _fps = 0;

  CameraStatus? _cameraStatus;
  LedState? _led;
  double _sliderLevel = 100;
  bool _ledBusy = false;
  bool _sliderDragging = false;

  bool _mirror = false;
  int _quarterTurns = 0; // 0..3, clockwise 90 degrees each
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
      if (becameLive) {
        unawaited(_loadLed());
        _startLedPolling();
      } else if (s != CameraState.streaming) {
        _ledPollTimer?.cancel();
      }
    });
    _buttonSub = _button.presses.listen((_) {
      if (widget.active && _state == CameraState.streaming) unawaited(_capture());
    });
    // The camera's own zoom keys drive the same zoom as the on-screen buttons. Like the capture key they only
    // act while this tab is the visible one.
    _keySub = _button.keyEvents.listen((e) {
      if (!widget.active) return;
      switch (e.key) {
        case CameraKey.zoomIn:
          _zoom.cycle(e.count);
        case CameraKey.zoomOut:
          _zoom.zoomOut(e.count);
        default:
          break;
      }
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
    unawaited(_network.release());
  }

  @override
  void dispose() {
    _fpsTimer?.cancel();
    _ledPollTimer?.cancel();
    unawaited(_frameSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_buttonSub?.cancel());
    unawaited(_keySub?.cancel());
    unawaited(_statusSub?.cancel());
    unawaited(_button.dispose());
    unawaited(_client.dispose());
    unawaited(_network.release());
    if (widget.zoom == null) _zoom.dispose();
    _fullscreenRev.dispose();
    super.dispose();
  }

  /// The full-screen page is a separate route, so it is rebuilt from here whenever this state changes.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _fullscreenRev.value++;
  }

  // ── Light ───────────────────────────────────────────────────────────────

  /// Re-reads the camera's own light state so this tab's slider tracks it even when something
  /// else changed it — the camera's physical button, or another device/app talking to the same
  /// camera (a shared clinic Wi-Fi camera is not exclusive to this tab). [_startLedPolling] calls
  /// this every few seconds while live for exactly that reason; a one-shot read on connect would
  /// only ever show whatever the light happened to be at the moment this doctor opened the tab.
  Future<void> _loadLed() async {
    if (_ledBusy || _sliderDragging) return; // never clobber a write in flight or a live drag
    try {
      final led = await _control.readLed();
      if (mounted && !_ledBusy && !_sliderDragging) {
        setState(() {
          _led = led;
          _sliderLevel = led.level.toDouble();
        });
      }
    } on CameraTimeout {
      // Light controls stay disabled until the camera answers.
    }
  }

  /// Polls [_loadLed] periodically while the stream is live. The camera has no push notification
  /// for "the light changed", so this is the only way to notice a change that did not come from
  /// this tab's own slider/button.
  void _startLedPolling() {
    _ledPollTimer?.cancel();
    _ledPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_state == CameraState.streaming) unawaited(_loadLed());
    });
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

  // ── Wi-Fi switch ────────────────────────────────────────────────────────

  Future<void> _joinCameraWifi() async {
    if (_wifiBusy) return;
    setState(() => _wifiBusy = true);
    try {
      final outcome = await _wifiSwitch.joinOpenNetwork(CameraDefaults.ssidPrefix);
      _toastForWifiOutcome(outcome, joining: true);
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _leaveCameraWifi() async {
    if (_wifiBusy) return;
    setState(() => _wifiBusy = true);
    try {
      final outcome = await _wifiSwitch.leaveOpenNetwork(CameraDefaults.ssidPrefix);
      _toastForWifiOutcome(outcome, joining: false);
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  void _toastForWifiOutcome(WifiSwitchOutcome outcome, {required bool joining}) {
    final l10n = context.read<L10nProvider>();
    final key = switch (outcome) {
      WifiSwitchOutcome.applied => joining ? 'camera_wifi_joined' : 'camera_wifi_left',
      WifiSwitchOutcome.openedPanel => 'camera_wifi_panel_opened',
      WifiSwitchOutcome.failed => 'camera_wifi_failed',
    };
    _toast(l10n.translate(key));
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
        // The upload goes to the clinic server, not the camera, so it leaves the camera's Wi-Fi for
        // it. The video socket keeps the network it was made on, so the picture keeps coming.
        await _network.release();
        try {
          await provider.uploadImage(patientId, temp);
        } finally {
          if (mounted && widget.active) await _network.use(CameraDefaults.cameraIp);
        }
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

  // ── Full screen ─────────────────────────────────────────────────────────

  Future<void> _enterFullscreen() async {
    if (_fullscreen || !mounted) return;
    setState(() => _fullscreen = true); // the tab's own picture stops decoding while the page covers it
    await _setSystemUi(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (routeContext) => Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: _fullscreenRev,
          builder: (_, __) => _videoArea(routeContext.watch<L10nProvider>(), fullscreen: true),
        ),
      ),
    ));
    await _setSystemUi(SystemUiMode.edgeToEdge);
    if (mounted) setState(() => _fullscreen = false);
  }

  /// Hides/restores the status and navigation bars. A platform without this (tests, some desktops) just keeps them.
  Future<void> _setSystemUi(SystemUiMode mode) async {
    try {
      await SystemChrome.setEnabledSystemUIMode(mode);
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  void _exitFullscreen() => Navigator.of(context).maybePop();

  // ── UI ──────────────────────────────────────────────────────────────────

  /// The picture with its overlays. Used inside the tab and, with [fullscreen], as the whole full-screen page.
  Widget _videoArea(L10nProvider l10n, {required bool fullscreen}) {
    final streaming = _state == CameraState.streaming;
    final canModify = context.read<PermissionProvider>().canModifyData;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: ZoomableFrame(
              controller: _zoom,
              // Rotation is a real layout turn (a 90 degree picture is tall, so it must fit the box that way);
              // the mirror flips whatever is on screen left-to-right.
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()..scaleByDouble(_mirror ? -1.0 : 1.0, 1.0, 1.0, 1.0),
                child: RotatedBox(
                  quarterTurns: _quarterTurns,
                  child: LiveFrameView(
                    frames: _client.frames,
                    placeholder: const Center(child: CircularProgressIndicator()),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: 8,
            start: 8,
            child: SafeArea(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BatteryChip(status: _cameraStatus, label: l10n.translate('camera_battery')),
                  if (fullscreen && streaming) ...[
                    const SizedBox(width: 8),
                    Text('$_fps fps', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ],
              ),
            ),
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
            child: SafeArea(
              child: Row(
                children: [
                  _overlayButton(Icons.flip, _mirror, () => setState(() => _mirror = !_mirror)),
                  const SizedBox(width: 8),
                  _overlayButton(
                    Icons.rotate_90_degrees_cw,
                    _quarterTurns != 0,
                    () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
                    tooltip: l10n.translate('camera_rotate'),
                  ),
                  const SizedBox(width: 8),
                  _overlayButton(
                    fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    false,
                    fullscreen ? _exitFullscreen : _enterFullscreen,
                    tooltip: l10n.translate(fullscreen ? 'camera_exit_fullscreen' : 'camera_fullscreen'),
                  ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            bottom: 12,
            end: 8,
            child: SafeArea(child: _zoomControls(l10n)),
          ),
          if (fullscreen)
            Positioned(
              bottom: 16,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Center(
                  child: FloatingActionButton.large(
                    heroTag: 'anesok_fullscreen_capture',
                    onPressed: streaming && canModify ? _capture : null,
                    tooltip: l10n.translate('camera_capture_to_record'),
                    child: const Icon(Icons.camera_alt, size: 36),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _zoomControls(L10nProvider l10n) => ListenableBuilder(
        listenable: _zoom,
        builder: (_, __) => DecoratedBox(
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(24)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: l10n.translate('camera_zoom_out'),
                icon: const Icon(Icons.zoom_out),
                color: Colors.white,
                disabledColor: Colors.white24,
                onPressed: _zoom.canZoomOut ? _zoom.zoomOut : null,
              ),
              Tooltip(
                message: l10n.translate('camera_zoom_reset'),
                child: InkWell(
                  onTap: _zoom.reset,
                  child: SizedBox(
                    width: 44,
                    child: Text('${_zoom.zoom.toStringAsFixed(1)}×', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.translate('camera_zoom_in'),
                icon: const Icon(Icons.zoom_in),
                color: Colors.white,
                disabledColor: Colors.white24,
                onPressed: _zoom.canZoomIn ? _zoom.zoomIn : null,
              ),
            ],
          ),
        ),
      );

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
        Expanded(child: _fullscreen ? const ColoredBox(color: Colors.black) : _videoArea(l10n, fullscreen: false)),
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
                      onChangeStart: led == null || _ledBusy ? null : (_) => setState(() => _sliderDragging = true),
                      onChanged: led == null || _ledBusy ? null : (v) => setState(() => _sliderLevel = v),
                      onChangeEnd: (v) {
                        setState(() => _sliderDragging = false);
                        unawaited(_applyLed(on: v > 0, level: v.round()));
                      },
                    ),
                  ),
                  SizedBox(width: 44, child: Text(led == null ? '—' : (led.on ? '${led.level}%' : 'off'), textAlign: TextAlign.end)),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: _wifiBusy ? null : _joinCameraWifi,
                    icon: const Icon(Icons.wifi, size: 18),
                    label: Text(l10n.translate('camera_join_wifi'), style: const TextStyle(fontSize: 12)),
                  ),
                  TextButton.icon(
                    onPressed: _wifiBusy ? null : _leaveCameraWifi,
                    icon: const Icon(Icons.wifi_off, size: 18),
                    label: Text(l10n.translate('camera_leave_wifi'), style: const TextStyle(fontSize: 12)),
                  ),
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

  Widget _overlayButton(IconData icon, bool selected, VoidCallback onTap, {String? tooltip}) => Material(
        color: selected ? Colors.white : Colors.black54,
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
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
