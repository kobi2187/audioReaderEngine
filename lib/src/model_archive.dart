import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

/// Turns a finished model download into the installed model directory [modelDir].
///
/// The archive library picks the format from the file name, so the download (`*.part` while
/// incomplete) is first renamed to `.tar.bz2`. Extraction goes to a staging dir that is moved
/// into place only when complete, so a crash never leaves a half-installed model. A corrupt
/// archive is deleted so the next attempt downloads it again.
/// Where [installModelArchive] unpacks to before moving it into place (watched for progress).
Directory stagingDirFor(Directory modelDir) => Directory(p.join(modelDir.parent.path, '_staging'));

Future<void> installModelArchive(File download, Directory modelDir) async {
  final archive = download.path.endsWith('.tar.bz2')
      ? download
      : download.renameSync('${download.path.replaceFirst(RegExp(r'(\.tar\.bz2)?\.part$'), '')}.tar.bz2');
  final staging = stagingDirFor(modelDir);
  if (staging.existsSync()) staging.deleteSync(recursive: true);
  try {
    await extractFileToDisk(archive.path, staging.path); // contains <model dir name>/
  } catch (_) {
    archive.deleteSync();
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    rethrow;
  }
  final inner = Directory(p.join(staging.path, p.basename(modelDir.path)));
  if (!inner.existsSync()) {
    archive.deleteSync();
    staging.deleteSync(recursive: true);
    throw FormatException('archive has no ${p.basename(modelDir.path)}/ directory');
  }
  if (modelDir.existsSync()) modelDir.deleteSync(recursive: true);
  inner.renameSync(modelDir.path);
  staging.deleteSync(recursive: true);
  archive.deleteSync();
}
