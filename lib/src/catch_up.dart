import 'dart:io';
import 'dart:math';
import 'engine_config.dart';
import 'pace.dart';
import 'ports.dart';
import 'wav.dart';

/// When sentences are made more slowly than they are read (a slow phone, a long sentence, Gemini
/// taking its time), playback would run out and stall in the middle of a paragraph, for as long
/// as the next sentence takes. Instead it can rest a little after every sentence, as a reader
/// does, so the making keeps up: [pauseAfter] says how long, never more than [maxPause] (4 s).
///
/// Making costs [cost] seconds per second of audio (measured over the last sentences made, by
/// [watch] or [time]). From it, [pauseAfter] works out when each sentence still to come (to the
/// end of the chapter, or a few paragraphs on: the app's choice) will be ready, how much silence
/// that stretch needs so none of them is late, and spreads it evenly over the rests between them.
/// Enough made ahead, or making faster than reading: no rest.
/// Pure Dart, no Flutter (the apps' players and their tests use it).
class CatchUp {
  CatchUp({this.maxPause = EngineConfig.maxCatchUpPause, this.weight = 0.3});

  /// The longest rest it adds after a sentence.
  final Duration maxPause;

  /// How much the last sentence made counts in [cost] (an average that follows changes: the phone
  /// warms up, Gemini answers more slowly, the network goes).
  final double weight;

  double? _cost;

  /// Seconds of making per second of audio: under 1, making is faster than reading. Null: nothing
  /// made yet.
  double? get cost => _cost;

  /// A sentence of [audio] took [took] to make.
  void made(Duration audio, Duration took) {
    if (audio <= Duration.zero) return;
    final c = took.inMicroseconds / audio.inMicroseconds;
    _cost = _cost == null ? c : _cost! + weight * (c - _cost!);
  }

  /// How long to rest after the sentence that just ended, given [next]: the sentences after it,
  /// in order, to the end of the chapter or a few paragraphs on (as far as the rests should
  /// spread the waiting; at least the next one). They are made in that order; [making]: how long
  /// the first one not yet ready has been in the making. [speed]: the listener's; faster playback
  /// uses the sentences up sooner, but making them takes as long as ever.
  ///
  /// Sentence k (0: the next one) can start once it is made, at `cost * (the lengths not yet made,
  /// up to and including it) - making` from now; without rests it would start after the lengths
  /// of those before it, played at [speed]. The silence it needs is shared by the k + 1 rests before it (this one
  /// and one after each sentence before it): the rest is the largest share over the stretch, at
  /// most [maxPause]. Past that playback still waits for a sentence that isn't made.
  Duration pauseAfter(List<Upcoming> next, {Duration making = Duration.zero, double speed = 1.0}) {
    final c = _cost;
    if (c == null || next.isEmpty) return Duration.zero;
    var ready = -making.inMicroseconds.toDouble(); // when the sentences not yet made will be, from now
    var start = 0.0; // when sentence k would start without rests
    var rest = 0.0;
    for (var k = 0; k < next.length; k++) {
      final length = next[k].length.inMicroseconds.toDouble();
      if (!next[k].ready) {
        ready += c * length;
        rest = max(rest, (ready - start) / (k + 1));
      }
      start += length / speed;
    }
    return Duration(microseconds: min(rest, maxPause.inMicroseconds.toDouble()).round());
  }

  /// Runs [make], which writes a sentence's WAV at [wavPath], and counts it towards [cost] (the
  /// WAV's length against the time it took). Answers what [make] answers (for example the voice
  /// that made it, from CreditedSynthesizer.synthesize).
  Future<T> time<T>(String wavPath, Future<T> Function() make) async {
    final clock = Stopwatch()..start();
    final result = await make();
    final took = clock.elapsed;
    try {
      final pcm = readWav(File(wavPath).readAsBytesSync());
      if (pcm != null && pcm.rate > 0) made(Duration(microseconds: pcm.samples.length * 1000000 ~/ pcm.rate), took);
    } on FileSystemException {/* not counted */}
    return result;
  }

  /// [synth], measured: each sentence it makes counts towards [cost] (see [time]).
  CancellableSynthesizer watch(Synthesizer synth) => _Watched(synth, this);
}

class _Watched implements CancellableSynthesizer {
  _Watched(this._inner, this._catchUp);
  final Synthesizer _inner;
  final CatchUp _catchUp;

  @override
  Future<void> synthesizeToWav(String text, String wavPath) =>
      _catchUp.time(wavPath, () => _inner.synthesizeToWav(text, wavPath));

  @override
  void cancelCurrent() {
    if (_inner case final CancellableSynthesizer c) c.cancelCurrent();
  }
}

/// A sentence still to be read: how long its audio is (at normal speed) and whether it is made.
class Upcoming {
  const Upcoming(this.length, {this.ready = false});

  /// One known by its [text] only: its length as [pace] expects it (the voice's usual pace).
  Upcoming.text(String text, Pace pace, {this.ready = false})
      : length = Duration(microseconds: (pace.expected(text) * 1e6).round());

  final Duration length;
  final bool ready;
}
