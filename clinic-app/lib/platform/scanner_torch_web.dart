import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// The live video track of the scanner's camera, found through the <video> element that
/// mobile_scanner puts on the page.
web.MediaStreamTrack? _scannerTrack() {
  final videos = web.document.querySelectorAll('video');
  for (var i = videos.length - 1; i >= 0; i--) {
    final node = videos.item(i);
    if (node == null || !node.isA<web.HTMLVideoElement>()) continue;
    final src = (node as web.HTMLVideoElement).srcObject;
    if (src == null || !src.isA<web.MediaStream>()) continue;
    for (final track in (src as web.MediaStream).getVideoTracks().toDart) {
      if (track.readyState == 'live') return track;
    }
  }
  return null;
}

/// Whether the camera now scanning has a flashlight the browser lets the page switch.
Future<bool> webTorchSupported() async {
  try {
    final track = _scannerTrack();
    if (track == null || !track.has('getCapabilities')) return false;
    final caps = track.getCapabilities() as JSObject;
    final torch = caps.getProperty<JSAny?>('torch'.toJS);
    return torch != null && torch.dartify() == true;
  } catch (_) {
    return false;
  }
}

/// Turns the flashlight on or off. Returns whether it worked.
Future<bool> setWebTorch(bool on) async {
  try {
    final track = _scannerTrack();
    if (track == null) return false;
    final constraints = {
      'advanced': [
        {'torch': on},
      ],
    }.jsify() as web.MediaTrackConstraints;
    await track.applyConstraints(constraints).toDart;
    return true;
  } catch (_) {
    return false;
  }
}
