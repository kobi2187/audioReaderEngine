import 'dart:math';
import 'dart:typed_data';
import 'engine_config.dart';

/// What the voice is given, and what is done to what it says, before it becomes a paragraph's mp3.
/// Pure Dart (the app's synthesis isolate and the CLI share it).

/// The text as handed to the voice (the paragraph's own text, its hash and what the reader shows
/// stay as they are).
///
/// * Marks after a paragraph's last word ("…talking!”", "(see below)") are dropped: Kokoro answers
///   a closing quote or bracket at the very end with a burst of static and an abrupt cut (measured:
///   24 of 28 such paragraphs of Alice; none without one). They're silent anyway.
/// * Invisible characters (soft hyphens, zero-width spaces, byte-order marks) go; no-break
///   spaces become spaces.
String speakable(String text) {
  final t = text.replaceAll(_invisible, '').replaceAll(_noBreakSpace, ' ').replaceFirst(_trailingClosers, '').trim();
  return t.isEmpty ? text.trim() : t;
}

final _invisible = RegExp('[\u00AD\u200B\u200C\u200D\u2060\uFEFF]');
final _noBreakSpace = RegExp('[\u00A0\u2007\u202F]');
final _trailingClosers = RegExp('[\\s"\'\u201D\u2019\u00BB\u203A)\\]}]+\$');

/// Every sentence at the same loudness, whatever the voice did: the speech evened out first
/// ([ratio], see [_compress]), then integrated loudness (ITU-R BS.1770-4, as LUFS) brought to
/// [target], peaks held under [peakDb] by a look-ahead limiter, and a short fade at both ends so
/// sentences join without clicks. [ratio] 1: no compression.
///
/// -18 LUFS is spoken-word loudness for phones and earbuds, and keeps the audio within audiobook
/// mastering norms (RMS -23..-18 dB, peaks under -3 dB with [peakDb] -3.5 there; ours: -1.5).
Float32List levelSpeech(Float32List samples, int rate,
    {double target = EngineConfig.loudnessLufs,
    double peakDb = EngineConfig.maxPeakDb,
    double ratio = 3,
    double above = -2}) {
  if (samples.isEmpty) return samples;
  final out = Float32List.fromList(samples);
  _compress(out, rate, ratio: ratio, above: above);
  final lufs = loudness(out, rate);
  if (lufs.isFinite) {
    final gain = pow(10, (target - lufs) / 20).toDouble();
    for (var i = 0; i < out.length; i++) {
      out[i] *= gain;
    }
  }
  _limit(out, rate, pow(10, peakDb / 20).toDouble());
  _fade(out, rate);
  return out;
}

/// Evens out the speech inside a clip, as audiobook mastering does: where the short-term level
/// (K-weighted, 50 ms) is more than [above] dB over the clip's own loudness, it is brought down
/// by [ratio] (3: 6 dB over becomes 2 dB over). Gain falls in 5 ms and recovers in 120 ms.
///
/// Without it a long sentence, levelled as a whole, keeps its loud stressed words and its quiet
/// trailing ends, while a short one ("Thank you.", "(Applause)") is all stressed word: at the same
/// integrated loudness, short sentences sounded louder than the long ones around them.
void _compress(Float32List x, int rate, {required double ratio, required double above}) {
  if (ratio <= 1) return;
  final ref = loudness(x, rate);
  if (!ref.isFinite) return;
  final y = _kWeight(x, rate);
  final hop = max(1, (0.01 * rate).round()), win = max(1, (0.05 * rate).round());
  final frames = (x.length + hop - 1) ~/ hop;
  // the gain (dB) each 10 ms frame wants, from the level of the 50 ms around it
  final want = Float64List(frames);
  final threshold = ref + above;
  for (var f = 0; f < frames; f++) {
    final c = f * hop + hop ~/ 2;
    final from = max(0, c - win ~/ 2), to = min(y.length, from + win);
    final ms = _meanSquare(y, from, to - from);
    if (ms <= 0) continue;
    final level = -0.691 + 10 * log(ms) / ln10;
    if (level > threshold) want[f] = -(level - threshold) * (1 - 1 / ratio);
  }
  // falls fast (5 ms), recovers slowly (120 ms); looks one frame ahead so a word's onset isn't missed
  final attack = exp(-0.01 / 0.005), release = exp(-0.01 / 0.12);
  final gain = Float64List(frames);
  var g = 0.0;
  for (var f = 0; f < frames; f++) {
    final w = min(want[f], f + 1 < frames ? want[f + 1] : 0.0);
    g = w < g ? w + (g - w) * attack : w + (g - w) * release;
    gain[f] = g;
  }
  // per sample, between frame centres
  for (var i = 0; i < x.length; i++) {
    final pos = (i - hop / 2) / hop;
    final f0 = pos.floor().clamp(0, frames - 1), f1 = (f0 + 1).clamp(0, frames - 1);
    final t = (pos - f0).clamp(0.0, 1.0);
    final db = gain[f0] + (gain[f1] - gain[f0]) * t;
    x[i] *= pow(10, db / 20).toDouble();
  }
}

