import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'disk_space.dart';
import 'model_files.dart';
import 'model_progress.dart';
import 'resumable_download.dart';

/// Not enough free space for what's still to download.
class NotEnoughSpace implements Exception {
  NotEnoughSpace(this.need, this.free);
  final int need, free;
  @override
  String toString() => 'Isabella needs ${mb(need)} more space and this phone has ${mb(free)} free. '
      'Free up ${mb(need - free)} and tap Resume: what is already downloaded is kept.';
}

/// No mirror has this file (or only wrong copies of it).
class MissingModelFile implements Exception {
  MissingModelFile(this.path, this.why);
  final String path;
  final Object why;
  @override
  String toString() => 'No mirror has $path ($why)';
}

/// Room kept free beyond the files themselves (the database, the mp3s being made).
const spaceMargin = 30 * 1000 * 1000;

/// Downloads Isabella's files one by one into `<modelDir>.partial/`, checks each against the
/// official release ([files]: path, bytes, sha256), then moves the folder into place. No archive,
/// nothing to unpack: the most it ever takes on disk is the voice itself (~370 MB).
///
/// Resumes: checked files are listed in `.verified`, a half-downloaded one continues where it
/// stopped (HTTP Range). [mirrors] are tried in order, per file; a copy that doesn't match the
/// official one is thrown away. Throws [NotEnoughSpace] (before starting, or when the disk
/// fills up) and [MissingModelFile] when no mirror has a file.
Future<void> downloadModelFiles(
  Directory modelDir,
  List<String> mirrors,
  void Function(ModelProgress) onProgress, {
  List<(String, int, String)> files = modelFiles,
  int? Function(String path) free = freeBytes,
  int parallel = 8,
  int attempts = 8,
}) async {
  final staging = Directory('${modelDir.path}.partial')..createSync(recursive: true);
  final listFile = File(p.join(staging.path, '.verified'));
  final verified = listFile.existsSync() ? listFile.readAsLinesSync().toSet() : <String>{};
  final total = files.fold<int>(0, (n, f) => n + f.$2);

  File target(String path) => File(p.join(staging.path, path));
  int have(String path) => verified.contains(path)
      ? files.firstWhere((f) => f.$1 == path).$2
      : (target(path).existsSync() ? target(path).lengthSync() : 0);

  final inFlight = <String, int>{for (final f in files) f.$1: have(f.$1)};
  int done() => inFlight.values.fold(0, (n, b) => n + b);
  final start = done(), startFiles = verified.length;

  final need = total - start, room = free(staging.path);
  if (room != null && room < need + spaceMargin) throw NotEnoughSpace(need + spaceMargin, room);

  final clock = Stopwatch()..start(), still = Stopwatch()..start();
  var last = -1;
  void report() {
    final d = done();
    if (d != last) {
      last = d;
      still.reset();
    }
    onProgress(ModelProgress(ModelPhase.download, d, total,
        files: verified.length,
        totalFiles: files.length,
        elapsed: clock.elapsed,
        startBytes: start,
        startFiles: startFiles,
        stalledFor: still.elapsed));
  }

  Future<void> fetch((String, int, String) f) async {
    final (path, size, sha) = f;
    final file = target(path)..parent.createSync(recursive: true);
    Object? why, network;
    for (final mirror in mirrors) {
      final url = Uri.parse('$mirror/${path.split('/').map(Uri.encodeComponent).join('/')}');
      for (var attempt = 0; attempt < attempts; attempt++) {
        try {
          if (!file.existsSync() || file.lengthSync() < size) {
            await resumableDownload(url, file, (got, _) => inFlight[path] = got);
          }
          if (file.lengthSync() == size && await _sha256(file) == sha) {
            verified.add(path);
            listFile.writeAsStringSync('$path\n', mode: FileMode.append, flush: true);
            inFlight[path] = size;
            return;
          }
          why = 'not the official file';
          file.deleteSync(); // a wrong copy: this mirror is no good for it
          inFlight[path] = 0;
          break;
        } on HttpStatusError catch (e) {
          why = e;
          break; // this mirror doesn't have it
        } on FileSystemException catch (e) {
          if (e.osError?.errorCode == 28) throw NotEnoughSpace(total - done() + spaceMargin, free(staging.path) ?? 0);
          rethrow;
        } catch (e) {
          // the connection dropped: try again, from where it stopped
          network = e;
          if (attempt + 1 < attempts) await Future.delayed(Duration(seconds: 1 << attempt.clamp(0, 5)));
        }
      }
    }
    // only the network failing: stop, keep what's here, resume later (not the archive fallback)
    if (network != null) throw network;
    throw MissingModelFile(path, why ?? 'no mirrors');
  }

  report();
  final timer = Timer.periodic(const Duration(seconds: 1), (_) => report());
  try {
    final queue = [
      for (final f in files)
        if (!verified.contains(f.$1)) f
    ];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        await fetch(queue.removeAt(0));
        report();
      }
    }

    // the big model file on its own connection, the small ones a few at a time beside it
    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
  } finally {
    timer.cancel();
  }

  listFile.deleteSync();
  if (modelDir.existsSync()) modelDir.deleteSync(recursive: true);
  staging.renameSync(modelDir.path);
  onProgress(ModelProgress(ModelPhase.download, total, total,
      files: files.length, totalFiles: files.length, elapsed: clock.elapsed, startBytes: start));
}

/// Bytes already downloaded towards [modelDir] by an unfinished [downloadModelFiles].
int partialModelBytes(Directory modelDir) {
  final staging = Directory('${modelDir.path}.partial');
  if (!staging.existsSync()) return 0;
  return staging.listSync(recursive: true).whereType<File>().fold(0, (n, f) => n + f.lengthSync());
}

/// Big files are hashed off the UI thread (345 MB takes seconds on a phone).
Future<String> _sha256(File f) async {
  Future<String> hash(String path) async => (await sha256.bind(File(path).openRead()).first).toString();
  if (f.lengthSync() < 1 << 20) return hash(f.path);
  final path = f.path;
  return Isolate.run(() => hash(path));
}
