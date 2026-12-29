/// The engine without Flutter or its plugins (sherpa-onnx is plain FFI): sentences, hashes, the
/// voices (Kokoro on the phone and its download, Gemini online with the listener's key), levelling,
/// one pace for every sentence, catching up while playing, mp3 frames and gain. For command-line
/// tools and isolates; apps import audio_reader_engine.dart, which adds the phone's audio, device
/// and mp3 encoder.
library;

export 'src/catch_up.dart';
export 'src/disk_space.dart';
export 'src/engine_config.dart';
export 'src/gemini_tts.dart';
export 'src/model_archive.dart';
export 'src/model_files.dart';
export 'src/model_install.dart';
export 'src/model_progress.dart';
export 'src/mp3_gain.dart';
export 'src/mp3_info.dart';
export 'src/pace.dart';
export 'src/ports.dart';
export 'src/resumable_download.dart';
export 'src/sentences.dart';
export 'src/speech.dart';
export 'src/speech_text.dart';
export 'src/tts.dart';
export 'src/voices.dart';
export 'src/wav.dart';
