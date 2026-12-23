import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;
import 'engine_config.dart';
import 'voices.dart';
export 'model_install.dart' show NotEnoughSpace;
export 'model_progress.dart';
import 'disk_space.dart';
import 'model_archive.dart';
import 'model_install.dart';
import 'model_progress.dart';
import 'ports.dart';
import 'resumable_download.dart';
import 'speech.dart';

/// On-device Kokoro synthesis (sherpa-onnx) running in its own isolate so the UI never stalls.
class TtsEngine implements CancellableSynthesizer {
  /// [baseDir]: where the model lives (the app: its support directory; the CLI: a cache dir).
  /// [nativeLibDir]: where libsherpa-onnx-c-api.so is, when the OS can't find it by name
  /// (desktop; on Android it's packaged with the app). No Flutter in here: the CLI shares it.
  TtsEngine({required this.baseDir, this.nativeLibDir, this.voice = isabella});

  /// Who speaks (its model and speaker).
  final Voice voice;
  final Future<Directory> Function() baseDir;
  final String? nativeLibDir;
  Isolate? _iso;
  SendPort? _send;
  final _pending = <int, Completer<String>>{};
  int _next = 0;

  /// Shared with the synthesis isolate, which is busy inside native code and can't take messages:
  /// set to 1 to stop the paragraph being spoken (the engine checks it after every sentence).
  Pointer<Int32>? _stop;

  Future<Directory> _modelDir() async {
    final base = await baseDir();
    return Directory(p.join(base.path, voice.modelDir));
  }

  Future<bool> modelInstalled() async => File(p.join((await _modelDir()).path, 'model.onnx')).existsSync();

  /// What's on disk from an earlier, unfinished install: bytes of a partial download, or a
  /// finished download that wasn't unpacked yet (the app was closed while unpacking).
  Future<({int partial, bool downloaded})> pendingInstall() async {
    final parent = (await _modelDir()).parent.path;
    final part = File('$parent/model.tar.bz2.part');
    return (
      partial: partialModelBytes(await _modelDir()) + (part.existsSync() ? part.lengthSync() : 0),
      downloaded: File('$parent/model.tar.bz2').existsSync(), // the old way: an archive to unpack
    );
  }

  /// Gets the model (360 files, ~370 MB) once, straight from the mirrors file by file, each one
  /// checked against the official release (see [downloadModelFiles]): nothing to unpack, and it
  /// never needs more disk than the voice itself. Only if no mirror has a file does it fall back
  /// to the official archive (~320 MB download, then unpacked: twice the space, minutes longer).
  /// Reports bytes, files, speed and time left. Throws [NotEnoughSpace] with how much to free.
  /// The partial file survives network loss / app restarts and the download resumes where it
  /// stopped (HTTP Range); drops are retried automatically with backoff.
  /// The unpacking (bzip2: a few minutes on a phone) runs in a background isolate (on the UI
  /// thread it froze the app); its progress is measured from the files growing on disk.
  Future<void> installModel(void Function(ModelProgress) onProgress) async {
    final dir = await _modelDir();
    if (await modelInstalled()) return;
    final part = File('${dir.parent.path}/model.tar.bz2.part');
    final done = File('${dir.parent.path}/model.tar.bz2'); // downloaded, not yet unpacked

    Future<void> unpack(File archive) async {
      final staging = stagingDirFor(dir);
      final clock = Stopwatch()..start();
      var last = -1, since = Stopwatch()..start();
      void report() {
        var bytes = 0, files = 0;
        if (staging.existsSync()) {
          try {
            for (final e in staging.listSync(recursive: true)) {
              if (e is File) {
                files++;
                bytes += e.statSync().size;
              }
            }
          } on FileSystemException {/* moved into place meanwhile */}
        }
        if (bytes != last) {
          last = bytes;
          since.reset();
        }
        onProgress(ModelProgress(ModelPhase.unpack, bytes, EngineConfig.modelUnpackedBytes,
            files: files, elapsed: clock.elapsed, stalledFor: since.elapsed));
      }

      report();
      final timer = Timer.periodic(const Duration(seconds: 1), (_) => report());
      try {
        await Isolate.run(() => installModelArchive(archive, dir));
      } finally {
        timer.cancel();
      }
      onProgress(ModelProgress(ModelPhase.unpack, EngineConfig.modelUnpackedBytes, EngineConfig.modelUnpackedBytes,
          files: dir.listSync(recursive: true).whereType<File>().length, elapsed: clock.elapsed));
    }

    if (done.existsSync()) {
      // a complete archive from an earlier version of the app: unpacking it is quicker than
      // downloading again
      try {
        return await unpack(done);
      } catch (_) {/* corrupt: it was deleted */}
    }
    // half an archive from an earlier version: the files are fetched directly now
    if (part.existsSync()) part.deleteSync();

    try {
      return await downloadModelFiles(dir, EngineConfig.modelMirrors, onProgress);
    } on MissingModelFile {
      // the mirrors are gone: the official archive (bigger on disk while it is unpacked)
    }

    final room = freeBytes(dir.parent.path);
    const need = EngineConfig.modelDownloadBytes + EngineConfig.modelUnpackedBytes + spaceMargin;
    if (room != null && room < need) throw NotEnoughSpace(need, room);
    for (var attempt = 0;; attempt++) {
      try {
        final start = part.existsSync() ? part.lengthSync() : 0;
        final clock = Stopwatch()..start();
        await resumableDownload(Uri.parse(EngineConfig.modelUrl), part, (got, total) {
          onProgress(ModelProgress(ModelPhase.download, got, total, elapsed: clock.elapsed, startBytes: start));
        });
        break;
      } catch (e) {
        if (attempt >= 30) rethrow; // the partial file is kept for the next manual try
        await Future.delayed(Duration(seconds: (2 << attempt.clamp(0, 4)))); // 2..32 s
      }
    }
    await unpack(part);
  }

