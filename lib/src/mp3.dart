import 'dart:io';
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'engine_config.dart';
import 'mp3_gain.dart';
import 'ports.dart';

/// WAV -> MP3 (libmp3lame, constant 128 kbit/s, mono as produced by Kokoro).
class Mp3Encoder implements AudioEncoder {
  @override
  Future<void> encode(File wav, File mp3) async {
    final tmp = File('${mp3.path}.part');
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-i',
      wav.path,
      '-codec:a',
      'libmp3lame',
      '-b:a',
      '${EngineConfig.mp3BitrateKbps}k',
      '-f',
      'mp3',
      tmp.path,
    ]);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      if (tmp.existsSync()) tmp.deleteSync();
      throw Exception('mp3 encode failed: ${await session.getAllLogsAsString()}');
    }
    tmp.renameSync(mp3.path); // atomic: a half-written file is never mistaken for audio
  }
}

/// Loudness of an mp3 by ffmpeg's EBU R128 meter: integrated LUFS and sample peak. Only its first
/// [first] is read (a few seconds of work): a narrator's level holds within a section.
Future<({double lufs, double peakDb})> measureLoudness(File mp3, {Duration first = const Duration(minutes: 5)}) async {
  final session = await FFmpegKit.executeWithArguments([
    '-hide_banner',
    '-nostats',
    '-t',
    '${first.inSeconds}',
    '-i',
    mp3.path,
    '-af',
    'ebur128=framelog=quiet:peak=sample',
    '-f',
    'null',
    '-',
  ]);
  final logs = await session.getAllLogsAsString() ?? '';
  if (!ReturnCode.isSuccess(await session.getReturnCode())) throw Exception('loudness: $logs');
  return parseEbur128(logs);
}
