import 'dart:typed_data';

/// Reassembles JPEG frames from an arbitrary byte stream (TCP chunks or UDP fragments).
///
/// Looks for SOI (FF D8) … EOI (FF D9). Bytes before the first SOI are discarded, and a new
/// SOI while a frame is open restarts it (the previous one was truncated by packet loss).
/// The buffer is capped so a stream that never produces an EOI cannot grow without bound.
class JpegAssembler {
  JpegAssembler({this.maxFrameBytes = 4 * 1024 * 1024});

  final int maxFrameBytes;
  final _buf = BytesBuilder(copy: false);
  bool _inFrame = false;
  int _prev = -1;

  /// Feeds [chunk]; returns every complete frame finished by it (usually 0 or 1).
  List<Uint8List> feed(Uint8List chunk) {
    final frames = <Uint8List>[];
    for (final b in chunk) {
      if (!_inFrame) {
        if (_prev == 0xFF && b == 0xD8) {
          _inFrame = true;
          _buf
            ..clear()
            ..addByte(0xFF)
            ..addByte(0xD8);
        }
      } else {
        if (_prev == 0xFF && b == 0xD8 && _buf.length > 2) {
          // Restart: previous frame never got its EOI.
          _buf
            ..clear()
            ..addByte(0xFF)
            ..addByte(0xD8);
        } else {
          _buf.addByte(b);
          if (_prev == 0xFF && b == 0xD9) {
            frames.add(_buf.takeBytes());
            _inFrame = false;
          } else if (_buf.length > maxFrameBytes) {
            _buf.clear();
            _inFrame = false;
          }
        }
      }
      _prev = b;
    }
    return frames;
  }

  void reset() {
    _buf.clear();
    _inFrame = false;
    _prev = -1;
  }
}
