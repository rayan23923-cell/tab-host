import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../widgets/anesok_live_frame_view.dart';

/// Paints the newest JPEG from [frames] (see `jpeg_stream_view.dart`).
class JpegStreamView extends StatelessWidget {
  const JpegStreamView({super.key, required this.frames});

  final Stream<Uint8List> frames;

  @override
  Widget build(BuildContext context) => LiveFrameView(frames: frames);
}
