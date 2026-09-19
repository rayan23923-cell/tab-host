import 'dart:typed_data';

/// Space-separated lowercase hex, truncated to [max] bytes with a "(+N)" suffix.
String toHex(List<int> bytes, {int max = 64}) {
  final shown = bytes.take(max).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
  return bytes.length > max ? '$shown …(+${bytes.length - max})' : shown;
}

/// Parses "23 36 00", "2336 00" or "0x23,0x36" style input. Whitespace, commas, colons and
/// dashes are separators and an optional `0x` prefix is allowed per token; ANY other character is
/// an error, as is an odd number of digits, because silently dropping input would make the tool
/// send a different packet than the one that was typed.
Uint8List parseHex(String input) {
  final digits = StringBuffer();
  for (final token in input.split(RegExp(r'[\s,:;-]+'))) {
    if (token.isEmpty) continue;
    final body = RegExp(r'^0[xX]').hasMatch(token) ? token.substring(2) : token;
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(body)) {
      throw FormatException('Not a hex token: "$token"', input);
    }
    digits.write(body);
  }
  final clean = digits.toString();
  if (clean.length.isOdd) {
    throw FormatException('Odd number of hex digits (${clean.length})', input);
  }
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}
