/// What both readers (participating-encoders, mhReader) share about the audio: the voice, the
/// model, and how a sentence's mp3 is made. Everything here that changes the sound is part of the
/// block hash ([blockHash]), so audio made differently is never mixed up: the platform shares
/// sentences between the apps by hash alone.
class EngineConfig {
  /// What a block's audio is made by: the Kokoro model release, then the revision of what is done
  /// around it ([speakable], [levelSpeech]). A new revision means every block is made again.
  /// 2: no static at the end of quotes, -18 LUFS. 3: speech compressed (3:1) before levelling, so
  /// short sentences match long ones. 4: one pace for every sentence (a sentence more than 10 %
  /// faster or slower than Isabella's usual pace is made again at a speed that evens it out).
  static const kokoroVersion = 'kokoro-en-v0_19-4';

  /// Gemini's text-to-speech model for the online voice (Leda), and its version: the model, then
  /// the revision of what is done around it, as for [kokoroVersion]. Part of every block hash.
  /// The full Flash, not Flash-Lite (gemini-3.8-flash-lite-tts: a third cheaper, but Leda sounds
  /// different there, and it reads fewer languages).
  static const geminiModel = 'gemini-3.8-flash-tts';
  static const geminiVersion = '$geminiModel$geminiRevision';
  static const geminiRevision = '-1';

  /// Gemini voice name of [leda] (one of Gemini's 30 prebuilt voices).
  static const geminiVoice = 'Leda';

  /// The silence playback may add after a sentence when making them is slower than reading them
  /// (CatchUp): at most this long.
  static const maxCatchUpPause = Duration(seconds: 4);
  static const modelUrl = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-en-v0_19.tar.bz2';
  static const modelDirName = 'kokoro-en-v0_19';

  /// Where the voice's files are fetched one by one (no archive to unpack). Copies of the
  /// official release made by others: every file is checked against the official SHA-256
  /// (model_files.dart), so a mirror can't change a byte. Tried in order, per file.
  static const modelMirrors = [
    'https://huggingface.co/Mer0vin8ian/kokoro-en-v0_19/resolve/main',
    'https://huggingface.co/abastian/kokoro-en-v0_19/resolve/main',
  ];

  /// Size of the download (resumed downloads show progress before the server answers).
  static const modelDownloadBytes = 319625534;

  /// Size of the model once unpacked (360 files): the unpacking progress bar's 100 %.
  static const modelUnpackedBytes = 369315617;

  /// British English, female "Isabella". Part of the block hash.
  static const voice = 'bf_isabella';

  /// Speaker id of [voice] inside kokoro-en-v0_19 (voices.bin order:
  /// af, af_bella, af_nicole, af_sarah, af_sky, am_adam, am_michael,
  /// bf_emma, bf_isabella, bm_george, bm_lewis).
  static const speakerId = 8;

  static const mp3BitrateKbps = 128;

  /// Everything the apps play is this loud (integrated loudness, EBU R128 / ITU BS.1770).
  static const loudnessLufs = -18.0;

  /// ...with peaks under this (dBFS).
  static const maxPeakDb = -1.5;

  /// Kokoro speaks at most about this much (UTF-8 bytes) in one go: a longer sentence is cut
  /// where a reader would breathe ([splitLong]).
  static const maxBlockBytes = 900;

  /// Background work (anything but the next minutes of what is being listened to) needs a
  /// charger, or at least this much battery...
  static const minBatteryPercent = 90;

  /// ...and a battery temperature below this (°C), and Battery Saver off. A warm phone or Battery
  /// Saver also stops preparing ahead for the listener: playing makes what it needs itself.
  static const maxBatteryTempC = 38.0;

  /// Unplugged and below this, nothing is prepared ahead at all (playing still makes the
  /// sentence being read and the next few).
  static const lowBatteryPercent = 20;
}
