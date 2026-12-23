import 'dart:math';
import 'dart:typed_data';

/// Lossless loudness change of an mp3 (MPEG-1/2/2.5 layer III), the way mp3gain does it: every
/// granule's `global_gain` (the decoder's overall scale, 2^(1/4) = 1.5 dB per step) moves by
/// the same number of steps. Nothing is decoded or encoded: the audio stays bit for bit the
/// same, only louder or quieter, and it takes milliseconds for an hour of audio.
///
/// Used to bring LibriVox recordings to the loudness of everything else the app plays
/// (lib/services/speech.dart levels Kokoro's to [targetLufs]).
const double gainStepDb = 1.5;

/// How many steps take a recording measured at [lufs] (sample peak [peakDb]) to [targetLufs]:
/// quieter recordings are raised only as far as their peaks allow (under [maxPeakDb]);
/// louder ones are lowered all the way.
int gainSteps(double lufs, double peakDb, {double targetLufs = -18, double maxPeakDb = -1.5}) {
  if (lufs.isNaN || lufs.isInfinite) return 0; // silence: nothing to level
  var steps = ((targetLufs - lufs) / gainStepDb).round();
  if (steps > 0 && peakDb.isFinite) steps = min(steps, max(0, ((maxPeakDb - peakDb) / gainStepDb).floor()));
  return steps;
}

/// Moves every granule's global_gain in [b] by [steps] (in place). Frames whose header doesn't
/// parse are skipped byte by byte until the next one, the Xing/Info frame is left alone (its
/// LAME tag has a checksum over it), and frames with a CRC get a new one. Returns the number
/// of audio frames changed.
int applyMp3Gain(Uint8List b, int steps) {
  if (steps == 0) return 0;
  var i = 0;
  if (b.length >= 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
    i = 10 + ((b[6] & 0x7f) << 21 | (b[7] & 0x7f) << 14 | (b[8] & 0x7f) << 7 | (b[9] & 0x7f));
    if (b[5] & 0x10 != 0) i += 10;
  }
  var stop = b.length;
  if (stop - i >= 128 && b[stop - 128] == 0x54 && b[stop - 127] == 0x41 && b[stop - 126] == 0x47) stop -= 128;
  var changed = 0;
  var first = true;
  while (i + 4 <= stop) {
    final f = _frame(b, i, stop);
    if (f == null) {
      i++;
      continue;
    }
    if (!(first && _isInfoFrame(b, f))) {
      for (final bit in f.gainBits) {
        final at = f.side * 8 + bit;
        _put8(b, at, (_get8(b, at) + steps).clamp(0, 255));
      }
      if (f.crc) {
        final c = _crc16([b[i + 2], b[i + 3], ...b.sublist(f.side, f.side + f.sideLength)]);
        b[i + 4] = c >> 8;
        b[i + 5] = c & 0xff;
      }
      changed++;
    }
    first = false;
    i += f.size;
  }
  return changed;
}

class _Frame {
  _Frame(this.size, this.side, this.sideLength, this.crc, this.gainBits);
  final int size;
  final int side; // byte offset of the side information
  final int sideLength;
  final bool crc;
  final List<int> gainBits; // bit offsets of each global_gain within the side information
}

const _v1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const _v2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
const _rates = {
  3: [44100, 48000, 32000], // MPEG-1
  2: [22050, 24000, 16000], // MPEG-2
  0: [11025, 12000, 8000], // MPEG-2.5
};

_Frame? _frame(Uint8List b, int i, int stop) {
  if (b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) return null;
  final v = (b[i + 1] >> 3) & 3, layer = (b[i + 1] >> 1) & 3;
  final bri = (b[i + 2] >> 4) & 0xF, sri = (b[i + 2] >> 2) & 3;
  if (v == 1 || layer != 1 || bri == 0 || bri == 15 || sri == 3) return null;
  final mpeg1 = v == 3;
  final rate = _rates[v]![sri];
  final kbps = (mpeg1 ? _v1 : _v2)[bri];
  final size = (mpeg1 ? 144 : 72) * kbps * 1000 ~/ rate + ((b[i + 2] >> 1) & 1);
  final mono = ((b[i + 3] >> 6) & 3) == 3;
  final crc = (b[i + 1] & 1) == 0;
  final channels = mono ? 1 : 2;
  final side = i + 4 + (crc ? 2 : 0);
  final sideLength = mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17);
  if (i + size > stop || side + sideLength > i + size) return null;
  final bits = <int>[];
  if (mpeg1) {
    // main_data_begin 9, private bits 5|3, scfsi 4 per channel; then per granule and channel
    // 59 bits: part2_3_length 12, big_values 9, global_gain 8, ...
    final start = 9 + (mono ? 5 : 3) + 4 * channels;
    for (var g = 0; g < 2; g++) {
      for (var c = 0; c < channels; c++) {
        bits.add(start + (g * channels + c) * 59 + 21);
      }
    }
  } else {
    // main_data_begin 8, private bits 1|2; one granule, 63 bits per channel
    final start = 8 + (mono ? 1 : 2);
    for (var c = 0; c < channels; c++) {
      bits.add(start + c * 63 + 21);
    }
  }
  return _Frame(size, side, sideLength, crc, bits);
}

/// The first frame of a LAME/Xing file carries "Xing" or "Info" right after its side information.
bool _isInfoFrame(Uint8List b, _Frame f) {
  final at = f.side + f.sideLength;
  if (at + 4 > b.length) return false;
  final tag = String.fromCharCodes(b.sublist(at, at + 4));
  return tag == 'Xing' || tag == 'Info';
}

int _get8(Uint8List b, int bit) {
  final byte = bit >> 3, shift = bit & 7;
  final word = (b[byte] << 8) | b[byte + 1];
  return (word >> (8 - shift)) & 0xff;
}

void _put8(Uint8List b, int bit, int value) {
  final byte = bit >> 3, shift = bit & 7;
  final word = (b[byte] << 8) | b[byte + 1];
  final mask = 0xff << (8 - shift);
  final next = (word & ~mask & 0xffff) | (value << (8 - shift));
  b[byte] = next >> 8;
  b[byte + 1] = next & 0xff;
}

/// MPEG audio's CRC-16 (polynomial 0x8005, start 0xFFFF): header bytes 2-3 and the side information.
int mp3Crc16(List<int> bytes) => _crc16(bytes);

int _crc16(List<int> bytes) {
  var crc = 0xFFFF;
  for (final byte in bytes) {
    crc ^= byte << 8;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x8005) & 0xFFFF : (crc << 1) & 0xFFFF;
    }
  }
  return crc;
}

/// Reads ffmpeg's `ebur128` summary (integrated loudness, and the sample peak when asked for):
/// `I: -20.1 LUFS` ... `Peak: -4.0 dBFS`. Peak is -inf for silence.
({double lufs, double peakDb}) parseEbur128(String log) {
  final summary = log.lastIndexOf('Summary:');
  if (summary < 0) throw const FormatException('no ebur128 summary');
  final tail = log.substring(summary);
  double read(String label, String unit) {
    final m = RegExp('$label:\\s+(-?inf|-?[0-9.]+)\\s+$unit').firstMatch(tail);
    if (m == null) throw FormatException('no $label in the ebur128 summary');
    final v = m[1]!;
    return v.endsWith('inf') ? double.negativeInfinity : double.parse(v);
  }

  return (lufs: read('I', 'LUFS'), peakDb: tail.contains('Peak:') ? read('Peak', 'dBFS') : double.nan);
}
