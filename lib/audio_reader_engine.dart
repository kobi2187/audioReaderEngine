/// The engine shared by participating-encoders (Project Gutenberg books) and mhReader (articles):
/// text into sentences, sentences into Isabella's voice (Kokoro TTS, on the phone), levelled and
/// encoded as 128 kbit/s mp3, named by hash so the same sentence is made once anywhere.
library;

export 'src/audio_out.dart';
export 'src/device.dart';
export 'src/disk_space.dart';
export 'src/engine_config.dart';
export 'src/model_archive.dart';
export 'src/model_files.dart';
export 'src/model_install.dart';
export 'src/model_progress.dart';
export 'src/mp3.dart';
export 'src/mp3_gain.dart';
export 'src/mp3_info.dart';
export 'src/ports.dart';
export 'src/resumable_download.dart';
export 'src/sentences.dart';
export 'src/speech.dart';
export 'src/speech_text.dart';
export 'src/tts.dart';
export 'src/voices.dart';
