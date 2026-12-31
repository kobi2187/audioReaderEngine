import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'engine_config.dart';
import 'ports.dart';
import 'speech.dart';
import 'voices.dart';
import 'wav.dart';

/// Gemini's text-to-speech (online), with the listener's own API key: one sentence per request,
/// in Gemini's "Leda" voice by default. What it says is levelled like every other voice's
/// ([levelSpeech]) and written as WAV, so the rest (mp3, upload, playback) is the same.
///
/// The key is from Google AI Studio (aistudio.google.com, "Get API key"), on a project with
/// billing or free quota: a Gemini app subscription (Google AI Pro) is a different thing and
/// doesn't pay for the API. Nobody can ask Google how much credit is left, so it is found out by
/// asking: [GeminiOutOfCredit] when Gemini refuses for quota or billing, [GeminiKeyRejected]
/// when the key is wrong. [CreditedSynthesizer] reads on with Kokoro then.
class GeminiTts implements CancellableSynthesizer {
  GeminiTts(this.apiKey,
      {http.Client? client,
      this.model = _model,
      this.voiceName = EngineConfig.geminiVoice,
      this.timeout = const Duration(seconds: 60),
      Uri? endpoint})
      : _client = client ?? http.Client(),
        _endpoint = endpoint ?? Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/');

  /// The listener's key (read on every request, so a new key counts at once).
  final String Function() apiKey;

  /// Gemini's name for the model that speaks, read on every request like the key. A name Gemini
  /// doesn't know is a [GeminiUnavailable] with Google's own words.
  final String Function() model;
  static String _model() => EngineConfig.geminiModel;
  final String voiceName;
  final Duration timeout;
  final http.Client _client;
  final Uri _endpoint;
  bool _cancel = false;

  /// The request for [text] (also what the tests check).
  Map<String, Object?> body(String text) => {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': text}
            ]
          }
        ],
        'generationConfig': {
          'responseModalities': ['AUDIO'],
          'speechConfig': {
            'voiceConfig': {'voice': voiceName}
          },
        },
      };

  @override
  Future<void> synthesizeToWav(String text, String wavPath) async {
    _cancel = false;
    final key = apiKey().trim();
    if (key.isEmpty) throw GeminiKeyRejected('no Gemini API key');
    final http.Response r;
    try {
      r = await _client
          .post(
              Uri.parse(
                  '$_endpoint${Uri.encodeComponent(model())}:generateContent') /* not resolve: the colon would read as a scheme */,
              headers: {'x-goog-api-key': key, 'content-type': 'application/json'},
              body: jsonEncode(body(speakable(text))))
          .timeout(timeout);
    } on TimeoutException {
      throw GeminiUnavailable('Gemini took longer than ${timeout.inSeconds} s');
    } on SocketException catch (e) {
      throw GeminiUnavailable('no connection to Gemini (${e.message})');
    } on http.ClientException catch (e) {
      throw GeminiUnavailable('no connection to Gemini (${e.message})');
    }
    if (_cancel) throw SynthesisCancelled();
    if (r.statusCode != 200) throw geminiError(r.statusCode, r.body, retryAfter: r.headers['retry-after']);
    if (!await _write(r.bodyBytes, wavPath)) throw GeminiUnavailable('Gemini sent no audio for this sentence');
  }

  /// Levels the audio of an answer into [wavPath], off the app's main thread (it would make the
  /// screen stutter). False if the answer holds none.
  static Future<bool> _write(Uint8List json, String wavPath) => Isolate.run(() {
        final pcm = audioOf(json);
        if (pcm == null || pcm.samples.isEmpty) return false;
        File(wavPath).writeAsBytesSync(wavBytes(levelSpeech(pcm.samples, pcm.rate), pcm.rate));
        return true;
      });

  /// The request can't be stopped halfway: what comes back is dropped.
  @override
  void cancelCurrent() => _cancel = true;

  /// The audio in a generateContent answer: a WAV (Gemini's default) or headerless 16-bit PCM
  /// ("audio/L16;codec=pcm;rate=24000"). Null if there is none.
  static Pcm? audioOf(Uint8List json) {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(json));
    } on FormatException {
      return null;
    }
    final parts = ((((j as Map?)?['candidates'] as List?)?.firstOrNull as Map?)?['content'] as Map?)?['parts'] as List?;
    for (final part in parts ?? const []) {
      final inline = (part as Map)['inlineData'] as Map?;
      final data = inline?['data'] as String?;
      if (data == null) continue;
      final bytes = base64.decode(data);
      final wav = readWav(bytes);
      if (wav != null) return wav;
      final mime = (inline!['mimeType'] as String? ?? '').toLowerCase();
      final rate = int.tryParse(RegExp(r'rate=(\d+)').firstMatch(mime)?.group(1) ?? '') ?? 24000;
      return (samples: pcm16(bytes), rate: rate);
    }
    return null;
  }
}

