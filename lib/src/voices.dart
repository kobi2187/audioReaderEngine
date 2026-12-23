import 'engine_config.dart';

/// The voices the app reads with, and which books each can read.
///
/// Room for more: another Kokoro speaker, another language, another engine. A new voice is an
/// entry in [voices] (its id and version go into every block hash, so each voice's audio is kept
/// apart, on the phone and on the platform), the model behind it (downloaded like Isabella's), and,
/// for a new [VoiceEngine], its sherpa-onnx model config in TtsEngine. Books in a language no
/// voice reads are still listed and readable (LibriVox recordings), never made into audio.
enum VoiceEngine {
  /// Kokoro (sherpa-onnx's OfflineTtsKokoroModelConfig).
  kokoro,
}

class Voice {
  const Voice({
    required this.id,
    required this.name,
    required this.description,
    required this.languages,
    required this.engine,
    required this.version,
    required this.modelDir,
    required this.speakerId,
  });

  /// Part of every block hash ("bf_isabella").
  final String id;
  final String name;

  /// For people: "British English · Kokoro".
  final String description;

  /// Gutenberg language codes this voice reads.
  final Set<String> languages;
  final VoiceEngine engine;

  /// The model release and the app's audio revision: part of every block hash.
  final String version;

  /// The model's directory (under the app's support directory).
  final String modelDir;

  /// The speaker inside a multi-speaker model.
  final int speakerId;
}

const isabella = Voice(
  id: EngineConfig.voice,
  name: 'Isabella',
  description: 'British English · Kokoro',
  languages: {'en'},
  engine: VoiceEngine.kokoro,
  version: EngineConfig.kokoroVersion,
  modelDir: EngineConfig.modelDirName,
  speakerId: EngineConfig.speakerId,
);

/// Every voice; the first is the default.
const voices = [isabella];

/// The voice that reads a book in [language] (a Gutenberg code; null: not known, which for
/// Gutenberg's catalogue and the listener's own files means English). Null: no voice yet.
Voice? voiceFor(String? language) {
  final l = language ?? 'en';
  for (final v in voices) {
    if (v.languages.contains(l)) return v;
  }
  return null;
}

/// A book in a language none of our voices reads (yet).
class NoVoice implements Exception {
  NoVoice(this.language);
  final String? language;
  String get languageName => languageNames[language] ?? language ?? 'this language';
  @override
  String toString() => 'No voice reads $languageName yet. A LibriVox recording may: see the voice menu.';
}

/// Names of Gutenberg's languages (for "No voice for French yet" and for reading "(French)" in
/// catalogue titles).
const languageNames = {
  'en': 'English', 'fr': 'French', 'de': 'German', 'es': 'Spanish', 'it': 'Italian', //
  'pt': 'Portuguese', 'nl': 'Dutch', 'fi': 'Finnish', 'sv': 'Swedish', 'la': 'Latin',
  'da': 'Danish', 'no': 'Norwegian', 'pl': 'Polish', 'hu': 'Hungarian', 'el': 'Greek',
  'eo': 'Esperanto', 'zh': 'Chinese', 'ja': 'Japanese', 'ru': 'Russian', 'ca': 'Catalan',
  'cy': 'Welsh', 'tl': 'Tagalog', 'he': 'Hebrew', 'cs': 'Czech', 'ga': 'Irish', 'is': 'Icelandic',
};
