import 'dart:io';
import 'dart:typed_data';

import 'probe_session.dart';

/// Appends received datagrams to a file so a whole burst of video can be analysed offline
/// (logcat truncates payloads). Record layout, all little-endian:
///   u32 ms-since-start | u16 local port | u16 remote port | u16 length | bytes
/// Stops writing after [maxBytes] so a forgotten recorder cannot fill the tablet.
class RxRecorder {
  RxRecorder(this.file, {this.maxBytes = 40 * 1024 * 1024}) : _sink = file.openWrite(), _t0 = DateTime.now();

  final File file;
  final int maxBytes;
  final IOSink _sink;
  final DateTime _t0;
  int _written = 0;

  int get bytesWritten => _written;

  void add(ProbeEvent e) {
    final data = e.data;
    if (e.kind != ProbeEventKind.rx || data == null || e.localPort == null || _written >= maxBytes) return;
    final head = ByteData(10)
      ..setUint32(0, e.at.difference(_t0).inMilliseconds, Endian.little)
      ..setUint16(4, e.localPort!, Endian.little)
      ..setUint16(6, e.remotePort ?? 0, Endian.little)
      ..setUint16(8, data.length, Endian.little);
    _sink
      ..add(head.buffer.asUint8List())
      ..add(data);
    _written += 10 + data.length;
  }

  Future<void> close() => _sink.close();
}
