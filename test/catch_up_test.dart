import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:audio_reader_engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

/// A listener and a maker, in simulated time: sentences of [lengths] (seconds) are made one after
/// another, each taking its length times [cost]; the player starts with the first and plays each
/// one once it is made, resting [CatchUp.pauseAfter] after each if [catchUp]. What the listener
/// hears after each sentence is one silence: the rest, and any wait for the next sentence after it.
({double longOnes, double longest, double mean, double longestRest}) listen(List<double> lengths, double cost,
    {bool catchUp = true}) {
  final c = CatchUp();
  final madeAt = <double>[]; // when each sentence is ready
  var t = 0.0;
  for (final l in lengths) {
    madeAt.add(t += l * cost);
  }
  Duration d(double s) => Duration(milliseconds: (s * 1000).round());
  var now = madeAt.first, longest = 0.0, total = 0.0, longestRest = 0.0, long = 0, counted = 0;
  for (var i = 0; i + 1 < lengths.length; i++) {
    now += lengths[i]; // played
    // the sentences made meanwhile count towards the cost
    for (var j = 0; j < lengths.length; j++) {
      if (madeAt[j] <= now && madeAt[j] > now - lengths[i]) c.made(d(lengths[j]), d(lengths[j] * cost));
    }
    var ahead = 0.0;
    for (var j = i + 1; j < lengths.length && madeAt[j] <= now; j++) {
      ahead += lengths[j];
    }
    final rest = catchUp ? c.pauseAfter(d(lengths[i]), ahead: d(ahead)).inMilliseconds / 1000 : 0.0;
    longestRest = max(longestRest, rest);
    final end = max(now + rest, madeAt[i + 1]);
    final silence = end - now;
    total += silence;
    longest = max(longest, silence);
    if (silence > 4.05) long++;
    counted++;
    now = end;
  }
  return (longOnes: long / counted, longest: longest, mean: total / counted, longestRest: longestRest);
}

void main() {
  final r = Random(3);
  // a chapter: 60 sentences of 1.5 to 15 s
  final chapter = List.generate(60, (_) => 1.5 + r.nextDouble() * 13.5);

  test('making faster than reading: never a pause', () {
    final s = listen(chapter, 0.6);
    expect(s.longestRest, 0);
    expect(s.longest, 0);
  });

  test('making a little slower than reading: the waiting is spread out, a short rest after each sentence', () {
    for (final (cost, before, after) in [(1.1, 0.04, 0.02), (1.3, 0.2, 0.06)]) {
      // 20 chapters: one chapter's few long silences are too few to measure by
      final chapters = List.generate(20, (_) => List.generate(60, (_) => 1.5 + r.nextDouble() * 13.5));
      ({double longOnes, double mean, double longestRest}) average(bool catchUp) {
        final runs = [for (final ch in chapters) listen(ch, cost, catchUp: catchUp)];
        double avg(double Function(({double longOnes, double longest, double mean, double longestRest})) f) =>
            runs.map(f).reduce((a, b) => a + b) / runs.length;
        return (
          longOnes: avg((x) => x.longOnes),
          mean: avg((x) => x.mean),
          longestRest: runs.map((x) => x.longestRest).reduce(max)
        );
      }

      final without = average(false), with_ = average(true);
      // ignore: avoid_print
      print(
          'cost $cost: silences over 4 s ${(100 * without.longOnes).round()} % -> ${(100 * with_.longOnes).round()} %, '
          'mean ${without.mean.toStringAsFixed(1)} -> ${with_.mean.toStringAsFixed(1)} s');
      expect(without.longOnes, greaterThan(before), reason: 'without: long waits mid-paragraph');
      expect(with_.longOnes, lessThan(after), reason: 'with: few silences over 4 s');
      expect(with_.mean, closeTo(without.mean, 0.3), reason: 'no more silence in all: it is moved, not added');
      expect(with_.longestRest, lessThanOrEqualTo(4));
    }
  });

  test('much slower (3x): rests never longer than 4 s; past that playback still waits for the sentence', () {
    final s = listen(chapter, 3);
    expect(s.longestRest, closeTo(4, 0.01));
    expect(s.longest, greaterThan(4));
  });

  test('enough made ahead: no pause, whatever the cost', () {
    final c = CatchUp()..made(const Duration(seconds: 2), const Duration(seconds: 6));
    expect(c.pauseAfter(const Duration(seconds: 5), ahead: const Duration(seconds: 40)), Duration.zero);
    expect(c.pauseAfter(const Duration(seconds: 5)), const Duration(seconds: 4), reason: '5 s x (3 - 1) = 10 s: 4 s');
    expect(CatchUp().pauseAfter(const Duration(seconds: 5)), Duration.zero, reason: 'nothing made yet: nothing known');
  });

  test('watch: a synthesizer\'s sentences are measured from their WAVs', () async {
    final dir = Directory.systemTemp.createTempSync('catchup');
    addTearDown(() => dir.deleteSync(recursive: true));
    final c = CatchUp();
    final s = c.watch(_SlowSynth());
    await s.synthesizeToWav('x', '${dir.path}/x.wav');
    expect(c.cost, greaterThan(1), reason: '100 ms of audio made in about 200 ms');
  });
}

class _SlowSynth implements Synthesizer {
  @override
  Future<void> synthesizeToWav(String text, String wavPath) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    File(wavPath).writeAsBytesSync(wavBytes(Float32List(2400), 24000));
  }
}
