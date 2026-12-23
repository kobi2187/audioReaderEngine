import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

void main() {
  test('resumes after the connection is cut instead of restarting', () async {
    final data = List<int>.generate(100000, (i) => i % 251);
    var cut = true;
    final ranges = <String?>[];
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      final range = r.headers.value('range');
      ranges.add(range);
      final from = range == null ? 0 : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
      r.response.statusCode = range == null ? 200 : 206;
      r.response.contentLength = data.length - from;
      if (cut) {
        cut = false;
        final sock = await r.response.detachSocket(writeHeaders: true);
        sock.add(data.sublist(from, from + 40000)); // send 40 kB then die
        await sock.flush();
        sock.destroy();
        return;
      }
      r.response.add(data.sublist(from));
      await r.response.close();
    });

    final dir = Directory.systemTemp.createTempSync();
    final part = File('${dir.path}/m.part');
    final url = Uri.parse('http://127.0.0.1:${server.port}/m');

    await expectLater(resumableDownload(url, part, (_, __) {}), throwsA(anything));
    expect(part.lengthSync(), greaterThan(0));
    expect(part.lengthSync(), lessThan(data.length));

    await resumableDownload(url, part, (_, __) {});
    expect(part.readAsBytesSync(), data);
    expect(ranges.first, isNull);
    expect(ranges.last, startsWith('bytes='));
    await server.close(force: true);
  });
}
