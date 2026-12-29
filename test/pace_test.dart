import 'dart:math';
import 'dart:typed_data';
import 'package:audio_reader_engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const pace = isabellaPace;

  test('a sentence\'s usual length: letters, pauses and the sentence itself', () {
    // 12 letters, 2 commas
    double usual(int letters, int pauses) => letters * pace.perLetter + pauses * pace.perPause + pace.perSentence;
    expect(pace.expected('Down, down, down.'), closeTo(usual(12, 2), 1e-9));
    expect(pace.expected('Éclair—café'), closeTo(usual(10, 1), 1e-9), reason: 'any letter, any dash');
  });

  test('within 10 % of it: as it is (most sentences: nothing made twice)', () {
    const s = 'The rabbit-hole went straight on like a tunnel for some way.';
    final want = pace.expected(s);
    expect(pace.speedFor(s, want), isNull);
    expect(pace.speedFor(s, want * 0.91), isNull);
    expect(pace.speedFor(s, want * 1.09), isNull);
  });

  test('faster than usual: made again more slowly, aiming at the usual length', () {
    const s = 'So she was considering in her own mind, as well as she could, for the hot day made her sleepy.';
    final want = pace.expected(s);
    final speed = pace.speedFor(s, want * 0.85)!;
    expect(speed, closeTo(0.85, 1e-9));
    // Kokoro's length scales as 1/speed (measured: 0.7 gave 1.43-1.47x): back on the usual pace
    expect(want * 0.85 / speed, closeTo(want, 1e-9));
  });

  test('slower than usual: made again faster; never beyond 0.8..1.25', () {
    const s = 'Oh dear!';
    final want = pace.expected(s);
    expect(pace.speedFor(s, want * 1.2), closeTo(1.2, 1e-9));
    expect(pace.speedFor(s, want * 2), 1.25);
    expect(pace.speedFor(s, want * 0.5), 0.8);
  });

  test('speech is measured without the silence around it', () {
    const rate = 24000;
    final x = Float32List(rate * 3); // 1 s silence, 1.5 s tone, 0.5 s silence
    for (var i = rate; i < rate * 5 ~/ 2; i++) {
      x[i] = 0.5 * sin(2 * pi * 220 * i / rate);
    }
    expect(speechSeconds(x, rate), closeTo(1.5, 0.01));
    expect(speechSeconds(Float32List(100), rate), 0);
  });
}
