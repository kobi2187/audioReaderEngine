import 'dart:math';

/// How far getting Isabella's voice has come: downloading her files (or, the old way, an archive
/// and then unpacking it, which takes minutes on a phone). Bytes, speed and time left, so it never looks stuck when it isn't,
/// and [stalledFor] says when it really is.
enum ModelPhase { download, unpack }

class ModelProgress {
  const ModelProgress(
    this.phase,
    this.done,
    this.total, {
    this.files = 0,
    this.totalFiles = 0,
    this.elapsed = Duration.zero,
    this.startBytes = 0,
    this.startFiles = 0,
    this.stalledFor = Duration.zero,
  });

  final ModelPhase phase;

  /// Bytes downloaded / written to disk so far, of [total] (0 = not known yet).
  final int done, total;

  /// Files unpacked / downloaded and checked so far, of [totalFiles] (0 = not counted).
  final int files, totalFiles;

  /// Since this phase (or this attempt at the download) started.
  final Duration elapsed;

  /// Bytes and files already there when it started (a resumed download): not counted in the speed.
  final int startBytes, startFiles;

  /// How long [done] hasn't moved.
  final Duration stalledFor;

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);

  double? get bytesPerSecond {
    final s = elapsed.inMilliseconds / 1000, n = done - startBytes;
    return s < 2 || n <= 0 ? null : n / s;
  }

  /// From the bytes still to come, or the files (hundreds of small ones take a request each,
  /// whatever their size), whichever will take longer.
  Duration? get left {
    final r = bytesPerSecond;
    if (r == null || total <= 0) return null;
    var seconds = (total - done).clamp(0, total) / r;
    final s = elapsed.inMilliseconds / 1000, n = files - startFiles;
    if (totalFiles > 0 && n > 0 && s >= 2) seconds = max(seconds, (totalFiles - files) / (n / s));
    return Duration(seconds: seconds.ceil());
  }

  bool get stalled => stalledFor.inSeconds >= 20;

  /// "Unpacking · 153 of 369 MB · 12 files · 8.4 MB/s · about 1 min left"
  String describe() => [
        phase == ModelPhase.download ? 'Downloading' : 'Unpacking',
        total > 0 ? '${_n(done)} of ${mb(total)}' : mb(done),
        if (totalFiles > 0)
          '$files of $totalFiles files'
        else if (phase == ModelPhase.unpack)
          '$files ${files == 1 ? 'file' : 'files'}',
        if (bytesPerSecond != null) '${(bytesPerSecond! / 1e6).toStringAsFixed(1)} MB/s',
        if (stalled)
          'no change for ${duration(stalledFor)}'
        else if (left != null)
          'about ${duration(left!)} left'
        else
          'working out the time left',
      ].join(' · ');

  @override
  String toString() => describe();
}

String mb(int bytes) => '${_n(bytes)} MB';
String _n(int bytes) => (bytes / 1e6).toStringAsFixed(bytes < 10e6 ? 1 : 0);

/// "40 s", "3 min", "1 h 5 min"
String duration(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds} s';
  if (d.inMinutes < 60) return '${(d.inSeconds / 60).round()} min';
  return '${d.inHours} h ${d.inMinutes % 60} min';
}
