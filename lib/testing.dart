/// Helpers for the apps' tests.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A tiny mp3 that passes the frame walk ([Mp3Check]): an ID3 tag carrying [tag] (so files differ),
/// then [frames] MPEG-2 layer III frames of silence.
Uint8List fakeMp3(String tag, {int frames = 5}) {
  final t = utf8.encode(tag);
  final frame = Uint8List(384)..setAll(0, [0xFF, 0xF3, 0xC4, 0xC4]);
  return Uint8List.fromList([
    0x49, 0x44, 0x33, 3, 0, 0, //
    (t.length >> 21) & 0x7f, (t.length >> 14) & 0x7f, (t.length >> 7) & 0x7f, t.length & 0x7f,
    ...t,
    for (var i = 0; i < frames; i++) ...frame,
  ]);
}
