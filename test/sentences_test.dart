import 'package:flutter_test/flutter_test.dart';
import 'package:audio_reader_engine/audio_reader_engine.dart';

List<String> split(String s) => [for (final x in sentences(s)) x.trim()];

void main() {
  test('put back together, the sentences are the text, spaces and line breaks included', () {
    const t = 'One.  Two?\nThree! “Four.” (Five.) Six';
    expect(sentences(t).join(), t);
    expect(split(t), ['One.', 'Two?', 'Three!', '“Four.”', '(Five.)', 'Six']);
  });

  test('titles, initials and abbreviations before a name or a number', () {
    expect(split('Mr. Wang and Ms. Li met Dr. Zhang. They talked.'),
        ['Mr. Wang and Ms. Li met Dr. Zhang.', 'They talked.']);
    expect(split('J. K. Rowling wrote it. St. Paul is a city.'), ['J. K. Rowling wrote it.', 'St. Paul is a city.']);
    expect(split('He was held in Cell No. 5 until Dec. 20, 2026. Then he was freed.'),
        ['He was held in Cell No. 5 until Dec. 20, 2026.', 'Then he was freed.']);
    expect(split('See p. 12 and Vol. 3 for more. It explains.'), ['See p. 12 and Vol. 3 for more.', 'It explains.']);
    expect(split('The law (Statutes of Canada 2026, c. 28) passed. It took effect.'),
        ['The law (Statutes of Canada 2026, c. 28) passed.', 'It took effect.']);
  });

  test('"No." as an answer, "I." as the pronoun', () {
    expect(split('Did he give up? No. He kept going.'), ['Did he give up?', 'No.', 'He kept going.']);
    expect(split('So did I. Then we left.'), ['So did I.', 'Then we left.']);
  });

  test('dotted acronyms and e.g. / i.e.', () {
    expect(split('The U.S. government spoke. The U.N. did too.'), ['The U.S. government spoke.', 'The U.N. did too.']);
    expect(split('Sanctions came from the U.S. The regime was angry.'),
        ['Sanctions came from the U.S.', 'The regime was angry.']);
    expect(split('Some things, e.g. Fa study, matter. I.e. Every day.'),
        ['Some things, e.g. Fa study, matter.', 'I.e. Every day.']);
    expect(split('We met at 9 a.m. Eastern time.'), ['We met at 9 a.m. Eastern time.']);
    expect(split('We met at 9 a.m. The rally began.'), ['We met at 9 a.m.', 'The rally began.']);
  });

  test('abbreviations that may also end a sentence: by the word after them', () {
    expect(
        split('We bought rice, oil, etc. The guards took it.'), ['We bought rice, oil, etc.', 'The guards took it.']);
    expect(split('Beauty, grace, gratitude, etc. Among all creations, ...'),
        ['Beauty, grace, gratitude, etc.', 'Among all creations, ...']);
    expect(split('Apple Inc. makes phones.'), ['Apple Inc. makes phones.']);
  });

  test('quotes and brackets: the stop inside them, the sentence going on in lower case', () {
    expect(split('He said, “Go home.” Then he left.'), ['He said, “Go home.”', 'Then he left.']);
    expect(split('“Why?” she asked. “Because,” he said.'), ['“Why?” she asked.', '“Because,” he said.']);
    expect(split('“Falun Dafa is good!” they shouted. The police came.'),
        ['“Falun Dafa is good!” they shouted.', 'The police came.']);
    expect(split('There is no designation more exalted than “disciple of Dafa.” It means much.'),
        ['There is no designation more exalted than “disciple of Dafa.”', 'It means much.']);
    expect(split('He smiled. (Applause) Thank you.'), ['He smiled.', '(Applause) Thank you.']);
    expect(split("It's 'good.' Next one."), ["It's 'good.'", 'Next one.']);
  });

  test('numbers: points, years and list numbers', () {
    expect(split('It rose 3.5 percent. Prices fell.'), ['It rose 3.5 percent.', 'Prices fell.']);
    expect(split('It began in 1999. Since then, many suffered.'), ['It began in 1999.', 'Since then, many suffered.']);
    expect(split('1. Send righteous thoughts.\n2. Study the Fa.'), ['1. Send righteous thoughts.', '2. Study the Fa.']);
  });

  test('ellipses and runs of stops', () {
    expect(split('I waited... Nothing came. Really?! Yes.'), ['I waited...', 'Nothing came.', 'Really?!', 'Yes.']);
    expect(split('And then… he smiled.'), ['And then… he smiled.']);
  });

  test('no stop at all, or only at the end: one sentence', () {
    expect(split('Your teacher,\nHongzhi Li'), ['Your teacher,\nHongzhi Li']);
    expect(split('Just one sentence.'), ['Just one sentence.']);
    expect(sentences(''), isEmpty);
  });

  test('a sentence too long for the voice is cut where a reader would breathe', () {
    final long =
        '${List.filled(30, 'word').join(' ')}; ${List.filled(30, 'more').join(' ')}, ${List.filled(30, 'end').join(' ')}.';
    final pieces = splitLong(long, 200);
    expect(pieces.join(), long);
    for (final p in pieces) {
      expect(p.trimRight().length, lessThanOrEqualTo(200));
    }
    expect(pieces.first, endsWith('; '));
    expect(splitLong('short.', 200), ['short.']);
    final wide = 'é' * 300; // two bytes each, no space: cut on a character
    expect(splitLong(wide, 101).first.length, 50);
    expect(splitLong(wide, 101).join(), wide);
  });

  group('books (Project Gutenberg)', () {
    test('dialogue: the tag stays with what was said; a new speaker starts a sentence', () {
      expect(split('“Who are you?” said the Caterpillar. ‘I—I hardly know, sir!’ Alice replied.'),
          ['“Who are you?” said the Caterpillar.', '‘I—I hardly know, sir!’', 'Alice replied.']);
      expect(split('“Oh dear! Oh dear! I shall be late!” (when she thought it over afterwards)'),
          ['“Oh dear!', 'Oh dear!', 'I shall be late!” (when she thought it over afterwards)']);
    });
    test('Mrs., Mme. and accented capitals', () {
      expect(split('Mrs. Bennet and Mme. Défarge talked. Émile left.'),
          ['Mrs. Bennet and Mme. Défarge talked.', 'Émile left.']);
      expect(split('He went to Łódź. Ōta stayed.'), ['He went to Łódź.', 'Ōta stayed.']);
      expect(split('Il dit… élégamment.'), ['Il dit… élégamment.']); // small accented letter: goes on
    });
  });

  test('an app can add its own sentence starters', () {
    const t = 'Help came from the U.S. Falun Gong practitioners wrote.';
    expect(split(t), [t]);
    expect([
      for (final x in sentences(t, starters: {...defaultStarters, 'Falun'})) x.trim()
    ], [
      'Help came from the U.S.',
      'Falun Gong practitioners wrote.'
    ]);
  });

  group('sentencePieces: a paragraph as the blocks it is read in', () {
    test('trimmed sentences, joined with spaces they give the paragraph back', () {
      const p = 'Mr. Holmes met Dr. Watson at 221B Baker St. in London. They talked. It cost 3.5 shillings.';
      final got = sentencePieces(p);
      expect(got, ['Mr. Holmes met Dr. Watson at 221B Baker St. in London.', 'They talked.', 'It cost 3.5 shillings.']);
      expect(got.join(' '), p);
    });
    test('nothing to say goes with a neighbour', () {
      expect(sentencePieces('It ended. … The next day came.'), ['It ended. …', 'The next day came.']);
      expect(sentencePieces('*** Then it began.'), ['*** Then it began.']);
      expect(sentencePieces('   '), isEmpty);
    });
    test('a sentence too long for the voice: pieces within the limit, cut at a breath', () {
      final long = '${List.filled(40, 'word').join(' ')}, ${List.filled(40, 'more').join(' ')}.';
      final got = sentencePieces(long, maxBytes: 220);
      expect(got.first, endsWith(','));
      for (final x in got) {
        expect(x.length, lessThanOrEqualTo(220));
      }
      expect(got.join(' '), long);
    });
  });

  group('other scripts', () {
    test('stops with a space after them: Russian, Hebrew, Arabic, Hindi, Armenian', () {
      expect(split('— Да, — сказал он. Она ушла… Он остался.'), ['— Да, — сказал он.', 'Она ушла…', 'Он остался.']);
      expect(split('מה יהיה? איש לא ידע!'), ['מה יהיה?', 'איש לא ידע!']);
      expect(split('هل جاء؟ نعم، جاء.'), ['هل جاء؟', 'نعم، جاء.']);
      expect(split('एक समय की बात है। राजा था॥ वह गया।'), ['एक समय की बात है।', 'राजा था॥', 'वह गया।']);
      expect(split('Մի թագավոր։ Նա գնաց։'), ['Մի թագավոր։', 'Նա գնաց։']);
    });
    test('Chinese and Japanese put no space after a sentence; a quote may go on', () {
      expect(split('很好的月光。我不見他！「你怎麼了？」他問。'), ['很好的月光。', '我不見他！', '「你怎麼了？」', '他問。']);
      expect(split('「はい。」と彼は言った。名前はまだ無い。'), ['「はい。」と彼は言った。', '名前はまだ無い。']);
    });
    test('a long sentence without spaces is cut after a comma', () {
      final got = sentencePieces('${'これは長い文章であり、' * 20}終わり。', maxBytes: 100);
      for (final x in got.take(got.length - 1)) {
        expect(x, endsWith('、'));
      }
      expect(got.join(), '${'これは長い文章であり、' * 20}終わり。');
    });
    test('something to say, in any script', () {
      for (final s in ['Гуров', 'וינה', '猫', 'राजा', 'ὣς', '7']) {
        expect(saysSomething(s), isTrue, reason: s);
      }
      for (final s in ['…', '* * *', '。', '।', '—']) {
        expect(saysSomething(s), isFalse, reason: s);
      }
    });
    test('put together again: a space between sentences, none in Chinese and Japanese', () {
      expect(joinSentences(['One.', 'Two.']), 'One. Two.');
      expect(joinSentences(['很好的月光。', '「你怎麼了？」', '他問。']), '很好的月光。「你怎麼了？」他問。');
      expect(joinSentences(const []), '');
    });
  });

  test('who reads a language: Isabella English, the online voices more when allowed', () {
    expect(voiceFor(null), isabella);
    expect(voiceFor('en', online: true), isabella);
    expect(voiceFor('fr'), isNull);
    expect(voiceFor('fr', online: true), leda);
    expect(voiceFor('la', online: true), isNull);
    for (final l in leda.languages) {
      expect(languageNames, contains(l));
    }
  });

  test('character classes', () {
    for (final c in 'AZÀÞĀĹŸŹΑΩАЯ'.runes) {
      expect(isUpperRune(c), isTrue, reason: String.fromCharCode(c));
      expect(isLowerRune(c), isFalse, reason: String.fromCharCode(c));
    }
    for (final c in 'azßÿāĺżſαωая'.runes) {
      expect(isLowerRune(c), isTrue, reason: String.fromCharCode(c));
      expect(isUpperRune(c), isFalse, reason: String.fromCharCode(c));
    }
    for (final c in '×÷—“1 '.runes) {
      expect(isLetterRune(c), isFalse, reason: String.fromCharCode(c));
    }
    expect('中文한국어עבריתاللغة'.runes.every(isLetterRune), isTrue);
  });
}
