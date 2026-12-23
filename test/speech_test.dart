import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

Float32List sine(double amp, double hz, double seconds, int rate) =>
    Float32List.fromList([for (var i = 0; i < (seconds * rate).round(); i++) amp * sin(2 * pi * hz * i / rate)]);

double peakOf(Float32List x) => x.fold(0.0, (m, s) => max(m, s.abs()));

void main() {
  group('the text the voice is given', () {
    test('marks after the last word go (Kokoro answers them with static)', () {
      expect(speakable('Oh dear, what nonsense I’m talking!”'), 'Oh dear, what nonsense I’m talking!');
      expect(speakable('“Oh!”'), '“Oh!');
      expect(speakable("'Tis so,' said the Duchess: 'and the moral of that is—'"),
          "'Tis so,' said the Duchess: 'and the moral of that is—");
      expect(speakable('The year was 1865 (or so they said)'), 'The year was 1865 (or so they said');
      expect(speakable('Quoted end with spaces.  ” '), 'Quoted end with spaces.');
      // inside the paragraph nothing changes: those quotes are fine
      expect(speakable('“Who are you?” said the Caterpillar.'), '“Who are you?” said the Caterpillar.');
    });

    test('invisible characters go, no-break spaces become spaces', () {
      expect(speakable('Soft\u00ADhyphen, zero\u200Bwidth\uFEFF and\u00A0space.'), 'Softhyphen, zerowidth and space.');
    });

    test('a paragraph that is nothing but marks is left as it was', () {
      expect(speakable('”'), '”');
    });
  });

  group('loudness', () {
    test('BS.1770: a 1 kHz sine at -20 dBFS reads -23 LUFS, at any sample rate', () {
      for (final rate in [24000, 44100, 48000]) {
        expect(loudness(sine(0.1, 1000, 3, rate), rate), closeTo(-23.0, 0.1), reason: '$rate Hz');
      }
      expect(loudness(Float32List(48000), 48000), double.negativeInfinity);
    });

    test('every paragraph comes out at -18 LUFS, peaks under -1.5 dB, faded at both ends', () {
      const rate = 24000;
      final quiet = sine(0.03, 220, 2, rate);
      final loud = sine(0.9, 220, 2, rate);
      for (final x in [quiet, loud]) {
        final y = levelSpeech(x, rate);
        expect(loudness(y, rate), closeTo(-18, 0.3));
        expect(peakOf(y), lessThanOrEqualTo(pow(10, -1.5 / 20) + 1e-6));
        expect(y.first, 0);
        expect(y.last.abs(), lessThan(1e-3));
      }
    });

    test('a short loud peak is held down without touching the rest', () {
      const rate = 24000;
      final x = sine(0.1, 300, 2, rate);
      for (var i = 24000; i < 24048; i++) {
        x[i] = 0.99 * (i.isEven ? 1 : -1); // a 2 ms crack
      }
      final y = levelSpeech(x, rate, target: -26);
      expect(peakOf(y), lessThanOrEqualTo(pow(10, -1.5 / 20) + 1e-6));
      // half a second away the speech is as it was (only the level changed)
      final gain = y[6000] / x[6000];
      expect(y[18000] / x[18000], closeTo(gain, 1e-4));
    });

    test('the speech is evened out: a loud stretch and a quiet one come closer (3:1 above the clip level)', () {
      const rate = 24000;
      // a stressed word, then a long quiet tail: 12 dB apart
      final x = Float32List.fromList([...sine(0.4, 220, 0.5, rate), ...sine(0.1, 220, 1.5, rate)]);
      double db(Float32List y, int from, int to) =>
          10 * log(y.sublist(from, to).fold(0.0, (s, v) => s + v * v) / (to - from)) / ln10;
      double spread(Float32List y) => db(y, 2400, 9600) - db(y, 24000, 45000);
      expect(spread(x), closeTo(12.04, 0.05));
      final plain = levelSpeech(x, rate, ratio: 1), even = levelSpeech(x, rate);
      expect(spread(plain), closeTo(12.04, 0.05), reason: 'ratio 1: only the level changes');
      expect(spread(even), lessThan(8), reason: 'the loud stretch is brought down');
      expect(loudness(even, rate), closeTo(-18, 0.3));
    });

    test('silence stays silence', () {
      expect(levelSpeech(Float32List(2400), 24000).every((s) => s == 0), isTrue);
      expect(levelSpeech(Float32List(0), 24000), isEmpty);
    });
  });
}
