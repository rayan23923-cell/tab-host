import 'dart:async';
import 'dart:typed_data';

import 'hex.dart';
import 'probe_session.dart';
import 'wire.dart';

/// A tiny line-based script for replaying experiments against the camera without rebuilding
/// the app. One statement per line, `#` starts a comment:
///
/// ```text
/// bind <port>                              bind a UDP socket (0 = ephemeral)
/// bindrange <from> <to>                    bind every port in [from, to] (to locate where the camera sends)
/// udp <fromPort> <toPort> <hex..>          send raw bytes to the camera from a bound socket
/// cmd <fromPort> <toPort> <cmd> [counter]  send a 29-byte control packet (see ControlPacket)
/// ackhb <fromPort>                         answer camera heartbeats from this bound port (0 = stop)
/// noprobes                                stop the periodic default probes
/// wait <ms>
/// note <text>                              write a marker into the log
/// ```
sealed class ScriptStep {
  const ScriptStep(this.line);
  final int line;
}

class BindStep extends ScriptStep {
  const BindStep(super.line, this.port);
  final int port;
}

class BindRangeStep extends ScriptStep {
  const BindRangeStep(super.line, this.from, this.to);
  final int from;
  final int to;
}

class AckHeartbeatStep extends ScriptStep {
  const AckHeartbeatStep(super.line, this.fromPort);
  final int fromPort;
}

class NoProbesStep extends ScriptStep {
  const NoProbesStep(super.line);
}

class UdpStep extends ScriptStep {
  const UdpStep(super.line, this.from, this.to, this.data);
  final int from;
  final int to;
  final Uint8List data;
}

class WaitStep extends ScriptStep {
  const WaitStep(super.line, this.duration);
  final Duration duration;
}

class NoteStep extends ScriptStep {
  const NoteStep(super.line, this.text);
  final String text;
}

/// Parses [source]; throws [FormatException] naming the offending line so a typo in a script
/// never silently turns into a different packet.
List<ScriptStep> parseScript(String source) {
  final steps = <ScriptStep>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final n = i + 1;
    final text = lines[i].split('#').first.trim();
    if (text.isEmpty) continue;
    final parts = text.split(RegExp(r'\s+'));
    try {
      switch (parts[0]) {
        case 'bind':
          steps.add(BindStep(n, _int(parts, 1)));
        case 'bindrange':
          final from = _int(parts, 1), to = _int(parts, 2);
          if (to < from) throw const FormatException('bindrange: to < from');
          steps.add(BindRangeStep(n, from, to));
        case 'ackhb':
          steps.add(AckHeartbeatStep(n, _int(parts, 1)));
        case 'noprobes':
          steps.add(NoProbesStep(n));
        case 'udp':
          final data = parseHex(parts.skip(3).join(' '));
          if (data.isEmpty) throw const FormatException('udp needs at least one byte');
          steps.add(UdpStep(n, _int(parts, 1), _int(parts, 2), data));
        case 'cmd':
          final counter = parts.length > 4 ? _int(parts, 4) : 0;
          steps.add(UdpStep(n, _int(parts, 1), _int(parts, 2), ControlPacket.build(_int(parts, 3), counter: counter)));
        case 'wait':
          steps.add(WaitStep(n, Duration(milliseconds: _int(parts, 1))));
        case 'note':
          steps.add(NoteStep(n, text.substring(4).trim()));
        default:
          throw FormatException('unknown statement "${parts[0]}"');
      }
    } on FormatException catch (e) {
      throw FormatException('line $n: ${e.message}');
    }
  }
  return steps;
}

int _int(List<String> parts, int i) {
  if (i >= parts.length) throw FormatException('missing argument ${i + 1} for "${parts[0]}"');
  return int.parse(parts[i]); // accepts 10007 and 0x2717
}

Future<void> runScript(List<ScriptStep> steps, ProbeSession session) async {
  for (final step in steps) {
    switch (step) {
      case BindStep():
        await session.bindUdp(step.port);
      case BindRangeStep():
        var ok = 0;
        for (var port = step.from; port <= step.to; port++) {
          if (await session.bindUdp(port, quiet: true) != null) ok++;
        }
        session.note('bindrange ${step.from}-${step.to}: bound $ok of ${step.to - step.from + 1}');
      case AckHeartbeatStep():
        session.heartbeatReplyFrom = step.fromPort == 0 ? null : step.fromPort;
        session.note('heartbeat replies from :${step.fromPort}');
      case NoProbesStep():
        session.stopProbes();
        session.note('default probes stopped');
      case UdpStep():
        session.sendUdp(step.data, fromPort: step.from, toPort: step.to);
      case WaitStep():
        await Future<void>.delayed(step.duration);
      case NoteStep():
        session.note(step.text);
    }
  }
}
