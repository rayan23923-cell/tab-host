import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/l10n_provider.dart';
import 'anesok_live_camera_tab.dart';
import 'server_camera_live_tab.dart';

/// The patient's "Live camera" sub-tab.
///
/// In the browser it always shows the cameras the clinic server relays, because a browser can't
/// speak the camera's own UDP protocol. On a phone, tablet or PC the doctor can choose between the
/// camera directly (this device on the camera's Wi-Fi) and the server's cameras; the choice is kept.
class LiveCameraTab extends StatefulWidget {
  const LiveCameraTab({super.key, required this.patientId, required this.active});
  final String patientId;
  final bool active;

  static const prefKey = 'live_camera_source';

  @override
  State<LiveCameraTab> createState() => _LiveCameraTabState();
}

class _LiveCameraTabState extends State<LiveCameraTab> {
  bool _server = kIsWeb;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      SharedPreferences.getInstance().then((p) {
        if (mounted) setState(() => _server = p.getString(LiveCameraTab.prefKey) == 'server');
      });
    }
  }

  Future<void> _choose(bool server) async {
    setState(() => _server = server);
    final p = await SharedPreferences.getInstance();
    await p.setString(LiveCameraTab.prefKey, server ? 'server' : 'direct');
  }

  @override
  Widget build(BuildContext context) {
    final body = _server
        ? ServerCameraLiveTab(patientId: widget.patientId, active: widget.active)
        : AnesokLiveCameraTab(patientId: widget.patientId, active: widget.active);
    if (kIsWeb) return body;
    final ar = context.watch<L10nProvider>().isArabic;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, icon: const Icon(Icons.wifi), label: Text(ar ? 'الكاميرا مباشرة' : 'Camera directly')),
              ButtonSegment(value: true, icon: const Icon(Icons.dns_outlined), label: Text(ar ? 'كاميرات السيرفر' : 'Server cameras')),
            ],
            selected: {_server},
            onSelectionChanged: (s) => _choose(s.first),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}
