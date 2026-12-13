import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Paints the newest JPEG from [frames] with an HTML `<img>` (see `jpeg_stream_view.dart`).
///
/// "Latest wins": while one picture is being decoded, newer ones replace each other and only the
/// newest is shown next, so the view never falls behind the camera.
class JpegStreamView extends StatefulWidget {
  const JpegStreamView({super.key, required this.frames});

  final Stream<Uint8List> frames;

  @override
  State<JpegStreamView> createState() => _JpegStreamViewState();
}

class _JpegStreamViewState extends State<JpegStreamView> {
  StreamSubscription<Uint8List>? _sub;
  web.HTMLImageElement? _img;
  String? _shownUrl;
  Uint8List? _pending;
  bool _busy = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.frames.listen(_onFrame);
  }

  @override
  void didUpdateWidget(covariant JpegStreamView old) {
    super.didUpdateWidget(old);
    if (old.frames != widget.frames) {
      unawaited(_sub?.cancel());
      _sub = widget.frames.listen(_onFrame);
    }
  }

  void _onFrame(Uint8List bytes) {
    if (_busy || _img == null) {
      _pending = bytes; // replaces any older waiting picture
      return;
    }
    unawaited(_show(bytes));
  }

  Future<void> _show(Uint8List bytes) async {
    _busy = true;
    try {
      final blob = web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: 'image/jpeg'));
      final url = web.URL.createObjectURL(blob);
      // Decode in a spare element first, so the visible one switches straight to a ready picture.
      final spare = web.document.createElement('img') as web.HTMLImageElement;
      spare.src = url;
      try {
        await spare.decode().toDart;
      } catch (_) {
        web.URL.revokeObjectURL(url); // a broken picture is skipped; the next one replaces it
        return;
      }
      final img = _img;
      if (_disposed || img == null) {
        web.URL.revokeObjectURL(url);
        return;
      }
      img.src = url;
      final old = _shownUrl;
      _shownUrl = url;
      if (old != null) web.URL.revokeObjectURL(old);
    } finally {
      _busy = false;
      final next = _pending;
      _pending = null;
      if (next != null && !_disposed && _img != null) unawaited(_show(next));
    }
  }

  void _created(Object element) {
    final img = element as web.HTMLImageElement;
    img.alt = '';
    img.draggable = false;
    img.style
      ..setProperty('width', '100%')
      ..setProperty('height', '100%')
      ..setProperty('object-fit', 'contain')
      ..setProperty('pointer-events', 'none')
      ..setProperty('user-select', 'none');
    _img = img;
    final waiting = _pending;
    _pending = null;
    if (waiting != null && !_busy) unawaited(_show(waiting));
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    final url = _shownUrl;
    if (url != null) web.URL.revokeObjectURL(url);
    _shownUrl = null;
    _img = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(tagName: 'img', onElementCreated: _created);
}
