import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';
import 'dart:io';
import 'package:audio_reader_engine/testing.dart';

void main() {
  test('reads bitrate after an ID3 tag (MPEG-2 layer III, 24 kHz mono, 128 kbit/s)', () {
    // ID3v2 header with 4-byte body, then frame header FF F3 C4 C4:
    // F3 = MPEG-2, layer III; C = bitrate index 12 (128 kbit/s), sample-rate index 1 (24 kHz); C4 -> mono
    final b = Uint8List.fromList([0x49, 0x44, 0x33, 3, 0, 0, 0, 0, 0, 4, 1, 2, 3, 4, 0xFF, 0xF3, 0xC4, 0xC4]);
    final i = Mp3Info.parse(b)!;
    expect(i.version, 2.0);
    expect(i.bitrateKbps, 128);
    expect(i.sampleRate, 24000);
    expect(i.mono, isTrue);
  });

  test('MPEG-1 44.1 kHz 128 kbit/s', () {
    final i = Mp3Info.parse(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x44]))!;
    expect(i.version, 1.0);
    expect(i.bitrateKbps, 128);
    expect(i.sampleRate, 44100);
  });

  test('not an mp3', () => expect(Mp3Info.parse(Uint8List.fromList('hello'.codeUnits)), isNull));

  group('frame walk (same rules as the server)', () {
    final real = File('fixtures/audio/tone.mp3').readAsBytesSync(); // ffmpeg + libmp3lame, 24 kHz 128k mono

    test('a real ffmpeg mp3 walks end to end', () {
      final c = Mp3Check.of(real);
      expect(c.ok, isTrue, reason: c.reason);
      expect(c.sampleRate, 24000);
      expect(c.durationMs, inInclusiveRange(1400, 1700));
    });

    test('the test fake is a valid mp3 too', () => expect(Mp3Check.of(fakeMp3('x')).ok, isTrue));

    test('truncated, garbage-tailed, broken sync, or text: refused', () {
      expect(Mp3Check.of(real.sublist(0, real.length - 100)).reason, contains('truncated'));
      expect(Mp3Check.of(Uint8List.fromList([...real, ...'hello'.codeUnits])).ok, isFalse);
      final b = Uint8List.fromList(real);
      for (var i = b.length ~/ 2; i < b.length - 1; i++) {
        if (b[i] == 0xFF && b[i + 1] == 0xF3) {
          b[i] = 0;
          break;
        }
      }
      expect(Mp3Check.of(b).ok, isFalse);
      expect(Mp3Check.of(Uint8List.fromList('ID3 but text'.codeUnits)).ok, isFalse);
    });

    test('an ID3v1 tag at the end is fine', () {
      expect(Mp3Check.of(Uint8List.fromList([...real, ...'TAG'.codeUnits, ...List.filled(125, 0)])).ok, isTrue);
    });
  });
}
