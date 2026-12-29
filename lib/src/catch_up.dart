import 'dart:io';
import 'dart:math';
import 'engine_config.dart';
import 'ports.dart';
import 'wav.dart';

/// When sentences are made more slowly than they are read (a slow phone, a long sentence, Gemini
/// taking its time), playback would run out and stall in the middle of a paragraph, for as long
/// as the next sentence takes. Instead it can rest a little after every sentence, as a reader
/// does, so the making keeps up: [pauseAfter] says how long, never more than [maxPause] (4 s).
///
/// Making costs [cost] seconds per second of audio (measured over the last sentences made, by
/// [watch]). At a cost of 1.5, a 6-second sentence takes 9 s to make: a pause of 3 s after each
/// 6-second sentence keeps up. With a cost under 1, or enough already made ahead, no pause.
/// Pure Dart, no Flutter (the apps' players and their tests use it).
class CatchUp {
  CatchUp(
      {this.maxPause = EngineConfig.maxCatchUpPause,
      this.comfortable = const Duration(seconds: 30),
      this.weight = 0.3});

  /// The longest pause it adds after a sentence.
  final Duration maxPause;

  /// Made ahead of the listener by at least this much: no pause, whatever the cost.
  final Duration comfortable;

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

  /// How long to stay silent after a sentence of [sentence], when [ahead] is already made beyond
  /// it (the sentences after it that are ready): what reading it cost the making, `sentence *
  /// (cost - 1)`, at most [maxPause]; nothing once [comfortable] is made ahead.
  ///
  /// It rests even when the next sentence happens to be ready: that is how a lead builds up for
  /// the long sentence that comes later. Measured (simulated chapters of 1.5-15 s sentences,
  /// making 1.3x slower than reading): silences over 4 s went from 28 % of sentences to 3 %, with
  /// the same silence in all; resting more than this made no difference.
  Duration pauseAfter(Duration sentence, {Duration ahead = Duration.zero}) {
    final c = _cost;
    if (c == null || c <= 1 || ahead >= comfortable) return Duration.zero;
    final behind = sentence.inMicroseconds * (c - 1);
    return Duration(microseconds: max(0, min(behind.round(), maxPause.inMicroseconds)));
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
