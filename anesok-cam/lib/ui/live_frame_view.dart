import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Paints the newest JPEG frame from [frames].
///
/// Two things keep a 30 fps stream smooth:
///  * only this widget rebuilds when a frame arrives, not the screen around it;
///  * frames are decoded one at a time and if several arrive while one is decoding, only the newest is
///    kept ("latest wins"), so decoding can never fall behind and add delay.
class LiveFrameView extends StatefulWidget {
  const LiveFrameView({super.key, required this.frames, this.placeholder = const SizedBox.shrink()});

  final Stream<Uint8List> frames;

  /// Shown until the first frame has been decoded.
  final Widget placeholder;

  @override
  State<LiveFrameView> createState() => _LiveFrameViewState();
}

class _LiveFrameViewState extends State<LiveFrameView> {
  StreamSubscription<Uint8List>? _sub;
  ui.Image? _image;
  bool _decoding = false;
  Uint8List? _pending;

  @override
  void initState() {
    super.initState();
    _sub = widget.frames.listen(_onFrame);
  }

  @override
  void didUpdateWidget(covariant LiveFrameView old) {
    super.didUpdateWidget(old);
    if (old.frames != widget.frames) {
      unawaited(_sub?.cancel());
      _sub = widget.frames.listen(_onFrame);
    }
  }

  void _onFrame(Uint8List bytes) {
    if (_decoding) {
      _pending = bytes; // replaces any older waiting frame
      return;
    }
    unawaited(_decode(bytes));
  }

  Future<void> _decode(Uint8List bytes) async {
    _decoding = true;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      final old = _image;
      setState(() => _image = frame.image);
      // The render object may still paint the old image once more, so free it only after this frame.
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    } catch (_) {
      // A corrupt frame is skipped; the next one replaces it.
    } finally {
      _decoding = false;
      final next = _pending;
      _pending = null;
      if (next != null && mounted) unawaited(_decode(next));
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return widget.placeholder;
    return RawImage(image: image, fit: BoxFit.contain);
  }
}
