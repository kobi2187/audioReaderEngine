import 'dart:io';
import 'package:http/http.dart' as http;

/// Downloads [url] into [part], continuing from whatever [part] already holds (HTTP Range).
/// [onProgress] gets the bytes in [part] so far and the full size.
/// Throws on drops/stalls; call again to resume. Returns normally only when the file is complete.
Future<void> resumableDownload(Uri url, File part, void Function(int got, int total) onProgress,
    {Duration stall = const Duration(seconds: 30)}) async {
  final have = part.existsSync() ? part.lengthSync() : 0;
  final client = http.Client();
  try {
    final req = http.Request('GET', url);
    if (have > 0) req.headers['Range'] = 'bytes=$have-';
    final res = await client.send(req).timeout(stall);

    if (res.statusCode == 416) return; // we already have all bytes
    if (res.statusCode != 200 && res.statusCode != 206) throw HttpStatusError(res.statusCode, url);
    final resumed = res.statusCode == 206;
    final start = resumed ? have : 0; // 200 = server ignored Range: restart from 0
    final total = res.contentLength == null ? 0 : start + res.contentLength!;

    final sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
    var got = start;
    try {
      // a stalled connection counts as a drop
      await for (final chunk in res.stream.timeout(stall)) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(got, total); // total 0: the server didn't say
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && got < total) throw Exception('Connection closed early ($got/$total)');
  } finally {
    client.close();
  }
}

/// The server answered, but not with the file (404: this mirror doesn't have it).
class HttpStatusError implements Exception {
  HttpStatusError(this.status, this.url);
  final int status;
  final Uri url;
  @override
  String toString() => 'Download HTTP $status';
}