  Future<void> start() async {
    if (_send != null) return;
    if (!await modelInstalled()) throw StateError('Kokoro model is not installed');
    final dir = (await _modelDir()).path;
    final ready = ReceivePort();
    _stop ??= calloc<Int32>();
    _iso = await Isolate.spawn(
        _entry, [ready.sendPort, dir, nativeLibDir ?? '', _stop!.address, voice.speakerId, voice.engine.index]);
    final events = ready.asBroadcastStream();
    final first = await events.first.timeout(const Duration(minutes: 2));
    if (first is! SendPort) {
      _iso?.kill();
      _iso = null;
      throw StateError('Kokoro failed to load: $first');
    }
    _send = first;
    events.listen((m) {
      final c = _pending.remove(m[0] as int);
      if (c == null) return;
      if (m[2] == null) {
        c.complete(m[1] as String);
      } else {
        c.completeError(m[2] == _cancelled ? SynthesisCancelled() : m[2] as String);
      }
    });
  }

  /// Synthesizes [text] into a WAV file at [wavPath]: what the voice is given is [speakable] text,
  /// and what it says is levelled to the same loudness as every other paragraph ([levelSpeech]).
  @override
  Future<void> synthesizeToWav(String text, String wavPath) async {
    await start();
    final id = _next++;
    final c = _pending[id] = Completer<String>();
    _stop!.value = 0; // one paragraph at a time (BlockService), so this is the one now starting
    _send!.send([id, speakable(text), wavPath]);
    await c.future;
  }

  /// Stops the paragraph being synthesized after its current sentence.
  @override
  void cancelCurrent() => _stop?.value = 1;

  static const _cancelled = '\u0000cancelled';

  void dispose() => _iso?.kill(priority: Isolate.immediate);

  static void _entry(List<Object> args) {
    final main = args[0] as SendPort;
    final dir = args[1] as String;
    final stop = Pointer<Int32>.fromAddress(args[3] as int);
    final sherpa.OfflineTts tts;
    try {
      final lib = args[2] as String;
      sherpa.initBindings(lib.isEmpty ? null : lib);
      // one model config per VoiceEngine (only Kokoro so far)
      assert(VoiceEngine.values[args[5] as int] == VoiceEngine.kokoro);
      tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
            model: p.join(dir, 'model.onnx'),
            voices: p.join(dir, 'voices.bin'),
            tokens: p.join(dir, 'tokens.txt'),
            dataDir: p.join(dir, 'espeak-ng-data'),
          ),
          numThreads: 2,
          provider: 'cpu',
          debug: false, // its default dumps every paragraph (in hex) to the log
        ),
      ));
    } catch (e) {
      main.send('$e'); // instead of a SendPort: start() reports it rather than waiting forever
      return;
    }
    final port = ReceivePort();
    main.send(port.sendPort);
    port.listen((m) {
      final msg = m as List;
      try {
        // after each sentence: 0 = stop here (the listener moved on), 1 = go on
        final audio = tts.generateWithConfig(
            text: msg[1] as String,
            config: sherpa.OfflineTtsGenerationConfig(sid: args[4] as int, speed: 1.0),
            onProgress: (_, __) => stop.value == 0 ? 1 : 0);
        if (stop.value != 0) {
          main.send([msg[0], '', _cancelled]);
          return;
        }
        File(msg[2] as String).writeAsBytesSync(_wav(levelSpeech(audio.samples, audio.sampleRate), audio.sampleRate));
        main.send([msg[0], msg[2], null]);
      } catch (e) {
        main.send([msg[0], '', '$e']);
      }
    });
  }

  static Uint8List _wav(Float32List s, int rate) {
    final data = ByteData(44 + s.length * 2);
    void str(int o, String v) {
      for (var i = 0; i < v.length; i++) {
        data.setUint8(o + i, v.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    data.setUint32(4, 36 + s.length * 2, Endian.little);
    str(8, 'WAVEfmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little); // PCM
    data.setUint16(22, 1, Endian.little); // mono
    data.setUint32(24, rate, Endian.little);
    data.setUint32(28, rate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    str(36, 'data');
    data.setUint32(40, s.length * 2, Endian.little);
    for (var i = 0; i < s.length; i++) {
      data.setInt16(44 + i * 2, (s[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }
}
