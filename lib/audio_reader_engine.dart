/// The engine shared by participating-encoders (Project Gutenberg books) and mhReader (articles):
/// text into sentences, sentences into Isabella's voice (Kokoro TTS, on the phone), levelled and
/// encoded as 128 kbit/s mp3, named by hash so the same sentence is made once anywhere.
library;

export 'core.dart';
export 'src/audio_out.dart';
export 'src/device.dart';
export 'src/mp3.dart';
