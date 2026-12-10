import 'dart:async';

import 'package:flutter/material.dart';

import '../services/notification_service.dart';

/// Shows `NotificationService.inAppNotices` as banners at the top of every screen (wrapped in
/// from MaterialApp.builder). The web version uses these while its page is in front, and
/// whenever the browser can't show system notifications. Each banner closes by itself after a
/// few seconds; tapping it opens the same place a system notification would.
class InAppNoticeHost extends StatefulWidget {
  final Widget child;
  const InAppNoticeHost({super.key, required this.child});

  @override
  State<InAppNoticeHost> createState() => _InAppNoticeHostState();
}

class _Shown {
  _Shown(this.notice, this.key);
  final InAppNotice notice;
  final Key key;
  Timer? timer;
}

class _InAppNoticeHostState extends State<InAppNoticeHost> {
  StreamSubscription<InAppNotice>? _sub;
  final List<_Shown> _shown = [];
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _sub = NotificationService.inAppNotices.listen(_add);
  }

  void _add(InAppNotice notice) {
    if (!mounted) return;
    final item = _Shown(notice, ValueKey(_seq++));
    item.timer = Timer(const Duration(seconds: 7), () => _remove(item));
    setState(() {
      _shown.insert(0, item);
      while (_shown.length > 3) {
        _shown.removeLast().timer?.cancel();
      }
    });
  }

  void _remove(_Shown item) {
    item.timer?.cancel();
    if (!mounted) return;
    setState(() => _shown.remove(item));
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final s in _shown) {
      s.timer?.cancel();
    }
    super.dispose();
  }

  IconData _icon(String? kind) {
    switch (kind) {
      case 'message':
        return Icons.chat_bubble_rounded;
      case 'case_shared':
        return Icons.folder_shared_rounded;
      case 'queue_called':
        return Icons.campaign_rounded;
      case 'lab_request':
        return Icons.science_rounded;
      case 'xray_request':
        return Icons.medical_information_rounded;
      case 'pharmacy_request':
        return Icons.local_pharmacy_rounded;
      case 'result_ready':
        return Icons.task_alt_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        widget.child,
        if (_shown.isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in _shown)
                          Padding(
                            key: item.key,
                            padding: const EdgeInsets.only(bottom: 8),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              builder: (context, t, child) => Opacity(
                                opacity: t,
                                child: Transform.translate(offset: Offset(0, (1 - t) * -16), child: child),
                              ),
                              child: Dismissible(
                                key: item.key,
                                onDismissed: (_) => _remove(item),
                                child: Material(
                                  elevation: 6,
                                  color: scheme.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(16),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () {
                                      _remove(item);
                                      NotificationService.openPayload(item.notice.payload);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          CircleAvatar(
                                            radius: 18,
                                            backgroundColor: scheme.primaryContainer,
                                            child: Icon(_icon(item.notice.kind), size: 20, color: scheme.onPrimaryContainer),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  item.notice.title,
                                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                if (item.notice.body.isNotEmpty) ...[
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    item.notice.body,
                                                    style: Theme.of(context).textTheme.bodyMedium,
                                                    maxLines: 3,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            icon: const Icon(Icons.close_rounded, size: 18),
                                            onPressed: () => _remove(item),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
