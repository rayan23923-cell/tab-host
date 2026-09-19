import 'package:anesok_cam/protocol/script_runner.dart';
import 'package:anesok_cam/protocol/wire.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses every statement, ignoring comments and blank lines', () {
    final steps = parseScript('''
# experiment 1
bind 40000

udp 40000 10007 ee ff ee ff   # raw
cmd 40000 10007 0x61 5
wait 250
note hello world
''');
    expect(steps.length, 5);
    expect((steps[0] as BindStep).port, 40000);
    final raw = steps[1] as UdpStep;
    expect([raw.from, raw.to], [40000, 10007]);
    expect(raw.data, [0xEE, 0xFF, 0xEE, 0xFF]);
    expect((steps[2] as UdpStep).data, ControlPacket.build(0x61, counter: 5));
    expect((steps[3] as WaitStep).duration, const Duration(milliseconds: 250));
    expect((steps[4] as NoteStep).text, 'hello world');
  });

  test('reports the line number of a bad statement', () {
    expect(() => parseScript('bind 1\nbogus 2'), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('line 2'))));
    expect(() => parseScript('udp 1 2 zz'), throwsFormatException);
    expect(() => parseScript('udp 1 2 abc'), throwsFormatException); // odd hex digits
    expect(() => parseScript('wait'), throwsFormatException);
  });
}
