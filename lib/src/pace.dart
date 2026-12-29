import 'dart:math';
import 'dart:typed_data';

/// One speaking rate for every sentence, short or long: how long a voice takes over a sentence,
/// and the speed to make it again with when it came out noticeably faster or slower than that.
/// Pure Dart (the synthesis isolate and the CLI share it).
///
/// A voice's usual length for a sentence is fitted over many sentences of prose:
/// `seconds = perLetter * letters + perPause * pauses + perSentence` (pauses: commas, semicolons,
/// colons, dashes), by tool/calibrate_pace.dart. For Kokoro's Isabella, over 150 sentences of
/// Alice in Wonderland: 57 ms a letter, 55 ms a pause, 288 ms a sentence. Sentences of every
/// length come out at that rate on average (short ones aren't slower, long ones aren't faster),
/// but one by one only 80 % of them within 10 % of it; made again at [speedFor] (20 % of them),
/// 97 %.
///
/// It is fixed, not averaged as the app goes: the same sentence must come out the same on every
/// phone (audio is shared by hash).
class Pace {
  const Pace({
    required this.perLetter,
    required this.perPause,
    required this.perSentence,
    this.tolerance = 0.10,
    this.slowest = 0.80,
    this.fastest = 1.25,
  });

  /// Seconds per letter or digit.
  final double perLetter;

  /// Seconds per comma, semicolon, colon or dash.
  final double perPause;

  /// Seconds per sentence, whatever its length.
  final double perSentence;

  /// How far (as a fraction) a sentence's length may be from [expected] before it is made again.
  final double tolerance;

  /// The speeds a sentence may be made again with (Kokoro's speed: 0.8 = 25 % longer).
  final double slowest, fastest;

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _pause = RegExp(r'[,;:\u2013\u2014]|--');

  /// How long the voice usually takes over [text] (seconds of speech, without the silence around it).
  double expected(String text) =>
      perLetter * _letter.allMatches(text).length + perPause * _pause.allMatches(text).length + perSentence;

  /// The speed to make [text] again with, given that it took [seconds] of speech at [speed]:
  /// null if that was within [tolerance] of [expected] (nothing to do). The new speed aims at
  /// [expected] itself, within [slowest]..[fastest].
  double? speedFor(String text, double seconds, {double speed = 1.0}) {
    final want = expected(text);
    if (seconds <= 0 || want <= 0) return null;
    final ratio = seconds / want; // < 1: it came out too fast
    if ((ratio - 1).abs() <= tolerance) return null;
    final next = (speed * ratio).clamp(slowest, fastest).toDouble();
    return (next - speed).abs() < 0.01 ? null : next;
  }
}

/// Isabella's (Kokoro kokoro-en-v0_19, speaker 8) usual pace: see [Pace].
const isabellaPace = Pace(perLetter: 0.057, perPause: 0.055, perSentence: 0.288);

/// Seconds of speech in [samples]: from the first to the last sample louder than [threshold]
/// (-40 dBFS), so the silence a voice leaves around a sentence isn't counted.
double speechSeconds(Float32List samples, int rate, {double threshold = 0.01}) {
  var first = 0, last = samples.length - 1;
  while (first < last && samples[first].abs() < threshold) {
    first++;
  }
  while (last > first && samples[last].abs() < threshold) {
    last--;
  }
  return max(0, last - first) / rate;
}
