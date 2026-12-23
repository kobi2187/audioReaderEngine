import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

/// Two fake mirrors on localhost serving files (with HTTP Range, like Hugging Face).
/// mirrors[name][path] = bytes; a missing entry is a 404.
class Mirrors {
  late HttpServer server;
  final files = <String, Map<String, List<int>>>{'a': {}, 'b': {}};
  int? dropAfter; // the next response for model.onnx is cut after this many bytes
  final requests = <String>[];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final segs = req.uri.pathSegments;
      final body = files[segs.first]?[segs.skip(1).join('/')];
      requests.add('${req.uri.path} ${req.headers.value('range') ?? ''}');
      if (body == null) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      var from = 0;
      final range = req.headers.value('range');
      if (range != null) {
        from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        if (from >= body.length) {
          req.response.statusCode = 416;
          await req.response.close();
          return;
        }
        req.response.statusCode = 206;
      }
      req.response.contentLength = body.length - from;
      final cut = segs.last == 'model.onnx' ? dropAfter : null;
      if (cut != null) {
        dropAfter = null;
        final socket = await req.response.detachSocket(); // headers out, then half the body, then gone
        socket.add(body.sublist(from, from + cut));
        await socket.flush();
        socket.destroy();
        return;
      }
      req.response.add(body.sublist(from));
      await req.response.close();
    });
  }

  String url(String name) => 'http://127.0.0.1:${server.port}/$name';
}

void main() {
  late Directory root;
  late Mirrors m;
  final rnd = Random(7);
  final big = List<int>.generate(3 << 20, (_) => rnd.nextInt(256));
  final x = utf8.encode('tokens'), y = utf8.encode('phonemes!');
  (String, int, String) entry(String path, List<int> b) => (path, b.length, sha256.convert(b).toString());
  final files = [entry('model.onnx', big), entry('tokens.txt', x), entry('espeak-ng-data/voices/!v/y', y)];

  setUp(() async {
    root = Directory.systemTemp.createTempSync('voice');
    m = Mirrors();
    await m.start();
  });
  tearDown(() async {
    await m.server.close(force: true);
    root.deleteSync(recursive: true);
  });

  Future<void> install(List<String> mirrors, {int? free, int attempts = 3, List<ModelProgress>? seen}) =>
      downloadModelFiles(Directory('${root.path}/kokoro'), mirrors, (p) => seen?.add(p),
          files: files, free: (_) => free, attempts: attempts);

  test('files come straight from the mirrors, each checked; a missing or wrong copy is taken from the next', () async {
    m.files['a'] = {'model.onnx': big, 'tokens.txt': utf8.encode('tampered')}; // no y; x is wrong
    m.files['b'] = {'model.onnx': big, 'tokens.txt': x, 'espeak-ng-data/voices/!v/y': y};
    final seen = <ModelProgress>[];
    await install([m.url('a'), m.url('b')], seen: seen);

    final dir = Directory('${root.path}/kokoro');
    expect(File('${dir.path}/model.onnx').readAsBytesSync(), big);
    expect(File('${dir.path}/tokens.txt').readAsBytesSync(), x);
    expect(File('${dir.path}/espeak-ng-data/voices/!v/y').readAsBytesSync(), y);
    expect(File('${dir.path}/.verified').existsSync(), isFalse);
    expect(Directory('${root.path}/kokoro.partial').existsSync(), isFalse, reason: 'nothing left behind');
    expect(m.requests.where((r) => r.startsWith('/a/model.onnx')).length, 1, reason: 'the first good mirror wins');
    expect(m.requests, contains(startsWith('/a/espeak-ng-data/voices/!v/y')));
    expect(m.requests, contains(startsWith('/b/espeak-ng-data/voices/!v/y')), reason: 'a has no y: b does');
    expect(seen.last.done, seen.last.total);
    expect(seen.last.files, 3);
    expect(seen.last.describe(), startsWith('Downloading · 3.1 of 3.1 MB · 3 of 3 files'));
  });

  test('a dropped connection: what was downloaded is kept, and the next try continues from there', () async {
    m.files['a'] = {'model.onnx': big, 'tokens.txt': x, 'espeak-ng-data/voices/!v/y': y};
    m.dropAfter = 1 << 20;
    Object? err;
    try {
      await install([m.url('a')], attempts: 1);
    } catch (e) {
      err = e;
    }
    expect(err, isNot(isA<MissingModelFile>()));
    final part = File('${root.path}/kokoro.partial/model.onnx');
    expect(part.lengthSync(), 1 << 20);
    expect(partialModelBytes(Directory('${root.path}/kokoro')), greaterThanOrEqualTo(1 << 20));

    m.requests.clear();
    await install([m.url('a')]);
    expect(m.requests, contains('/a/model.onnx bytes=${1 << 20}-'));
    expect(File('${root.path}/kokoro/model.onnx').readAsBytesSync(), big);
  });

  test('a file no mirror has: MissingModelFile (the app then falls back to the official archive)', () async {
    m.files['a'] = {'model.onnx': big, 'tokens.txt': x};
    await expectLater(install([m.url('a'), m.url('b')]), throwsA(isA<MissingModelFile>()));
  });

  test('not enough free space: says how much is needed before downloading anything', () async {
    m.files['a'] = {'model.onnx': big, 'tokens.txt': x, 'espeak-ng-data/voices/!v/y': y};
    await expectLater(
        install([m.url('a')], free: 1000000),
        throwsA(isA<NotEnoughSpace>()
            .having((e) => e.need, 'need', big.length + x.length + y.length + spaceMargin)
            .having((e) => '$e', 'message', contains('Free up'))));
    expect(m.requests, isEmpty);
  });
}
