import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:audio_reader_engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

/// A listener and a maker, in simulated time: sentences of [lengths] (seconds) are made one after
/// another, each taking its length times [cost]; the player starts with the first and plays each
/// one once it is made. After each it rests: none (`rests: false`), [CatchUp.pauseAfter] over the
/// next [horizon] sentences (null: to the end of the chapter), or, with [oldRule], the rule this
/// replaced (`sentence * (cost - 1)` until 30 s were made ahead). What the listener hears after
/// each sentence is one silence: the rest, and any wait for the next sentence after it.
({double longOnes, double longest, double mean, double longestRest}) listen(List<double> lengths, double cost,
    {bool rests = true, int? horizon, bool oldRule = false}) {
  final c = CatchUp();
  final madeAt = <double>[]; // when each sentence is ready
  var t = 0.0;
  for (final l in lengths) {
    madeAt.add(t += l * cost);
  }
  Duration d(double s) => Duration(microseconds: (s * 1e6).round());
  var now = madeAt.first, longest = 0.0, total = 0.0, longestRest = 0.0, long = 0, counted = 0;
  for (var i = 0; i + 1 < lengths.length; i++) {
    now += lengths[i]; // played
    // the sentences made meanwhile count towards the cost
    for (var j = 0; j < lengths.length; j++) {
      if (madeAt[j] <= now && madeAt[j] > now - lengths[i]) c.made(d(lengths[j]), d(lengths[j] * cost));
    }
    var rest = 0.0;
    if (rests && oldRule) {
      var ahead = 0.0;
      for (var j = i + 1; j < lengths.length && madeAt[j] <= now; j++) {
        ahead += lengths[j];
      }
      final k = c.cost;
      if (k != null && k > 1 && ahead < 30) rest = min(4.0, lengths[i] * (k - 1));
    } else if (rests) {
      final to = horizon == null ? lengths.length : min(lengths.length, i + 1 + horizon);
      final next = [for (var j = i + 1; j < to; j++) Upcoming(d(lengths[j]), ready: madeAt[j] <= now)];
      // the first one not made: in the making since the one before it was made
      final first = [for (var j = i + 1; j < lengths.length; j++) j].where((j) => madeAt[j] > now).firstOrNull;
      final making = first == null ? 0.0 : now - (first == 0 ? 0.0 : madeAt[first - 1]);
      rest = c.pauseAfter(next, making: d(max(0, making))).inMicroseconds / 1e6;
    }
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

  // 20 chapters: one chapter's few long silences are too few to measure by
  final chapters = List.generate(20, (_) => List.generate(60, (_) => 1.5 + r.nextDouble() * 13.5));
  ({double longOnes, double longest, double mean, double longestRest}) average(double cost,
      {bool rests = true, int? horizon, bool oldRule = false}) {
    final runs = [for (final ch in chapters) listen(ch, cost, rests: rests, horizon: horizon, oldRule: oldRule)];
    double avg(double Function(({double longOnes, double longest, double mean, double longestRest})) f) =>
        runs.map(f).reduce((a, b) => a + b) / runs.length;
    return (
      longOnes: avg((x) => x.longOnes),
      longest: runs.map((x) => x.longest).reduce(max),
      mean: avg((x) => x.mean),
      longestRest: runs.map((x) => x.longestRest).reduce(max)
    );
  }

  String show(({double longOnes, double longest, double mean, double longestRest}) x) =>
      '${(100 * x.longOnes).round().toString().padLeft(2)} % over 4 s, longest ${x.longest.toStringAsFixed(1)} s, '
      'mean ${x.mean.toStringAsFixed(1)} s';

  test('making slower than reading: the waiting is spread evenly to the end of the chapter', () {
    for (final cost in [1.1, 1.3, 1.6]) {
      final none = average(cost, rests: false), old = average(cost, oldRule: true);
      final chapterEnd = average(cost), fewParagraphs = average(cost, horizon: 12);
      // ignore: avoid_print
      print('cost $cost  no rests:       ${show(none)}\n'
          '          old rule:       ${show(old)}\n'
          '          to chapter end: ${show(chapterEnd)}\n'
          '          12 sentences:   ${show(fewParagraphs)}');
      for (final x in [chapterEnd, fewParagraphs]) {
        expect(x.longestRest, lessThanOrEqualTo(4.0001));
        expect(x.longOnes, lessThanOrEqualTo(old.longOnes), reason: 'no more long silences than the old rule');
        expect(x.mean, closeTo(none.mean, 0.35), reason: 'the silence is moved, not added');
      }
      if (cost < 1.5) {
        expect(chapterEnd.longOnes, lessThan(0.01), reason: 'the 4 s a sentence are enough: next to none longer');
      }
    }
  });

  test('much slower (3x): rests never longer than 4 s; past that playback still waits for the sentence', () {
    final s = listen(chapter, 3);
    expect(s.longestRest, closeTo(4, 0.01));
    expect(s.longest, greaterThan(4));
  });

  test('enough made ahead: no rest; the rest needed is spread over the rests before it', () {
    final c = CatchUp()..made(const Duration(seconds: 2), const Duration(seconds: 4)); // cost 2
    const s5 = Duration(seconds: 5);
    // all made: nothing to wait for
    expect(c.pauseAfter(const [Upcoming(s5, ready: true), Upcoming(s5, ready: true)]), Duration.zero);
    // two made, then a 5 s one: ready in 10 s, it starts after 10 s of the others: no rest
    expect(c.pauseAfter(const [Upcoming(s5, ready: true), Upcoming(s5, ready: true), Upcoming(s5)]), Duration.zero);
    // the next one is 5 s, not made: ready in 10 s, needs 10 s of silence now: 4 s at most
    expect(c.pauseAfter(const [Upcoming(s5)]), const Duration(seconds: 4));
    // in the making for 7 s already: 3 s left
    expect(c.pauseAfter(const [Upcoming(s5)], making: const Duration(seconds: 7)), const Duration(seconds: 3));
    // four 1 s sentences after a made one, none made: the last is ready in 8 s and would start
    // after 4 s: 4 s over its 5 rests: 0.8 s each (the first of them alone: 2 s - 1 s, over 2 rests)
    const s1 = Duration(seconds: 1);
    expect(c.pauseAfter(const [Upcoming(s1, ready: true), Upcoming(s1), Upcoming(s1), Upcoming(s1), Upcoming(s1)]),
        const Duration(milliseconds: 800));
    expect(CatchUp().pauseAfter(const [Upcoming(s5)]), Duration.zero, reason: 'nothing made yet: nothing known');
  });

  test('faster playback uses the sentences up sooner; making them takes as long as ever', () {
    final c = CatchUp()..made(const Duration(seconds: 1), const Duration(milliseconds: 1200)); // cost 1.2
    const s6 = Duration(seconds: 6);
    // the second is ready in 7.2 s; the first lasts 6 s, or 3 s at 2x: 1.2 or 4.2 s over two rests
    const next = [Upcoming(s6, ready: true), Upcoming(s6)];
    expect(c.pauseAfter(next), const Duration(milliseconds: 600));
    expect(c.pauseAfter(next, speed: 2), const Duration(milliseconds: 2100));
    // made a little faster than read (0.8), but not at 1.5x
    final quick = CatchUp()..made(const Duration(seconds: 10), const Duration(seconds: 8));
    const ahead = [Upcoming(s6, ready: true), Upcoming(s6), Upcoming(s6), Upcoming(s6)];
    expect(quick.pauseAfter(ahead), Duration.zero);
    expect(quick.pauseAfter(ahead, speed: 1.5), greaterThan(Duration.zero));
  });

  test('a sentence known by its text: its length from the voice\'s pace', () {
    const text = 'How brave they’ll all think me at home!';
    final u = Upcoming.text(text, isabellaPace);
    expect(u.length.inMilliseconds, closeTo(isabellaPace.expected(text) * 1000, 1));
    expect(u.ready, isFalse);
    expect(Upcoming.text(text, isabellaPace, ready: true).ready, isTrue);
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
