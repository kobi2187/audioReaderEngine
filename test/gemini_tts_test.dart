import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:audio_reader_engine/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Float32List tone(double secs, {int rate = 24000}) =>
    Float32List.fromList(List.generate((secs * rate).round(), (i) => 0.3 * sin(2 * pi * 200 * i / rate)));

String answer(Uint8List audio, {String mime = 'audio/wav'}) => jsonEncode({
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {
                'inlineData': {'mimeType': mime, 'data': base64.encode(audio)}
              }
            ]
          }
        }
      ]
    });

class FakeLocal implements CancellableSynthesizer {
  final said = <String>[];
  @override
  Future<void> synthesizeToWav(String text, String wavPath) async {
    said.add(text);
    File(wavPath).writeAsBytesSync(wavBytes(tone(0.5), 24000));
  }

  @override
  void cancelCurrent() {}
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('gemini'));
  tearDown(() => dir.deleteSync(recursive: true));
  String wav(String name) => '${dir.path}/$name.wav';

  group('GeminiTts', () {
    test('asks for Leda\'s audio with the key in a header (never in the URL), and writes it levelled', () async {
      late http.Request sent;
      final tts = GeminiTts(() => ' my-key ', client: MockClient((r) async {
        sent = r;
        return http.Response(answer(wavBytes(tone(1), 24000)), 200);
      }));
      await tts.synthesizeToWav('“Hello there!”', wav('a'));
      expect(sent.url.toString(),
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-tts:generateContent');
      expect(sent.headers['x-goog-api-key'], 'my-key');
      final body = jsonDecode(sent.body) as Map;
      expect(body['generationConfig'], {
        'responseModalities': ['AUDIO'],
        'speechConfig': {
          'voiceConfig': {'voice': 'Leda'}
        },
      });
      expect(body['contents'][0]['parts'][0]['text'], '“Hello there!', reason: 'speakable: no trailing quote');
      final out = readWav(File(wav('a')).readAsBytesSync())!;
      expect(out.rate, 24000);
      expect(loudness(out.samples, out.rate), closeTo(EngineConfig.loudnessLufs, 0.5),
          reason: 'as loud as every other voice');
    });

    test('another model: asked by its name, its audio kept apart', () async {
      final asked = <String>[];
      var model = 'gemini-9-tts';
      final tts = GeminiTts(() => 'k',
          model: () => model,
          client: MockClient((r) async {
            asked.add(r.url.pathSegments.last);
            return http.Response(answer(wavBytes(tone(0.2), 24000)), 200);
          }));
      await tts.synthesizeToWav('Hi.', wav('a'));
      model = 'gemini-10-tts';
      await tts.synthesizeToWav('Hi.', wav('b'));
      expect(asked, ['gemini-9-tts:generateContent', 'gemini-10-tts:generateContent']);
      expect(ledaOn(EngineConfig.geminiModel).hashOf('Hi.'), leda.hashOf('Hi.'));
      expect({
        for (final m in ['gemini-9-tts', 'gemini-10-tts', EngineConfig.geminiModel]) ledaOn(m).hashOf('Hi.')
      }, hasLength(3));
    });

    test('headerless 16-bit PCM (audio/L16) at the rate it names', () {
      final pcm = wavBytes(tone(0.5, rate: 16000), 16000).sublist(44);
      final got = GeminiTts.audioOf(utf8.encode(answer(pcm, mime: 'audio/L16;codec=pcm;rate=16000')))!;
      expect(got.rate, 16000);
      expect(got.samples, hasLength(8000));
    });

    test('no key: rejected before asking', () async {
      var asked = false;
      final tts = GeminiTts(() => '', client: MockClient((_) async {
        asked = true;
        return http.Response('', 200);
      }));
      await expectLater(tts.synthesizeToWav('Hi.', wav('b')), throwsA(isA<GeminiKeyRejected>()));
      expect(asked, isFalse);
    });

    test('no audio in the answer (refused, filtered): unavailable for this sentence', () async {
      final tts = GeminiTts(() => 'k', client: MockClient((_) async => http.Response('{"candidates":[{}]}', 200)));
      await expectLater(tts.synthesizeToWav('Hi.', wav('c')), throwsA(isA<GeminiUnavailable>()));
    });
  });

  group('what Gemini\'s errors mean', () {
    test('a wrong key (the real answer, recorded)', () {
      final body = File('test/fixtures/gemini/key_invalid.json').readAsStringSync();
      expect(geminiError(400, body), isA<GeminiKeyRejected>());
    });

    test('quota or credit used up: out of credit, with Gemini\'s retry-after', () {
      const quota = '{"error":{"code":429,"message":"You exceeded your current quota, please check your plan '
          'and billing details.","status":"RESOURCE_EXHAUSTED"}}';
      final e = geminiError(429, quota, retryAfter: '120');
      expect(e, isA<GeminiOutOfCredit>());
      expect((e as GeminiOutOfCredit).retryAfter, const Duration(seconds: 120));
      const prepaid = '{"error":{"code":403,"message":"Your prepayment credits are depleted.",'
          '"status":"PERMISSION_DENIED"}}';
      expect(geminiError(403, prepaid), isA<GeminiOutOfCredit>(), reason: 'credit, not the key');
    });

    test('anything else (Gemini down, busy, not Google\'s JSON): unavailable for now', () {
      expect(geminiError(503, '{"error":{"code":503,"message":"The model is overloaded.","status":"UNAVAILABLE"}}'),
          isA<GeminiUnavailable>());
      expect(geminiError(502, '<html>Bad gateway</html>'), isA<GeminiUnavailable>());
    });
  });

  group('CreditedSynthesizer: Leda while there is credit, Isabella otherwise', () {
    late FakeLocal local;
    late DateTime now;
    var key = 'key-1';
    late List<Object?> next; // what Gemini does with each request: null = audio, or an error to throw

    CreditedSynthesizer make() => CreditedSynthesizer(
          online: GeminiTts(() => key, client: MockClient((_) async {
            final n = next.isEmpty ? null : next.removeAt(0);
            if (n is int) return http.Response('{"error":{"code":$n,"message":"m","status":"X"}}', n);
            return http.Response(answer(wavBytes(tone(0.5), 24000)), 200);
          })),
          local: local,
          keyId: () => key,
          clock: () => now,
        );

    setUp(() {
      local = FakeLocal();
      now = DateTime(2026, 12, 29, 10);
      key = 'key-1';
      next = [];
    });

    test('each voice\'s sentences have their own hash', () {
      expect(leda.hashOf('One.'), isNot(isabella.hashOf('One.')));
      expect(isabella.hashOf('One.'), blockHash('One.'), reason: 'Isabella\'s as before');
    });

    test('Leda reads; the voice is known before and after', () async {
      final s = make();
      expect(s.voice, leda);
      expect(await s.synthesize('One.', wav('1')), leda);
      expect(local.said, isEmpty);
    });

    test('out of credit: Isabella reads this sentence and the next ones; Leda is asked again an hour later', () async {
      final s = make();
      next = [429];
      expect(await s.synthesize('One.', wav('1')), isabella, reason: 'the sentence is still made');
      expect(s.voice, isabella);
      expect(s.pausedBecause, contains('out of credit'));
      expect(await s.synthesize('Two.', wav('2')), isabella);
      expect(local.said, ['One.', 'Two.']);
      now = now.add(const Duration(minutes: 61));
      expect(s.voice, leda);
      expect(await s.synthesize('Three.', wav('3')), leda);
      expect(s.pausedBecause, isNull);
    });

    test('a rejected key: Isabella until the key changes', () async {
      final s = make();
      next = [401];
      expect(await s.synthesize('One.', wav('1')), isabella);
      now = now.add(const Duration(days: 2));
      expect(s.voice, isabella, reason: 'the same key won\'t work tomorrow either');
      key = 'key-2';
      expect(s.voice, leda);
    });

    test('Gemini busy or offline: Isabella for 5 minutes', () async {
      final s = make();
      next = [503];
      expect(await s.synthesize('One.', wav('1')), isabella);
      now = now.add(const Duration(minutes: 4));
      expect(s.voice, isabella);
      now = now.add(const Duration(minutes: 2));
      expect(s.voice, leda);
    });

    test('retry: the listener added credit or allowed the key: Leda at once', () async {
      final s = make();
      for (final error in [429, 403]) {
        next = [error];
        expect(await s.synthesize('One.', wav('1')), isabella);
        expect(await s.synthesize('Two.', wav('2')), isabella);
        s.retry();
        expect(s.voice, leda);
        expect(s.pausedBecause, isNull);
        expect(await s.synthesize('Three.', wav('3')), leda);
      }
    });

    test('the listener turned Leda off: Isabella, Gemini never asked', () async {
      var asked = false;
      final s = CreditedSynthesizer(
          online: GeminiTts(() => 'k', client: MockClient((_) async {
            asked = true;
            return http.Response('', 500);
          })),
          local: local,
          enabled: () => false);
      expect(await s.synthesize('One.', wav('1')), isabella);
      expect(asked, isFalse);
    });
  });
}
