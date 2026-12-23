import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

/// The model downloads to `model.tar.bz2.part`; the archive library chooses the format by file
/// name, so installing straight from the `.part` file failed on the device (and then deleted the
/// 300 MB download). These run the real tar.bz2 path.
void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('model'));
  tearDown(() => root.deleteSync(recursive: true));

  File download({String name = 'model.tar.bz2.part', String dir = 'kokoro-en-v0_19'}) {
    final a = Archive()
      ..addFile(ArchiveFile('$dir/model.onnx', 5, utf8.encode('onnx!')))
      ..addFile(ArchiveFile('$dir/espeak-ng-data/en_dict', 2, utf8.encode('en')));
    return File('${root.path}/$name')..writeAsBytesSync(BZip2Encoder().encode(TarEncoder().encode(a)));
  }

  test('a finished .part download is unpacked into the model directory', () async {
    final part = download();
    final dir = Directory('${root.path}/kokoro-en-v0_19');
    await installModelArchive(part, dir);
    expect(File('${dir.path}/model.onnx').readAsStringSync(), 'onnx!');
    expect(File('${dir.path}/espeak-ng-data/en_dict').existsSync(), isTrue);
    expect(root.listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last), ['kokoro-en-v0_19']);
  });

  test('replaces an old install', () async {
    final dir = Directory('${root.path}/kokoro-en-v0_19')..createSync();
    File('${dir.path}/stale').writeAsStringSync('x');
    await installModelArchive(download(), dir);
    expect(File('${dir.path}/stale').existsSync(), isFalse);
    expect(File('${dir.path}/model.onnx').existsSync(), isTrue);
  });

  test('a corrupt download is deleted (so the next try starts over), nothing installed', () async {
    final part = File('${root.path}/model.tar.bz2.part')..writeAsStringSync('not an archive');
    final dir = Directory('${root.path}/kokoro-en-v0_19');
    await expectLater(installModelArchive(part, dir), throwsA(anything));
    expect(root.listSync(), isEmpty);
  });

  test('an archive for another model is refused', () async {
    final dir = Directory('${root.path}/kokoro-en-v0_19');
    await expectLater(installModelArchive(download(dir: 'other'), dir), throwsFormatException);
    expect(dir.existsSync(), isFalse);
  });
}
