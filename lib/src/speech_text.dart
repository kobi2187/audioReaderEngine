import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'engine_config.dart';

/// Identity of a block (a sentence as the voice reads it): md5(text ␀ voice ␀ kokoro_version),
/// lowercase hex. Known before any audio exists; names the audio everywhere (on the phone, on
/// the platform, in both apps), so the same words by the same voice and pipeline are made once.
String blockHash(String text, {String voice = EngineConfig.voice, String version = EngineConfig.kokoroVersion}) =>
    md5.convert(utf8.encode('$text\u0000$voice\u0000$version')).toString();

/// Lines broken on purpose ("Your teacher,\nHongzhi Li") read as one sentence, with a short pause
/// where a line ended without punctuation.
String joinLines(String s) {
  final lines = s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  final out = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) out.write(RegExp(r'[.,;:!?…—–-]["”’)]*$').hasMatch(lines[i - 1]) ? ' ' : ', ');
    out.write(lines[i]);
  }
  return out.toString();
}
