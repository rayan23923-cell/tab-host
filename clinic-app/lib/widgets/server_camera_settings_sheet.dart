import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../services/clinic_system_api_service.dart';
import '../services/server_camera_service.dart';

/// A server error about a camera in plain words, in the user's language.
String cameraErrorText(Object error, {required bool arabic}) {
  final message = error is ClinicSystemApiException ? error.message : '$error';
  // A clinic server from before 1.0.77 has no cameras at all.
  if (error is ClinicSystemApiException && error.statusCode == 404 && error.code != 'NO_CAMERA') {
    return arabic
        ? 'تطبيق السيرفر على جهاز العيادة أقدم من هذا التطبيق ولا يعرف الكاميرات. حدّث تطبيق السيرفر ثم أعد المحاولة.'
        : 'The server app on the clinic machine is older than this app and has no cameras. Update the server app, then try again.';
  }
  if (message.contains('name is required')) return arabic ? 'اكتب اسماً للكاميرا.' : 'Type a name for the camera.';
  if (message.contains('address is required')) {
    return arabic ? 'اكتب عنوان الكاميرا (IP)، مثل 192.168.1.1.' : "Type the camera's address (IP), such as 192.168.1.1.";
  }
  if (message.contains('Port must be')) return arabic ? 'المنفذ يجب أن يكون رقماً بين 1 و65535.' : 'The port must be a number from 1 to 65535.';
  if (message.contains('Unknown camera type')) return arabic ? 'نوع الكاميرا غير معروف.' : 'Unknown camera type.';
  return message;
}

/// Runs a connection check and shows each step with ✓ / ✗, in plain words.
Future<void> showServerCameraCheckDialog(
  BuildContext context, {
  required String title,
  required Future<CameraCheckReport> Function() run,
}) {
  final ar = context.read<L10nProvider>().isArabic;
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(ar ? 'فحص الاتصال: $title' : 'Connection check: $title'),
      content: SizedBox(
        width: 460,
        child: FutureBuilder<CameraCheckReport>(
          future: run(),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(ar ? 'السيرفر يفحص الشبكة والمنافذ والصورة…' : 'The server is checking the network, ports and picture…'),
                ],
              );
            }
            if (snap.hasError) {
              final why = cameraErrorText(snap.error!, arabic: ar);
              return Text(ar ? 'تعذر تشغيل الفحص على السيرفر: $why' : 'Could not run the check on the server: $why');
            }
            final report = snap.data!;
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    report.ok ? (ar ? 'كل شيء يعمل، والصورة تصل.' : 'Everything works and the picture arrives.') : (ar ? 'هناك مشكلة، التفاصيل أدناه.' : 'Something is wrong, details below.'),
                    style: TextStyle(fontWeight: FontWeight.bold, color: report.ok ? Colors.green : Colors.orange.shade800),
                  ),
                  const SizedBox(height: 8),
                  for (final s in report.steps)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        s.ok == null ? Icons.info_outline : (s.ok! ? Icons.check_circle : Icons.cancel),
                        color: s.ok == null ? Colors.blueGrey : (s.ok! ? Colors.green : Colors.red),
                      ),
                      title: Text(s.title),
                      subtitle: s.detail.isEmpty ? null : Text(s.detail),
                    ),
                  if (report.openPorts.isNotEmpty)
                    Text(ar ? 'المنافذ المفتوحة: ${report.openPorts.join(', ')}' : 'Open ports: ${report.openPorts.join(', ')}'),
                ],
              ),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(ar ? 'إغلاق' : 'Close'))],
    ),
  );
}

/// Where the clinic manager adds, orders, checks and removes the cameras the server relays.
class ServerCameraSettingsSheet extends StatefulWidget {
  const ServerCameraSettingsSheet({super.key, required this.service});
  final ServerCameraService service;

  static Future<void> show(BuildContext context, {required ServerCameraService service}) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: ServerCameraSettingsSheet(service: service)),
      );

  @override
  State<ServerCameraSettingsSheet> createState() => _ServerCameraSettingsSheetState();
}

