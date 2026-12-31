# audioReaderEngine

The engine shared by two apps that read text aloud on an Android phone with Isabella's voice
(Kokoro TTS, British English), sentence by sentence, or online with Gemini's Leda and the
listener's own API key:

* [participating-encoders](https://github.com/kobi2187/participating-encoders): Project
  Gutenberg books (and the platform server both apps share audio through);
* [mhReader](https://github.com/kobi2187/mhReader): articles from en.minghui.org.

A sentence's audio is named by `md5(text ␀ voice ␀ kokoro_version)` ([`blockHash`](lib/src/speech_text.dart)),
so the same words are made once, on any phone, in either app. Everything that changes the sound
is part of that version (`EngineConfig.kokoroVersion`), which is why it lives here, once.

## What is in it

| | |
|---|---|
| **Sentences** (`sentences.dart`) | Where English sentences end: titles and abbreviations, initials, dotted acronyms, list numbers, speech tags ("“Why?” she asked."), with the quotes and brackets that close a sentence. Other scripts' stops too: Arabic, Devanagari, Armenian, and Chinese and Japanese, which put no space after theirs (`joinSentences` puts a paragraph back together). `sentencePieces` turns a paragraph into the blocks it is read in (each within the voice's 900 bytes, cut at a breath). A character scan with fixed character classes: the platform server's Nim copy cuts every text in the same places. |
| **What the voice is given** (`speech.dart`, `speech_text.dart`) | `speakable` (no closing quote at the very end, which Kokoro answers with static; no invisible characters), `joinLines`, `blockHash`. |
| **Levelling** (`speech.dart`) | Speech evened out (3:1 above the clip's level), then -18 LUFS (ITU-R BS.1770), peaks under -1.5 dB, short fades. |
| **One pace** (`pace.dart`) | A voice's usual length for a sentence (per letter, per comma or dash, per sentence: fitted by `tool/calibrate_pace.dart`); a sentence more than 10 % faster or slower is made again at the speed that evens it out. Isabella: 80 % of sentences within 10 % of her pace as said, 97 % paced (20 % made twice). |
| **Voice** (`tts.dart`, `voices.dart`, `model_*.dart`, `resumable_download.dart`, `disk_space.dart`) | Kokoro (sherpa-onnx) in an isolate, stoppable mid-sentence; the model's download from checked mirrors, resumed, with progress. |
| **Online voice** (`gemini_tts.dart`) | Gemini's "Leda" (`gemini-3.8-flash-tts`, or another model by name) with the listener's own API key, levelled like Isabella. `CreditedSynthesizer` reads with Leda while the key has credit and with Isabella otherwise (out of credit: an hour, or Gemini's retry-after; a rejected key: until it changes; offline: 5 minutes), and says which voice made each sentence (`Voice.hashOf` names it). |
| **Catching up** (`catch_up.dart`) | When sentences are made more slowly than they are read, a rest after each sentence. From the measured rate it works out when each sentence still to come will be ready, to the end of the chapter or a few paragraphs on (the app's choice), at the listener's speed, and spreads the silence that stretch needs evenly, at most 4 s a rest; none if enough is made ahead. Simulated at 1.3× slower: silences over 4 s from 28 % of sentences to 1 %, same silence in all; 12 sentences ahead does as well as the whole chapter. |
| **WAV** (`wav.dart`) | Written and read (16-bit PCM). |
| **mp3** (`mp3.dart`, `mp3_info.dart`, `mp3_gain.dart`) | WAV → 128 kbit/s mp3 (ffmpeg), the frame walk every file passes, EBU R128 measurement, lossless gain (mp3gain's `global_gain`). |
| **Phone** (`ports.dart`, `device.dart`, `audio_out.dart`) | The interfaces the apps' services are written against, and their Android implementations. |

`package:audio_reader_engine/audio_reader_engine.dart` is all of it; `core.dart` all but the phone's
audio, device and mp3 encoder (no Flutter: command-line tools, isolates); `testing.dart` helpers
for tests (`fakeMp3`).

## Using it

Both apps depend on a commit of this repository:

```yaml
dependencies:
  audio_reader_engine:
    git:
      url: https://github.com/kobi2187/audioReaderEngine.git
      ref: <commit>
```

Working on the engine and an app together: a `pubspec_overrides.yaml` in the app (not committed)
with `dependency_overrides: {audio_reader_engine: {path: ../audioreaderengine}}`.

## Changing it

* The sound (the text the voice is given, levelling, encoding): bump `EngineConfig.kokoroVersion`,
  so audio made the old way is never mixed with the new.
* A voice's pace (`Pace`): fit it again with `dart run tool/calibrate_pace.dart <model dir> <book.txt>`
  (it prints the `Pace(...)` to paste, and how even the pace is with it).
* The sentence rules: change participating-encoders' `server/src/splitter.nim` the same way and
  regenerate its fixtures (its parity tests compare both); the apps' splitter versions go up.

`flutter test` runs the tests (with ffmpeg installed, the mp3 gain is also checked by ear, by meter).
