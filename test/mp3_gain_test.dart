import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

// 5 s of LibriVox's "Alice's Adventures in Wonderland", chapter 1, read by Kristen McQuillin
// (public domain): as LibriVox publishes it (MPEG-2, 24 kHz stereo, 64 kbit/s) and re-encoded
// as MPEG-1 44.1 kHz mono. Both start with an ID3 tag and a LAME/Xing "Info" frame.
// The LibriVox one switches between stereo and joint stereo frame by frame, as LAME does.
const fixtures = ['fixtures/audio/librivox_mpeg2_stereo.mp3', 'fixtures/audio/speech_mpeg1_mono.mp3'];
const audioFrames = {'librivox_mpeg2_stereo.mp3': 210, 'speech_mpeg1_mono.mp3': 193}; // ~5 s each

Uint8List load(String f) => File(f).readAsBytesSync();

Future<double?> ffmpegLufs(String path) async {
  try {
    final r = await Process.run('ffmpeg',
        ['-hide_banner', '-nostats', '-i', path, '-af', 'ebur128=framelog=quiet:peak=sample', '-f', 'null', '-']);
    return parseEbur128('${r.stderr}').lufs;
  } on ProcessException {
    return null; // no ffmpeg here
  }
}

void main() {
  group('gainSteps', () {
    test('quiet recordings are raised as far as their peaks allow', () {
      expect(gainSteps(-20.1, -4.0), 1); // +2.1 dB wanted: one 1.5 dB step
      expect(gainSteps(-24, -12), 4); // +6 dB
      expect(gainSteps(-24, -3), 1); // +6 wanted, but peaks: only to -1.5 dBFS
      expect(gainSteps(-24, -1), 0);
    });
    test('loud recordings are lowered all the way', () {
      expect(gainSteps(-14, -0.1), -3); // -4 dB: three steps (-4.5)
      expect(gainSteps(-18.4, -2), 0);
    });
    test('silence stays silence', () {
      expect(gainSteps(double.negativeInfinity, double.negativeInfinity), 0);
      expect(gainSteps(double.nan, double.nan), 0);
    });
  });

  group('applyMp3Gain', () {
    for (final f in fixtures) {
      test('${f.split('/').last}: every audio frame, losslessly reversible', () {
        final original = load(f);
        final frames = audioFrames[f.split('/').last]!;
        final b = Uint8List.fromList(original);
        expect(applyMp3Gain(b, 2), frames, reason: 'every frame but the Info frame');
        var differing = 0;
        for (var i = 0; i < b.length; i++) {
          if (b[i] != original[i]) differing++;
        }
        expect(differing, greaterThan(frames));
        expect(differing, lessThanOrEqualTo(frames * 8), reason: 'only the gain fields change');
        applyMp3Gain(b, -2);
        expect(b, original);
      });

      test('${f.split('/').last}: a decoder hears it 1.5 dB per step louder', () async {
        final before = await ffmpegLufs(f);
        if (before == null) return markTestSkipped('ffmpeg not installed');
        final b = load(f);
        applyMp3Gain(b, 2);
        final tmp = File('${Directory.systemTemp.createTempSync('gain').path}/up.mp3')..writeAsBytesSync(b);
        expect((await ffmpegLufs(tmp.path))! - before, closeTo(3.0, 0.15));
      });
    }

    test('no steps: untouched', () {
      final b = load(fixtures.first);
      expect(applyMp3Gain(b, 0), 0);
      expect(b, load(fixtures.first));
    });

    test('CRC-16 as MPEG audio uses it', () => expect(mp3Crc16(utf8.encode('123456789')), 0xAEE7));
  });

  group('parseEbur128', () {
    const log = '''
[Parsed_ebur128_0 @ 0x55e5bd555180] Summary:

  Integrated loudness:
    I:         -19.8 LUFS
    Threshold: -30.6 LUFS

  Loudness range:
    LRA:         3.7 LU
    Threshold: -40.5 LUFS

  Sample peak:
    Peak:       -4.4 dBFS
''';
    test('loudness and peak', () {
      final m = parseEbur128(log);
      expect(m.lufs, -19.8);
      expect(m.peakDb, -4.4);
    });
    test('silence', () {
      final m = parseEbur128(log.replaceFirst('-19.8', '-70.0').replaceFirst('-4.4', '-inf'));
      expect(m.lufs, -70.0);
      expect(m.peakDb, double.negativeInfinity);
    });
    test('no summary: an error, not a number',
        () => expect(() => parseEbur128('Error opening input'), throwsFormatException));
  });
}
