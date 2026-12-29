import 'dart:typed_data';

/// 16-bit mono PCM WAV, written and read (every voice's audio passes through it before the mp3).

/// [samples] (-1..1) at [rate] Hz as a WAV file.
Uint8List wavBytes(Float32List samples, int rate) {
  final data = ByteData(44 + samples.length * 2);
  void str(int o, String v) {
    for (var i = 0; i < v.length; i++) {
      data.setUint8(o + i, v.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  str(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  str(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, (samples[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

/// Mono 16-bit PCM samples and their rate.
typedef Pcm = ({Float32List samples, int rate});

/// The samples of a 16-bit PCM WAV (the first channel, if there are more). Null if it isn't one.
Pcm? readWav(Uint8List bytes) {
  if (bytes.length < 12 ||
      String.fromCharCodes(bytes, 0, 4) != 'RIFF' ||
      String.fromCharCodes(bytes, 8, 12) != 'WAVE') {
    return null;
  }
  final d = ByteData.sublistView(bytes);
  int? rate, channels, bits;
  var o = 12;
  while (o + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes, o, o + 4);
    var size = d.getUint32(o + 4, Endian.little);
    final body = o + 8;
    if (id == 'fmt ' && body + 16 <= bytes.length) {
      if (d.getUint16(body, Endian.little) != 1) return null; // not PCM
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (rate == null || channels == null || bits != 16) return null;
      // streamed WAVs may say 0 or 0xFFFFFFFF: the rest of the file
      if (size == 0 || body + size > bytes.length) size = bytes.length - body;
      return (samples: pcm16(Uint8List.sublistView(bytes, body, body + size), channels: channels), rate: rate);
    }
    o = body + size + (size & 1);
  }
  return null;
}

/// Little-endian 16-bit PCM (headerless) as samples; [channels] > 1: the first one.
Float32List pcm16(Uint8List bytes, {int channels = 1}) {
  final d = ByteData.sublistView(bytes);
  final n = bytes.length ~/ (2 * channels);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = d.getInt16(i * 2 * channels, Endian.little) / 32768;
  }
  return out;
}
