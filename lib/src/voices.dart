import 'engine_config.dart';
import 'pace.dart';
import 'speech_text.dart';

/// The voices the app reads with, and which books each can read.
///
/// Room for more: another Kokoro speaker, another language, another engine. A new voice is an
/// entry in [voices] (its id and version go into every block hash, so each voice's audio is kept
/// apart, on the phone and on the platform), the model behind it (downloaded like Isabella's), and,
/// for a new [VoiceEngine], its sherpa-onnx model config in TtsEngine. Books in a language no
/// voice reads are still listed and readable (LibriVox recordings), never made into audio.
enum VoiceEngine {
  /// Kokoro (sherpa-onnx's OfflineTtsKokoroModelConfig), on the phone.
  kokoro,

  /// Google's Gemini text-to-speech, online, with the listener's own API key (GeminiTts).
  gemini,
}

class Voice {
  const Voice({
    required this.id,
    required this.name,
    required this.description,
    required this.languages,
    required this.engine,
    required this.version,
    this.modelDir = '',
    this.speakerId = 0,
    this.pace,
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

  /// The voice's usual pace: a sentence that comes out faster or slower is made again at a speed
  /// that evens it out ([Pace]). Null: as the voice says it.
  final Pace? pace;

  /// Made online (needs the network, and an API key with credit), not on the phone.
  bool get online => engine == VoiceEngine.gemini;

  /// The hash of [text] in this voice ([blockHash]): Leda's sentences and Isabella's are kept apart.
  String hashOf(String text) => blockHash(text, voice: id, version: version);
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
  pace: isabellaPace,
);

/// Gemini's "Leda", read with the listener's own Gemini API key while it has credit (GeminiTts,
/// CreditedSynthesizer): Isabella reads on when it runs out (English; nobody else reads the other
/// languages yet). The languages are those Google lists for the Flash model; Gemini detects
/// which one a text is in (https://ai.google.dev/gemini-api/docs/speech-generation).
const leda = Voice(
  id: 'gemini_leda',
  name: 'Leda',
  description: 'Gemini · online, with your API key',
  languages: {
    'en', 'fr', 'de', 'es', 'it', 'pt', 'nl', 'fi', 'sv', 'da', 'no', 'pl', 'hu', 'el', //
    'zh', 'ja', 'ru', 'ca', 'cs', 'he', 'ar', 'tr', 'ro', 'bg', 'hr', 'sr', 'sk', 'et', 'lv', 'hi', 'bn', //
    'ta', 'te', 'ml', 'mr', 'gu', 'kn', 'pa', 'fa', 'id', 'vi', 'ko', 'hy', 'be', 'mk', 'eu', 'gl', 'is', //
    'sl', 'lt', 'sq', 'th', 'my', 'ka', 'az', 'bs', 'as', 'or', 'ms', 'tl', 'jv', 'ban', 'min',
  },
  engine: VoiceEngine.gemini,
  version: EngineConfig.geminiVersion,
);

/// Leda as another Gemini model speaks her: the same voice to the listener, but every model's
/// audio has hashes of its own.
Voice ledaOn(String model) => model == EngineConfig.geminiModel
    ? leda
    : Voice(
        id: leda.id,
        name: leda.name,
        description: leda.description,
        languages: leda.languages,
        engine: leda.engine,
        version: '$model${EngineConfig.geminiRevision}',
      );

/// Every voice made on the phone; the first is the default.
const voices = [isabella];

/// Voices made online with the listener's own key: offered, never the default.
const onlineVoices = [leda];

/// The voice that reads a book in [language] (a Gutenberg code; null: not known, which for
/// Gutenberg's catalogue and the listener's own files means English). Null: no voice yet.
/// [online]: the online voices may read too, when none of the phone's does (the listener chose
/// one and gave their key).
Voice? voiceFor(String? language, {bool online = false}) {
  final l = language ?? 'en';
  for (final v in [...voices, if (online) ...onlineVoices]) {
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
  'ar': 'Arabic', 'tr': 'Turkish', 'ro': 'Romanian', 'bg': 'Bulgarian', 'hr': 'Croatian', 'sr': 'Serbian',
  'sk': 'Slovak', 'sl': 'Slovenian', 'et': 'Estonian', 'lv': 'Latvian', 'lt': 'Lithuanian', 'uk': 'Ukrainian',
  'be': 'Belarusian', 'mk': 'Macedonian', 'sq': 'Albanian', 'eu': 'Basque', 'gl': 'Galician', 'hy': 'Armenian',
  'ka': 'Georgian', 'az': 'Azerbaijani', 'fa': 'Persian', 'hi': 'Hindi', 'bn': 'Bengali', 'ta': 'Tamil',
  'te': 'Telugu', 'ml': 'Malayalam', 'mr': 'Marathi', 'gu': 'Gujarati', 'kn': 'Kannada', 'pa': 'Punjabi',
  'as': 'Assamese', 'or': 'Odia', 'sa': 'Sanskrit', 'id': 'Indonesian', 'vi': 'Vietnamese', 'ko': 'Korean',
  'th': 'Thai', 'yi': 'Yiddish', 'br': 'Breton', 'fo': 'Faroese', 'bs': 'Bosnian',
  'my': 'Burmese', 'ms': 'Malay', 'jv': 'Javanese', 'ban': 'Balinese', 'min': 'Minangkabau',
};
