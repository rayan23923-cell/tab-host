import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../platform/jpeg_stream_view.dart';
import '../providers/l10n_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/permission_provider.dart';
import '../services/server_camera_service.dart';
import 'server_camera_settings_sheet.dart';

/// Saves one captured picture into the patient's photos. The default goes through
/// [PatientProvider.addPatientFileFromBytes], straight to the clinic server.
typedef ServerCameraSaver = Future<void> Function(BuildContext context, String patientId, Uint8List jpeg);

Future<void> _saveToPatient(BuildContext context, String patientId, Uint8List jpeg) =>
    context.read<PatientProvider>().addPatientFileFromBytes(
          patientId,
          kind: 'photo',
          bytes: jpeg,
          filename: 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );

/// Live view of the cameras the clinic server relays, for the browser (which can't reach a camera's
/// own protocol) and for any device that prefers the server's copy.
///
/// The cameras come in the clinic's order (1, 2, 3 ...). One is shown large, or all of them side by
/// side with "show all". When a camera can't connect, the reason is shown in plain words with a
/// "Check connection" button that tests the network, the ports and the picture from the server.
/// Captures go into this patient's photos; the camera's own photo button captures too.
class ServerCameraLiveTab extends StatefulWidget {
  const ServerCameraLiveTab({
    super.key,
    required this.patientId,
    required this.active,
    @visibleForTesting this.service,
    @visibleForTesting this.liveFactory,
    @visibleForTesting this.saver,
  });

  final String patientId;

  /// True only while this tab is on screen: the streams run only then.
  final bool active;
  final ServerCameraService? service;
  final ServerCameraLive Function(String cameraId)? liveFactory;
  final ServerCameraSaver? saver;

  @override
  State<ServerCameraLiveTab> createState() => _ServerCameraLiveTabState();
}

