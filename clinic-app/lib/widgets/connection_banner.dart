import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/l10n_provider.dart';
import '../services/connection_monitor.dart';

/// Wraps every screen (from MaterialApp.builder) with a strip that says when the clinic server
/// can't be reached, that the app keeps working on saved data, and when it will retry.
class ConnectionBannerHost extends StatelessWidget {
  final Widget child;
  const ConnectionBannerHost({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: ConnectionMonitor.instance,
      child: Consumer<ConnectionMonitor>(
        builder: (context, monitor, _) {
          final show = monitor.state == ServerConnection.offline || monitor.state == ServerConnection.reconnecting;
          return Column(children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              child: show ? _Strip(monitor: monitor) : const _BackOnline(),
            ),
            Expanded(
              child: show ? MediaQuery.removePadding(context: context, removeTop: true, child: child) : child,
            ),
          ]);
        },
      ),
    );
  }
}

class _Strip extends StatefulWidget {
  final ConnectionMonitor monitor;
  const _Strip({required this.monitor});

  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.watch<L10nProvider>().isArabic;
    final m = widget.monitor;
    final reconnecting = m.state == ServerConnection.reconnecting;
    final secs = m.nextRetry == null ? 0 : m.nextRetry!.difference(DateTime.now()).inSeconds.clamp(0, 999);
    final line = reconnecting
        ? (ar ? 'جارٍ إعادة الاتصال بالسيرفر…' : 'Reconnecting to the server…')
        : (ar ? 'لا اتصال بالسيرفر · محاولة بعد $secs ث' : 'No server connection · retrying in ${secs}s');
    return Material(
      color: Colors.blueGrey.shade800,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(children: [
            reconnecting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.cloud_off, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(line, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                  ar ? 'تعمل على البيانات المحفوظة، والعمليات تُرسل عند عودة الاتصال' : 'Working on saved data; changes are sent when it is back',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ]),
            ),
            TextButton(
              onPressed: reconnecting ? null : m.checkNow,
              child: Text(ar ? 'أعد الآن' : 'Retry', style: const TextStyle(color: Colors.white)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A short green note after the connection comes back.
class _BackOnline extends StatefulWidget {
  const _BackOnline();

  @override
  State<_BackOnline> createState() => _BackOnlineState();
}

class _BackOnlineState extends State<_BackOnline> {
  StreamSubscription? _sub;
  bool _visible = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _sub = ConnectionMonitor.instance.onReconnected.listen((_) {
      if (!mounted) return;
      setState(() => _visible = true);
      _hide?.cancel();
      _hide = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _visible = false);
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox(width: double.infinity);
    final ar = context.watch<L10nProvider>().isArabic;
    final moved = ConnectionMonitor.instance.movedTo;
    return Material(
      color: Colors.green.shade700,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(children: [
            const Icon(Icons.cloud_done, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                moved != null
                    ? (ar ? 'عاد الاتصال. السيرفر انتقل إلى $moved' : 'Back online. The server moved to $moved')
                    : (ar ? 'عاد الاتصال بالسيرفر' : 'Back online'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