/// Gemini didn't make the sentence.
class GeminiError implements Exception {
  GeminiError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Out of quota or credit (429 RESOURCE_EXHAUSTED; billing or prepaid credit used up): it may
/// work again later ([retryAfter], when Gemini says).
class GeminiOutOfCredit extends GeminiError {
  GeminiOutOfCredit(super.message, {this.retryAfter});
  final Duration? retryAfter;
}

/// The key is wrong, revoked, or not allowed to use the model: it won't work until it changes.
class GeminiKeyRejected extends GeminiError {
  GeminiKeyRejected(super.message);
}

/// No connection, a timeout, Gemini down or busy, or no audio for this one sentence: try again soon.
class GeminiUnavailable extends GeminiError {
  GeminiUnavailable(super.message);
}

/// What an error answer from the Gemini API means for us.
GeminiError geminiError(int status, String body, {String? retryAfter}) {
  var message = 'HTTP $status';
  var code = '';
  final reasons = <String>{};
  try {
    final e = (jsonDecode(body) as Map)['error'] as Map;
    message = e['message'] as String? ?? message;
    code = e['status'] as String? ?? '';
    for (final d in (e['details'] as List?) ?? const []) {
      final reason = (d as Map)['reason'];
      if (reason is String) reasons.add(reason);
    }
  } catch (_) {/* not Google's JSON: the status alone */}
  final m = message.toLowerCase();
  final keyProblem = reasons.any((r) => r.startsWith('API_KEY')) ||
      status == 401 ||
      (status == 403 && !m.contains('billing') && !m.contains('credit') && !m.contains('quota'));
  if (keyProblem) return GeminiKeyRejected('Gemini refused the key: $message');
  if (status == 429 ||
      status == 402 ||
      code == 'RESOURCE_EXHAUSTED' ||
      m.contains('billing') ||
      m.contains('credit') ||
      m.contains('quota')) {
    final s = int.tryParse(retryAfter ?? '');
    return GeminiOutOfCredit('Gemini is out of credit or quota: $message',
        retryAfter: s == null ? null : Duration(seconds: s));
  }
  return GeminiUnavailable('Gemini: $message');
}

/// Reads with [online] (Gemini's Leda) while it can, with [local] (Kokoro's Isabella) otherwise,
/// one sentence at a time: out of credit, it waits [creditRetry] before asking Gemini again
/// (Gemini's daily quotas start again at midnight, Pacific time; prepaid credit when topped up);
/// a rejected key waits for a new key; no connection, [unavailableRetry].
///
/// The voice is part of a sentence's hash, so the app names the file after [voice] (the voice the
/// next sentence will be made with) and, once made, after what [synthesize] answers: the voice
/// that actually made it (Isabella, if Gemini refused just then).
class CreditedSynthesizer implements CancellableSynthesizer {
  CreditedSynthesizer({
    required this.online,
    required this.local,
    this.onlineVoice = leda,
    this.localVoice = isabella,
    this.enabled = _yes,
    this.keyId = _none,
    this.creditRetry = const Duration(hours: 1),
    this.unavailableRetry = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Synthesizer online;
  final CancellableSynthesizer local;
  final Voice onlineVoice, localVoice;

  /// The listener chose the online voice (and gave a key).
  final bool Function() enabled;

  /// Which key is set (a changed key is tried again at once, even if the old one was refused).
  final String Function() keyId;
  final Duration creditRetry, unavailableRetry;
  final DateTime Function() _clock;
  static bool _yes() => true;
  static String _none() => '';

  DateTime? _waitUntil;
  String? _rejectedKey;

  /// Why the online voice isn't reading now (for the settings screen), or null if it is.
  String? get pausedBecause => _paused;
  String? _paused;

  /// The voice the next sentence will be made with.
  Voice get voice => _useOnline ? onlineVoice : localVoice;

  bool get _useOnline {
    if (!enabled()) return false;
    if (_rejectedKey != null && _rejectedKey == keyId()) return false;
    final w = _waitUntil;
    return w == null || !_clock().isBefore(w);
  }

  /// Tries the online voice again at the next sentence, whatever stopped it (the listener added
  /// credit, or allowed the key to use the model).
  void retry() {
    _waitUntil = null;
    _rejectedKey = null;
    _paused = null;
  }

  /// Makes [text] into [wavPath] and answers the voice that made it.
  Future<Voice> synthesize(String text, String wavPath) async {
    if (_useOnline) {
      try {
        await online.synthesizeToWav(text, wavPath);
        _waitUntil = null;
        _paused = null;
        return onlineVoice;
      } on GeminiKeyRejected catch (e) {
        _rejectedKey = keyId();
        _paused = '$e';
      } on GeminiOutOfCredit catch (e) {
        _waitUntil = _clock().add(e.retryAfter ?? creditRetry);
        _paused = '$e';
      } on GeminiUnavailable catch (e) {
        _waitUntil = _clock().add(unavailableRetry);
        _paused = '$e';
      }
    }
    await local.synthesizeToWav(text, wavPath);
    return localVoice;
  }

  @override
  Future<void> synthesizeToWav(String text, String wavPath) => synthesize(text, wavPath);

  @override
  void cancelCurrent() {
    if (online case final CancellableSynthesizer c) c.cancelCurrent();
    local.cancelCurrent();
  }
}