/// Integrated loudness of mono [x] in LUFS (BS.1770-4: K-weighting, 400 ms blocks overlapping by
/// 75 %, absolute gate -70 LUFS, relative gate -10 LU). Shorter than a block: the whole clip.
/// -infinity for silence.
double loudness(Float32List x, int rate) {
  final y = _kWeight(x, rate);
  final block = (0.4 * rate).round(), hop = (0.1 * rate).round();
  final energies = <double>[];
  if (y.length < block) {
    energies.add(_meanSquare(y, 0, y.length));
  } else {
    for (var s = 0; s + block <= y.length; s += hop) {
      energies.add(_meanSquare(y, s, block));
    }
  }
  double lk(double z) => -0.691 + 10 * log(z) / ln10;
  final abs = energies.where((z) => z > 0 && lk(z) > -70).toList();
  if (abs.isEmpty) return double.negativeInfinity;
  final relGate = lk(abs.reduce((a, b) => a + b) / abs.length) - 10;
  final gated = abs.where((z) => lk(z) > relGate).toList();
  return lk(gated.reduce((a, b) => a + b) / gated.length);
}

double _meanSquare(Float64List y, int from, int n) {
  var s = 0.0;
  for (var i = from; i < from + n; i++) {
    s += y[i] * y[i];
  }
  return n == 0 ? 0 : s / n;
}

/// The K-weighting filter of BS.1770 at any sample rate: a high shelf (+4 dB above ~1.7 kHz, the
/// head) then a high-pass (the RLB curve). Coefficients from the analogue prototypes, as in
/// libebur128, so 48 kHz gives the standard's published ones.
Float64List _kWeight(Float32List x, int rate) {
  // high shelf
  var f0 = 1681.974450955533, g = 3.999843853973347, q = 0.7071752369554196;
  var k = tan(pi * f0 / rate);
  final vh = pow(10, g / 20).toDouble(), vb = pow(vh, 0.4996667741545416).toDouble();
  var a0 = 1 + k / q + k * k;
  final b = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0];
  final a = [2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0];
  // high-pass
  f0 = 38.13547087602444;
  q = 0.5003270373238773;
  k = tan(pi * f0 / rate);
  a0 = 1 + k / q + k * k;
  final b2 = [1.0, -2.0, 1.0];
  final a2 = [2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0];

  final out = Float64List(x.length);
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0; // stage 1
  var u1 = 0.0, u2 = 0.0, v1 = 0.0, v2 = 0.0; // stage 2
  for (var i = 0; i < x.length; i++) {
    final x0 = x[i].toDouble();
    final y0 = b[0] * x0 + b[1] * x1 + b[2] * x2 - a[0] * y1 - a[1] * y2;
    x2 = x1;
    x1 = x0;
    y2 = y1;
    y1 = y0;
    final v0 = b2[0] * y0 + b2[1] * u1 + b2[2] * u2 - a2[0] * v1 - a2[1] * v2;
    u2 = u1;
    u1 = y0;
    v2 = v1;
    v1 = v0;
    out[i] = v0;
  }
  return out;
}

/// Holds every sample under [ceiling]: the gain dips ahead of a peak (5 ms look-ahead, so no
/// clipping and no click) and recovers over ~80 ms. Speech that is already under it is untouched.
void _limit(Float32List x, int rate, double ceiling) {
  var peak = 0.0;
  for (final s in x) {
    if (s.abs() > peak) peak = s.abs();
  }
  if (peak <= ceiling) return;
  final ahead = max(1, (0.005 * rate).round());
  // the gain each sample needs, then the smallest over the look-ahead window
  final need = Float64List(x.length);
  for (var i = 0; i < x.length; i++) {
    final a = x[i].abs();
    need[i] = a > ceiling ? ceiling / a : 1.0;
  }
  final release = exp(-1 / (0.08 * rate));
  var gain = 1.0;
  final win = <int>[]; // indexes of a sliding-window minimum over [i, i + ahead]
  var next = 0;
  for (var i = 0; i < x.length; i++) {
    while (next < x.length && next <= i + ahead) {
      while (win.isNotEmpty && need[win.last] >= need[next]) {
        win.removeLast();
      }
      win.add(next++);
    }
    while (win.first < i) {
      win.removeAt(0);
    }
    final want = need[win.first];
    // fall at once to what the window needs (the window started falling 5 ms ago), rise slowly
    gain = want < gain ? want : want - (want - gain) * release;
    x[i] = (x[i] * gain).clamp(-ceiling, ceiling);
  }
}

/// 5 ms in, 15 ms out (raised cosine): no click where a paragraph starts or stops.
void _fade(Float32List x, int rate) {
  final fin = min(x.length, (0.005 * rate).round()), fout = min(x.length, (0.015 * rate).round());
  for (var i = 0; i < fin; i++) {
    x[i] *= 0.5 - 0.5 * cos(pi * i / fin);
  }
  for (var i = 0; i < fout; i++) {
    x[x.length - 1 - i] *= 0.5 - 0.5 * cos(pi * i / fout);
  }
}
