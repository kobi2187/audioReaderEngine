import 'dart:typed_data';

/// Reads the first MPEG audio frame header (after an optional ID3v2 tag).
class Mp3Info {
  Mp3Info(this.version, this.layer, this.bitrateKbps, this.sampleRate, this.mono);
  final double version; // 1, 2 or 2.5
  final int layer;
  final int bitrateKbps;
  final int sampleRate;
  final bool mono;

  static const _v1l3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
  static const _v2l3 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
  static final _rates = <double, List<int>>{
    1.0: [44100, 48000, 32000],
    2.0: [22050, 24000, 16000],
    2.5: [11025, 12000, 8000],
  };

  static Mp3Info? parse(Uint8List b) {
    var i = 0;
    if (b.length > 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
      // ID3v2: 10-byte header + syncsafe size
      i = 10 + ((b[6] & 0x7f) << 21 | (b[7] & 0x7f) << 14 | (b[8] & 0x7f) << 7 | (b[9] & 0x7f));
    }
    for (; i + 4 <= b.length; i++) {
      if (b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) continue;
      final v = (b[i + 1] >> 3) & 3; // 0: 2.5, 2: 2, 3: 1
      final layerBits = (b[i + 1] >> 1) & 3; // 1: layer III
      final br = (b[i + 2] >> 4) & 0xF;
      final sr = (b[i + 2] >> 2) & 3;
      if (v == 1 || layerBits != 1 || br == 0 || br == 15 || sr == 3) continue;
      final version = v == 3
          ? 1.0
          : v == 2
              ? 2.0
              : 2.5;
      final kbps = (version == 1.0 ? _v1l3 : _v2l3)[br];
      return Mp3Info(version, 3, kbps, _rates[version]![sr], ((b[i + 3] >> 6) & 3) == 3);
    }
    return null;
  }
}

/// Result of walking every frame of an mp3 (mirror of server/src/mp3check.nim).
class Mp3Check {
  Mp3Check._(this.ok, this.reason, this.frames, this.sampleRate, this.durationMs);
  final bool ok;
  final String reason;
  final int frames;
  final int sampleRate;
  final int durationMs;

  static Mp3Check _bad(String why) => Mp3Check._(false, why, 0, 0, 0);

  /// Every byte between an optional ID3v2 tag and an optional ID3v1 tag must be a whole
  /// MPEG layer III frame, all with the same sample rate and channel mode. The platform
  /// refuses uploads that fail this, so check before queueing and after downloading.
  static Mp3Check of(Uint8List b, {int minFrames = 3, int maxMs = 15 * 60000}) {
    var i = 0;
    if (b.length >= 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
      i = 10 + ((b[6] & 0x7f) << 21 | (b[7] & 0x7f) << 14 | (b[8] & 0x7f) << 7 | (b[9] & 0x7f));
      if (b[5] & 0x10 != 0) i += 10;
      if (i > b.length) return _bad('truncated ID3 tag');
    }
    var stop = b.length;
    if (stop - i >= 128 && b[stop - 128] == 0x54 && b[stop - 127] == 0x41 && b[stop - 126] == 0x47) {
      stop -= 128;
    }
    var rate = 0, mode = -1, samples = 0, frames = 0;
    while (i < stop) {
      if (stop - i < 4) return _bad('trailing garbage at byte $i');
      final h1 = b[i + 1], h2 = b[i + 2], h3 = b[i + 3];
      if (b[i] != 0xFF || (h1 & 0xE0) != 0xE0) return _bad('lost frame sync at byte $i');
      final v = (h1 >> 3) & 3, layer = (h1 >> 1) & 3;
      final bri = (h2 >> 4) & 0xF, sri = (h2 >> 2) & 3;
      if (v == 1 || layer != 1) return _bad('not MPEG layer III at byte $i');
      if (bri == 0 || bri == 15 || sri == 3) return _bad('bad frame header at byte $i');
      final version = v == 3
          ? 1.0
          : v == 2
              ? 2.0
              : 2.5;
      final sr = Mp3Info._rates[version]![sri];
      final kbps = (v == 3 ? Mp3Info._v1l3 : Mp3Info._v2l3)[bri];
      final spf = v == 3 ? 1152 : 576;
      final size = (spf ~/ 8) * kbps * 1000 ~/ sr + ((h2 >> 1) & 1);
      if (i + size > stop) return _bad('truncated frame at byte $i');
      if (rate == 0) {
        rate = sr;
      } else if (sr != rate) {
        return _bad('sample rate changes at byte $i');
      }
      final m = (h3 >> 6) & 3;
      if (mode == -1) {
        mode = m;
      } else if (m != mode) {
        return _bad('channel mode changes at byte $i');
      }
      samples += spf;
      frames++;
      i += size;
    }
    if (frames < minFrames) return _bad('too short: $frames frames');
    final ms = samples * 1000 ~/ rate;
    if (ms > maxMs) return _bad('too long');
    return Mp3Check._(true, '', frames, rate, ms);
  }
}