class _ServerCameraSettingsSheetState extends State<ServerCameraSettingsSheet> {
  ServerCameraList? _list;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run(widget.service.list));
  }

  Future<void> _run(Future<ServerCameraList> Function() action) async {
    setState(() => _busy = true);
    try {
      final list = await action();
      if (mounted) {
        setState(() {
          _list = list;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(int index, int delta) async {
    final ids = _list!.cameras.map((c) => c.id).toList();
    final to = index + delta;
    if (to < 0 || to >= ids.length) return;
    final id = ids.removeAt(index);
    ids.insert(to, id);
    await _run(() => widget.service.order(ids));
  }

  Future<void> _edit([ServerCameraInfo? camera, String? discoveredKind, String? discoveredAddress, int? discoveredPort]) async {
    final saved = await showDialog<ServerCameraList>(
      context: context,
      builder: (_) => _CameraEditor(
        service: widget.service,
        camera: camera,
        kind: discoveredKind,
        address: discoveredAddress,
        port: discoveredPort,
      ),
    );
    if (saved != null && mounted) setState(() => _list = saved);
  }

  Future<void> _delete(ServerCameraInfo camera) async {
    final ar = context.read<L10nProvider>().isArabic;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'حذف ${camera.name}؟' : 'Remove ${camera.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'حذف' : 'Remove')),
        ],
      ),
    );
    if (yes == true) await _run(() => widget.service.delete(camera.id));
  }

  Future<void> _discover() async {
    final ar = context.read<L10nProvider>().isArabic;
    final picked = await showDialog<DiscoveredServerCamera>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'البحث عن كاميرات في شبكة السيرفر' : 'Find cameras on the server network'),
        content: SizedBox(
          width: 460,
          child: FutureBuilder<List<DiscoveredServerCamera>>(
            future: widget.service.discover(arabic: ar),
            builder: (c, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(ar ? 'قد يستغرق البحث حتى 40 ثانية…' : 'This can take up to 40 seconds…'),
                ]);
              }
              if (snap.hasError) return Text(cameraErrorText(snap.error!, arabic: ar));
              final found = snap.data!;
              if (found.isEmpty) {
                return Text(ar
                    ? 'لم يُعثر على كاميرا. تأكد أن جهاز السيرفر متصل بشبكة الكاميرا نفسها.'
                    : 'No camera found. Make sure the server machine is on the same network as the camera.');
              }
              return ListView(shrinkWrap: true, children: [
                for (final d in found)
                  ListTile(
                    leading: const Icon(Icons.videocam_outlined),
                    title: Text('${d.address}:${d.port}'),
                    subtitle: Text(d.detail),
                    trailing: Text(ar ? 'إضافة' : 'Add'),
                    onTap: () => Navigator.pop(c, d),
                  ),
              ]);
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(ar ? 'إغلاق' : 'Close'))],
      ),
    );
    if (picked != null) await _edit(null, picked.kind, picked.address, picked.port);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    final cams = _list?.cameras ?? const <ServerCameraInfo>[];
    final addresses = _list?.serverAddresses ?? const <String>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(ar ? 'كاميرات السيرفر' : 'Server cameras'),
        actions: [
          IconButton(tooltip: ar ? 'بحث' : 'Find', onPressed: _busy ? null : _discover, icon: const Icon(Icons.radar)),
        ],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(ar ? 'إضافة كاميرا' : 'Add camera'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          Text(
            ar
                ? 'جهاز السيرفر (أندرويد أو ويندوز) هو الذي يتصل بالكاميرا ويمرر الصورة للمتصفح، لذا يجب أن يكون على شبكة الكاميرا. '
                    'كاميرا ANESOK تحتاج اتصال السيرفر بشبكة Wi-Fi الخاصة بها (على ويندوز يكفي محول Wi-Fi ثانٍ). '
                    'كاميرات IP تعمل بعنوان HTTP (MJPEG أو صورة JPEG).'
                : 'The server machine (Android or Windows) connects to the camera and passes the picture to the browser, so it must be on the camera network. '
                    'An ANESOK camera needs the server joined to its own Wi-Fi (on Windows a second Wi-Fi adapter works). '
                    'IP cameras work over HTTP (MJPEG or JPEG snapshot).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (addresses.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(ar ? 'عناوين السيرفر: ${addresses.join('، ')}' : 'Server addresses: ${addresses.join(', ')}',
                style: Theme.of(context).textTheme.bodySmall),
          ],
          if (_error != null)
            Padding(padding: const EdgeInsets.all(8), child: Text(cameraErrorText(_error!, arabic: ar), style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 8),
          for (var i = 0; i < cams.length; i++)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(cams[i].name + (cams[i].enabled ? '' : (ar ? ' (متوقفة)' : ' (off)'))),
                subtitle: Text('${cams[i].kind} · ${cams[i].address}${cams[i].port > 0 ? ':${cams[i].port}' : ''}${cams[i].path}'),
                onTap: () => _edit(cams[i]),
                trailing: Wrap(children: [
                  IconButton(tooltip: ar ? 'أعلى' : 'Up', onPressed: i == 0 || _busy ? null : () => _move(i, -1), icon: const Icon(Icons.arrow_upward)),
                  IconButton(
                      tooltip: ar ? 'أسفل' : 'Down',
                      onPressed: i == cams.length - 1 || _busy ? null : () => _move(i, 1),
                      icon: const Icon(Icons.arrow_downward)),
                  IconButton(
                    tooltip: ar ? 'فحص الاتصال' : 'Check connection',
                    onPressed: () => showServerCameraCheckDialog(context,
                        title: cams[i].name, run: () => widget.service.check(id: cams[i].id, arabic: ar)),
                    icon: const Icon(Icons.network_check),
                  ),
                  IconButton(tooltip: ar ? 'حذف' : 'Remove', onPressed: _busy ? null : () => _delete(cams[i]), icon: const Icon(Icons.delete_outline)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class _CameraEditor extends StatefulWidget {
  const _CameraEditor({required this.service, this.camera, this.kind, this.address, this.port});
  final ServerCameraService service;
  final ServerCameraInfo? camera;
  final String? kind;
  final String? address;
  final int? port;

  @override
  State<_CameraEditor> createState() => _CameraEditorState();
}

class _CameraEditorState extends State<_CameraEditor> {
  late final _name = TextEditingController(text: widget.camera?.name ?? '');
  late String _kind = widget.camera?.kind ?? widget.kind ?? ServerCameraInfo.kindAnesok;
  late final _address = TextEditingController(text: widget.camera?.address ?? widget.address ?? '192.168.1.1');
  late final _port = TextEditingController(text: '${widget.camera?.port ?? widget.port ?? 0}'.replaceAll(RegExp(r'^0$'), ''));
  late final _path = TextEditingController(text: widget.camera?.path ?? '');
  late final _user = TextEditingController(text: widget.camera?.username ?? '');
  final _password = TextEditingController();
  late double _fps = (widget.camera?.maxFps ?? 15).toDouble();
  late bool _enabled = widget.camera?.enabled ?? true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _address, _port, _path, _user, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  /// [forCheck]: a check needs no name, but a server older than this app still asks for one, so the
  /// address stands in for it.
  ServerCameraInfo _current({bool forCheck = false}) => ServerCameraInfo(
        id: widget.camera?.id ?? '',
        name: _name.text.trim().isEmpty && forCheck ? _address.text.trim() : _name.text.trim(),
        kind: _kind,
        address: _address.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 0,
        path: _path.text.trim(),
        username: _user.text.trim(),
        maxFps: _fps.round(),
        enabled: _enabled,
      );

  /// What stops a save, in plain words; null when the form is fine.
  String? _problem({required bool forSave, required bool ar}) {
    if (forSave && _name.text.trim().isEmpty) return ar ? 'اكتب اسماً للكاميرا، مثل «كرسي 1».' : 'Type a name for the camera, such as "Chair 1".';
    if (_address.text.trim().isEmpty) return ar ? 'اكتب عنوان الكاميرا (IP)، مثل 192.168.1.1.' : "Type the camera's address (IP), such as 192.168.1.1.";
    final port = _port.text.trim();
    if (port.isNotEmpty && _kind != ServerCameraInfo.kindAnesok) {
      final n = int.tryParse(port);
      if (n == null || n < 1 || n > 65535) return ar ? 'المنفذ يجب أن يكون رقماً بين 1 و65535.' : 'The port must be a number from 1 to 65535.';
    }
    return null;
  }

  Future<void> _save() async {
    final ar = context.read<L10nProvider>().isArabic;
    final problem = _problem(forSave: true, ar: ar);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final list = await widget.service.save(_current(), password: _password.text);
      if (mounted) Navigator.of(context).pop(list);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = cameraErrorText(e, arabic: ar);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    final http = _kind != ServerCameraInfo.kindAnesok;
    return AlertDialog(
      title: Text(widget.camera == null ? (ar ? 'إضافة كاميرا' : 'Add camera') : (ar ? 'تعديل الكاميرا' : 'Edit camera')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _name, decoration: InputDecoration(labelText: ar ? 'الاسم' : 'Name')),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _kind,
              // Long type names must shorten on a phone instead of overflowing.
              isExpanded: true,
              decoration: InputDecoration(labelText: ar ? 'النوع' : 'Type'),
              items: [
                DropdownMenuItem(value: ServerCameraInfo.kindAnesok, child: Text(ar ? 'كاميرا أسنان ANESOK (Wi-Fi)' : 'ANESOK dental camera (Wi-Fi)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: ServerCameraInfo.kindMjpeg, child: Text(ar ? 'كاميرا IP بث MJPEG' : 'IP camera, MJPEG stream', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: ServerCameraInfo.kindSnapshot, child: Text(ar ? 'كاميرا IP صورة JPEG' : 'IP camera, JPEG snapshot', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _kind = v ?? _kind),
            ),
            TextField(controller: _address, decoration: InputDecoration(labelText: ar ? 'العنوان (IP)' : 'Address (IP)')),
            if (http) ...[
              TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: ar ? 'المنفذ (فارغ = 80)' : 'Port (empty = 80)'),
              ),
              TextField(controller: _path, decoration: InputDecoration(labelText: ar ? 'المسار مثل /video' : 'Path, e.g. /video')),
              TextField(controller: _user, decoration: InputDecoration(labelText: ar ? 'اسم المستخدم' : 'Username')),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: ar ? 'كلمة المرور' : 'Password',
                  helperText: widget.camera?.hasPassword == true ? (ar ? 'اتركها فارغة للإبقاء على الحالية' : 'Leave empty to keep the current one') : null,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Text(ar ? 'أقصى إطارات/ث: ${_fps.round()}' : 'Max fps: ${_fps.round()}'),
              Expanded(child: Slider(value: _fps, min: 1, max: 30, divisions: 29, onChanged: (v) => setState(() => _fps = v))),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
              title: Text(ar ? 'مفعّلة' : 'Enabled'),
            ),
            if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
          ]),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            final problem = _problem(forSave: false, ar: ar);
            if (problem != null) {
              setState(() => _error = problem);
              return;
            }
            setState(() => _error = null);
            showServerCameraCheckDialog(context,
              title: _name.text.trim().isEmpty ? _address.text.trim() : _name.text.trim(),
              run: () => widget.service.check(camera: _current(forCheck: true), password: _password.text, arabic: ar));
          },
          icon: const Icon(Icons.network_check),
          label: Text(ar ? 'فحص' : 'Check'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(ar ? 'إلغاء' : 'Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(ar ? 'حفظ' : 'Save')),
      ],
    );
  }
}
