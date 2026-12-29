import 'dart:typed_data';
import 'package:audio_reader_engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('written and read back', () {
    final x = Float32List.fromList([0, 0.5, -0.5, 0.25, -1]);
    final back = readWav(wavBytes(x, 22050))!;
    expect(back.rate, 22050);
    expect(back.samples, hasLength(5));
    for (var i = 0; i < 5; i++) {
      expect(back.samples[i], closeTo(x[i], 1 / 16000));
    }
  });

  test('a streamed WAV (data size 0xFFFFFFFF) and stereo: the first channel', () {
    final b = BytesBuilder();
    final h = ByteData(44);
    void str(int o, String v) => v.codeUnits.asMap().forEach((i, c) => h.setUint8(o + i, c));
    str(0, 'RIFF');
    str(8, 'WAVEfmt ');
    h
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 2, Endian.little)
      ..setUint32(24, 24000, Endian.little)
      ..setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, 0xFFFFFFFF, Endian.little);
    b.add(h.buffer.asUint8List());
    final d = ByteData(8)
      ..setInt16(0, 16384, Endian.little) // left
      ..setInt16(2, -100, Endian.little) // right
      ..setInt16(4, -16384, Endian.little)
      ..setInt16(6, 100, Endian.little);
    b.add(d.buffer.asUint8List());
    final w = readWav(b.toBytes())!;
    expect(w.rate, 24000);
    expect(w.samples, [0.5, -0.5]);
  });

  test('not a WAV: null', () {
    expect(readWav(Uint8List.fromList('ID3 not a wav at all'.codeUnits)), isNull);
  });
}
