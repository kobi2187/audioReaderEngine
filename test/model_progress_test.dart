import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

void main() {
  test('says how far, how fast and how long is left', () {
    const p = ModelProgress(ModelPhase.unpack, 153000000, 369315617, files: 1, elapsed: Duration(seconds: 18));
    expect(p.describe(), 'Unpacking · 153 of 369 MB · 1 file · 8.5 MB/s · about 26 s left');
    expect(p.fraction, closeTo(0.414, 0.001));
  });

  test('a resumed download: speed counts only the new bytes', () {
    const p =
        ModelProgress(ModelPhase.download, 200000000, 319625534, elapsed: Duration(seconds: 10), startBytes: 180000000);
    expect(p.describe(), 'Downloading · 200 of 320 MB · 2.0 MB/s · about 1 min left');
  });

  test('the time left counts the small files still to fetch, not only the bytes', () {
    const p = ModelProgress(ModelPhase.download, 369000000, 369315617,
        files: 60, totalFiles: 360, elapsed: Duration(seconds: 10));
    expect(p.describe(), 'Downloading · 369 of 369 MB · 60 of 360 files · 36.9 MB/s · about 50 s left');
  });

  test('says so when nothing moves', () {
    const p = ModelProgress(ModelPhase.unpack, 5000000, 369315617,
        elapsed: Duration(seconds: 90), stalledFor: Duration(seconds: 45));
    expect(p.stalled, isTrue);
    expect(p.describe(), endsWith('no change for 45 s'));
  });

  test('the first seconds: no guess yet', () {
    const p = ModelProgress(ModelPhase.unpack, 0, 369315617, elapsed: Duration(milliseconds: 300));
    expect(p.describe(), 'Unpacking · 0.0 of 369 MB · 0 files · working out the time left');
  });

  test('an interrupted install is found on disk, and unpacking reports progress to the end', () async {
    final base = Directory.systemTemp.createTempSync('voice');
    addTearDown(() => base.deleteSync(recursive: true));
    final a = Archive()
      ..addFile(ArchiveFile('${EngineConfig.modelDirName}/model.onnx', 5, utf8.encode('onnx!')))
      ..addFile(ArchiveFile('${EngineConfig.modelDirName}/tokens.txt', 2, utf8.encode('ab')));
    File('${base.path}/model.tar.bz2').writeAsBytesSync(BZip2Encoder().encode(TarEncoder().encode(a)));

    final tts = TtsEngine(baseDir: () async => base);
    expect((await tts.pendingInstall()).downloaded, isTrue);
    final seen = <ModelProgress>[];
    await tts.installModel(seen.add);
    expect(await tts.modelInstalled(), isTrue);
    expect(seen.every((p) => p.phase == ModelPhase.unpack), isTrue);
    expect(seen.first.done, 0);
    expect(seen.last.fraction, 1.0);
    expect(seen.last.files, 2);
    expect((await tts.pendingInstall()).downloaded, isFalse);
  });
}
