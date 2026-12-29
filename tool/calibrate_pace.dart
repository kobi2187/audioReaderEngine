// ignore_for_file: avoid_print
// Fits a Kokoro voice's usual pace (Pace) over prose, and shows how even the pace is with it.
//
//   dart run tool/calibrate_pace.dart <model dir> <book.txt> [sentences] [speaker id]
//
// Prints the fit (seconds = a*letters + b*pauses + c), then, sentence by sentence, how far each
// is from the fit before and after pacing (sentences more than 10 % off made again at speedFor).
// A Project Gutenberg book is read between its *** START / *** END lines.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:audio_reader_engine/core.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _pause = RegExp(r'[,;:\u2013\u2014]|--');

void main(List<String> args) {
  final dir = args[0];
  final n = args.length > 2 ? int.parse(args[2]) : 120;
  final sid = args.length > 3 ? int.parse(args[3]) : EngineConfig.speakerId;
  final lib = Isolate.resolvePackageUriSync(Uri.parse('package:sherpa_onnx_linux/'))!;
  sherpa.initBindings(
      p.join(p.dirname(lib.toFilePath()), 'linux', Platform.version.contains('arm64') ? 'aarch64' : 'x64'));
  final tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
      model: sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
              model: '$dir/model.onnx',
              voices: '$dir/voices.bin',
              tokens: '$dir/tokens.txt',
              dataDir: '$dir/espeak-ng-data'),
          numThreads: 4,
          debug: false)));
  double say(String t, double speed) {
    final a = tts.generateWithConfig(text: t, config: sherpa.OfflineTtsGenerationConfig(sid: sid, speed: speed));
    return speechSeconds(a.samples, a.sampleRate);
  }

  // a Project Gutenberg book: its text only, without the licence around it
  var text = File(args[1]).readAsStringSync();
  final start = RegExp(r'\*\*\* ?START OF[^\n]*').firstMatch(text), end = text.indexOf(RegExp(r'\*\*\* ?END OF'));
  if (start != null) text = text.substring(start.end, end > start.end ? end : text.length);
  final all = sentences(text.replaceAll(RegExp(r'\s+'), ' '))
      .map(speakable)
      .where((s) => s.length > 8 && !RegExp(r'[0-9]|CHAPTER').hasMatch(s))
      .toList();
  final r = Random(7);
  final pick = List.generate(n, (_) => all[r.nextInt(all.length)]);
  final measured = [for (final s in pick) say(s, 1)];

  // least squares: seconds = a*letters + b*pauses + c
  final m = List.generate(3, (_) => List.filled(4, 0.0));
  for (var k = 0; k < pick.length; k++) {
    final x = [_letter.allMatches(pick[k]).length.toDouble(), _pause.allMatches(pick[k]).length.toDouble(), 1.0];
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        m[i][j] += x[i] * x[j];
      }
      m[i][3] += x[i] * measured[k];
    }
  }
  for (var i = 0; i < 3; i++) {
    for (var k = i + 1; k < 3; k++) {
      final f = m[k][i] / m[i][i];
      for (var j = i; j < 4; j++) {
        m[k][j] -= f * m[i][j];
      }
    }
  }
  final fit = List.filled(3, 0.0);
  for (var i = 2; i >= 0; i--) {
    var v = m[i][3];
    for (var j = i + 1; j < 3; j++) {
      v -= m[i][j] * fit[j];
    }
    fit[i] = v / m[i][i];
  }
  print('fit: Pace(perLetter: ${fit[0].toStringAsFixed(3)}, perPause: ${fit[1].toStringAsFixed(3)}, '
      'perSentence: ${fit[2].toStringAsFixed(3)})');

  final pace = Pace(perLetter: fit[0], perPause: fit[1], perSentence: fit[2]);
  final before = <double>[], after = <double>[];
  var again = 0;
  for (var k = 0; k < pick.length; k++) {
    final want = pace.expected(pick[k]);
    before.add(measured[k] / want);
    final speed = pace.speedFor(pick[k], measured[k]);
    if (speed != null) again++;
    after.add((speed == null ? measured[k] : say(pick[k], speed)) / want);
  }
  String spread(List<double> x) {
    final s = [...x]..sort();
    String q(double f) => s[(f * (s.length - 1)).round()].toStringAsFixed(2);
    final within = s.where((v) => (v - 1).abs() <= 0.1).length;
    return 'p10 ${q(.1)}  median ${q(.5)}  p90 ${q(.9)}  within 10 %: ${(100 * within / s.length).round()} %';
  }

  print('length / usual, as said:   ${spread(before)}');
  print('length / usual, paced:     ${spread(after)}   (${(100 * again / pick.length).round()} % made twice)');
}