class _ServerCameraLiveTabState extends State<ServerCameraLiveTab> {
  late final ServerCameraService _service = widget.service ?? ServerCameraService();
  List<ServerCameraInfo>? _cameras;
  Object? _loadError;
  String? _selectedId;
  bool _showAll = false;
  final _lives = <String, ServerCameraLive>{};
  final _pressSubs = <String, StreamSubscription<int>>{};
  bool _flash = false;
  Timer? _flashTimer;
  int _saving = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant ServerCameraLiveTab old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) _syncLives();
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    for (final s in _pressSubs.values) {
      unawaited(s.cancel());
    }
    for (final l in _lives.values) {
      unawaited(l.dispose());
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await _service.list();
      if (!mounted) return;
      final cams = list.cameras.where((c) => c.enabled).toList();
      setState(() {
        _cameras = cams;
        _loadError = null;
        if (_selectedId == null || !cams.any((c) => c.id == _selectedId)) _selectedId = cams.isEmpty ? null : cams.first.id;
      });
      _syncLives(restartAll: true);
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  /// Which cameras stream right now: the selected one, or every camera with "show all"; none while hidden.
  Set<String> get _wanted {
    if (!widget.active || _cameras == null) return const {};
    if (_showAll) return _cameras!.map((c) => c.id).toSet();
    return {if (_selectedId != null) _selectedId!};
  }

  void _syncLives({bool restartAll = false}) {
    final wanted = _wanted;
    for (final id in _lives.keys.toList()) {
      if (restartAll || !wanted.contains(id)) {
        unawaited(_pressSubs.remove(id)?.cancel());
        unawaited(_lives.remove(id)!.dispose());
      }
    }
    for (final id in wanted) {
      if (_lives.containsKey(id)) continue;
      final live = (widget.liveFactory ?? (cid) => ServerCameraLive(cameraId: cid))(id);
      _lives[id] = live;
      _pressSubs[id] = live.buttonPresses.listen((_) {
        if (widget.active) unawaited(_capture(id));
      });
      live.start();
    }
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    await ServerCameraSettingsSheet.show(context, service: _service);
    if (mounted) unawaited(_load());
  }

  Future<void> _capture(String cameraId) async {
    final l10n = context.read<L10nProvider>();
    final ar = l10n.isArabic;
    final frame = _lives[cameraId]?.latestFrame;
    if (frame == null) return;
    if (!context.read<PermissionProvider>().canModifyData) {
      _toast(l10n.translate('camera_no_permission'));
      return;
    }
    setState(() {
      _flash = true;
      _saving++;
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _flash = false);
    });
    try {
      await (widget.saver ?? _saveToPatient)(context, widget.patientId, frame);
      _toast(l10n.translate('camera_saved_to_record'));
    } catch (e) {
      debugPrint('Server camera capture failed: $e');
      _toast(ar ? 'تعذر حفظ الصورة: $e' : 'Could not save the photo: $e');
    } finally {
      if (mounted) setState(() => _saving--);
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Future<void> _check(ServerCameraInfo camera) async {
    final ar = context.read<L10nProvider>().isArabic;
    await showServerCameraCheckDialog(context, title: camera.name, run: () => _service.check(id: camera.id, arabic: ar));
  }

  Future<void> _fullscreen(ServerCameraInfo camera) async {
    final live = _lives[camera.id];
    if (live == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: _CameraPane(camera: camera, live: live, onCheck: () => _check(camera), large: true)),
              PositionedDirectional(
                top: 8,
                end: 8,
                child: IconButton(
                  icon: const Icon(Icons.fullscreen_exit, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final ar = l10n.isArabic;
    final canManage = context.watch<PermissionProvider>().canAccess('system_users');
    final cams = _cameras;
    if (_loadError != null) {
      return _Message(
        icon: Icons.cloud_off,
        text: ar ? 'تعذر قراءة الكاميرات من السيرفر.\n$_loadError' : 'Could not read the cameras from the server.\n$_loadError',
        action: TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: Text(ar ? 'إعادة المحاولة' : 'Try again')),
      );
    }
    if (cams == null) return const Center(child: CircularProgressIndicator());
    if (cams.isEmpty) {
      return _Message(
        icon: Icons.videocam_off_outlined,
        text: ar
            ? 'لا توجد كاميرات مضافة على سيرفر العيادة بعد.${canManage ? '' : '\nاطلب من مدير العيادة إضافتها.'}'
            : 'No cameras are set up on the clinic server yet.${canManage ? '' : '\nAsk the clinic manager to add them.'}',
        action: canManage
            ? FilledButton.icon(onPressed: _openSettings, icon: const Icon(Icons.add), label: Text(ar ? 'إضافة كاميرا' : 'Add camera'))
            : null,
      );
    }
    final selected = cams.firstWhere((c) => c.id == _selectedId, orElse: () => cams.first);
    return Column(
      children: [
        _toolbar(ar, cams, selected, canManage),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Colors.black,
                child: _showAll && cams.length > 1 ? _grid(cams) : _single(selected),
              ),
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
        _captureBar(ar, selected),
      ],
    );
  }

  Widget _toolbar(bool ar, List<ServerCameraInfo> cams, ServerCameraInfo selected, bool canManage) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final c in cams)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ChoiceChip(
                          key: ValueKey('camera-chip-${c.id}'),
                          label: Text('${c.order}. ${c.name}'),
                          selected: !_showAll && c.id == selected.id,
                          onSelected: (_) {
                            setState(() {
                              _selectedId = c.id;
                              _showAll = false;
                            });
                            _syncLives();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (cams.length > 1)
              IconButton(
                key: const ValueKey('camera-show-all'),
                tooltip: ar ? 'عرض كل الكاميرات بالترتيب' : 'Show all cameras in order',
                isSelected: _showAll,
                icon: const Icon(Icons.grid_view),
                onPressed: () {
                  setState(() => _showAll = !_showAll);
                  _syncLives();
                },
              ),
            if (canManage)
              IconButton(
                tooltip: ar ? 'إعداد الكاميرات' : 'Camera settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _openSettings,
              ),
          ],
        ),
      ),
    );
  }

  Widget _single(ServerCameraInfo camera) {
    final live = _lives[camera.id];
    if (live == null) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        _CameraPane(key: ValueKey('pane-${camera.id}'), camera: camera, live: live, onCheck: () => _check(camera), large: true),
        PositionedDirectional(
          bottom: 8,
          end: 8,
          child: IconButton(
            icon: const Icon(Icons.fullscreen, color: Colors.white),
            onPressed: () => _fullscreen(camera),
          ),
        ),
      ],
    );
  }

  Widget _grid(List<ServerCameraInfo> cams) {
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth > 900 ? 3 : (box.maxWidth > 500 ? 2 : 1);
      return GridView.count(
        crossAxisCount: columns,
        childAspectRatio: 16 / 9,
        padding: const EdgeInsets.all(4),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        children: [
          for (final c in cams)
            if (_lives[c.id] != null)
              GestureDetector(
                // A tap makes this camera the one the capture button uses.
                onTap: () => setState(() => _selectedId = c.id),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: c.id == _selectedId ? Colors.lightBlueAccent : Colors.white24, width: 2),
                  ),
                  child: _CameraPane(key: ValueKey('pane-${c.id}'), camera: c, live: _lives[c.id]!, onCheck: () => _check(c), large: false),
                ),
              ),
        ],
      );
    });
  }

  Widget _captureBar(bool ar, ServerCameraInfo selected) {
    final live = _lives[selected.id];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            Expanded(
              child: StreamBuilder<ServerCameraStatus>(
                stream: live?.status,
                initialData: live?.currentStatus,
                builder: (_, snap) {
                  final ok = snap.data?.state == ServerCameraState.live;
                  return FilledButton.icon(
                    key: const ValueKey('camera-capture'),
                    onPressed: ok ? () => _capture(selected.id) : null,
                    icon: _saving > 0
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.camera_alt),
                    label: Text(ar ? 'التقاط وحفظ في الملف (${selected.order})' : 'Capture to record (${selected.order})'),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One camera's picture with its state: a spinner while connecting, the reason and a check button on error.
class _CameraPane extends StatelessWidget {
  const _CameraPane({super.key, required this.camera, required this.live, required this.onCheck, required this.large});

  final ServerCameraInfo camera;
  final ServerCameraLive live;
  final VoidCallback onCheck;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    return StreamBuilder<ServerCameraStatus>(
      stream: live.status,
      initialData: live.currentStatus,
      builder: (context, snap) {
        final st = snap.data ?? const ServerCameraStatus();
        final message = st.message(arabic: ar);
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(child: JpegStreamView(frames: live.frames)),
            if (st.state != ServerCameraState.live)
              Container(
                color: Colors.black54,
                padding: const EdgeInsets.all(16),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (st.state == ServerCameraState.connecting)
                      const CircularProgressIndicator()
                    else
                      const Icon(Icons.error_outline, color: Colors.orangeAccent, size: 36),
                    const SizedBox(height: 10),
                    Text(
                      message ?? (ar ? 'جارٍ الاتصال بـ ${camera.name}…' : 'Connecting to ${camera.name}…'),
                      textAlign: TextAlign.center,
                      maxLines: large ? 6 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                    if (st.state == ServerCameraState.error) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: ValueKey('camera-check-${camera.id}'),
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                        onPressed: onCheck,
                        icon: const Icon(Icons.network_check),
                        label: Text(ar ? 'فحص الاتصال' : 'Check connection'),
                      ),
                    ],
                  ],
                ),
              ),
            PositionedDirectional(
              top: 6,
              start: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    [
                      '${camera.order}. ${camera.name}',
                      // A still camera sends few or no pictures; 0 fps then means a still scene, not a fault.
                      if (st.state == ServerCameraState.live && st.fps > 0) '${st.fps} fps',
                      if (st.battery != null) '🔋${st.battery}%',
                    ].join('  ·  '),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}
