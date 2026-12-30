import 'dart:convert';
import 'engine_config.dart';

/// Where the sentences of English prose end. Not every full stop ends a sentence: titles and
/// abbreviations (Mr. Wang, Dr., St. Paul, No. 5, Dec. 20, e.g.), initials (J. K. Rowling),
/// dotted acronyms (the U.S. government), list numbers ("1. Send righteous thoughts") and numbers
/// with points (3.5) don't, and a "?" or "!" inside quotes doesn't when the sentence goes on in
/// lower case (“Why?” she asked.). What closes a sentence stays with it: quotes and brackets
/// after its stop (He said, “Go home.”), and the space after it.
///
/// Other scripts' stops count too (Arabic, Devanagari, Armenian). Chinese and Japanese put no space
/// after theirs ("。", "！", "？"): the sentence ends right there, unless what was quoted goes on in
/// Japanese (「はい。」と言った。).
///
/// Rules, not a trained model: decided by the word before the stop and the one after it. Where
/// that is truly ambiguous (an abbreviation that can also end a sentence: "U.S.", "Inc.", "Jr."),
/// the stop ends the sentence when the next word is one sentences usually start with
/// ([starters]: "The", "He", "In", ...).
///
/// Returns slices of [text] that put back together give [text] exactly: each sentence with the
/// space (or line break) that follows it.
///
/// Written as a scan over characters with fixed character classes (no regular expressions, no
/// locale): participating-encoders' server has a copy in Nim (server/src/splitter.nim) that must
/// cut every text in exactly the same places, since the sentences' hashes name their audio.
List<String> sentences(String text, {Set<String> starters = defaultStarters}) {
  final c = text.runes.toList();
  final at = _offsets(c);
  final out = <String>[];
  var start = 0, i = 0;
  final n = c.length;
  while (i < n) {
    if (!_isStop(c[i])) {
      i++;
      continue;
    }
    var j = i;
    while (j < n && _isStop(c[j])) {
      j++;
    }
    var k = j;
    while (k < n && _isCloser(c[k])) {
      k++;
    }
    if (k >= n || !isSpaceRune(c[k])) {
      if (k < n && c.getRange(i, j).any(_isFullStop) && !(k > j && _quoteGoesOn(c[k]))) {
        out.add(text.substring(at[start], at[k])); // no space between these sentences
        start = k;
      }
      i = k;
      continue;
    }
    var m = k;
    while (m < n && isSpaceRune(c[m])) {
      m++;
    }
    if (m >= n) break; // the text's own end
    if (_ends(c, i, j, m, starters)) {
      out.add(text.substring(at[start], at[m]));
      start = m;
    }
    i = m;
  }
  if (start < n) out.add(text.substring(at[start]));
  return out;
}

/// A paragraph as the blocks it is read in: its [sentences], each cut to fit the voice
/// ([splitLong]), trimmed. A piece with nothing to say ("…", "* * *") goes with the one before it
/// (or, at the start, the one after). Put back together with single spaces, they give the
/// paragraph (its spaces evened out) unless a word had to be cut.
List<String> sentencePieces(String paragraph,
    {int maxBytes = EngineConfig.maxBlockBytes, Set<String> starters = defaultStarters}) {
  final out = <String>[];
  var carry = '';
  for (final s in sentences(paragraph, starters: starters)) {
    for (final piece in splitLong(s, maxBytes)) {
      final t = trimSpaces(piece);
      if (t.isEmpty) continue;
      if (!saysSomething(t)) {
        if (out.isNotEmpty) {
          out[out.length - 1] = '${out.last} $t';
        } else {
          carry = carry.isEmpty ? t : '$carry $t';
        }
        continue;
      }
      out.add(carry.isEmpty ? t : '$carry $t');
      carry = '';
    }
  }
  if (carry.isNotEmpty) out.add(carry);
  return out;
}

/// [sentence] in pieces of at most [maxBytes] UTF-8 bytes (Kokoro's limit), cut where a reader
/// would breathe: the last "; " that fits, else ": ", ", ", " — ", " – ", else a space (none of
/// them in the first quarter: no tiny pieces). Each piece keeps what follows it, so they put back
/// together give [sentence]. A single word longer than that is cut between characters.
List<String> splitLong(String sentence, int maxBytes) {
  final out = <String>[];
  var rest = sentence.runes.toList();
  while (_bytes(_trimRightRunes(rest)) > maxBytes) {
    final fits = _prefixWithin(rest, maxBytes);
    var cut = -1;
    for (final sep in _breaths) {
      final at = _lastIndexOf(fits, sep);
      if (at > fits.length ~/ 4) {
        cut = at + sep.length;
        break;
      }
    }
    if (cut <= 0) cut = fits.length; // one long word
    out.add(String.fromCharCodes(rest.sublist(0, cut)));
    rest = rest.sublist(cut);
  }
  if (rest.isNotEmpty) out.add(String.fromCharCodes(rest));
  return out;
}

/// [s] without the spaces ([isSpaceRune]) at its ends.
String trimSpaces(String s) {
  final c = s.runes.toList();
  var a = 0, b = c.length;
  while (a < b && isSpaceRune(c[a])) {
    a++;
  }
  while (b > a && isSpaceRune(c[b - 1])) {
    b--;
  }
  return String.fromCharCodes(c.sublist(a, b));
}

/// Words sentences usually start with: after an ambiguous stop ("U.S.", "etc."), they say a new
/// one began. An app may pass its own (mhReader adds words its articles often start with).
const defaultStarters = {
  'The',
  'A',
  'An',
  'He',
  'She',
  'It',
  'They',
  'We',
  'I',
  'You',
  'This',
  'That',
  'These',
  'Those',
  'There',
  'Here',
  'In',
  'On',
  'At',
  'By',
  'For',
  'From',
  'With',
  'But',
  'And',
  'So',
  'Yet',
  'Or',
  'However',
  'After',
  'Before',
  'When',
  'While',
  'If',
  'As',
  'His',
  'Her',
  'Their',
  'Our',
  'My',
  'Its',
  'Your',
  'Some',
  'Many',
  'Most',
  'All',
  'One',
  'Then',
  'Since',
  'Because',
  'Although',
  'Though',
  'What',
  'Why',
  'How',
  'Who',
  'Where',
  'Which',
  'Now',
  'Today',
  'Later',
  'Also',
  'Still',
  'Even',
  'Every',
  'Each',
  'No',
  'Not',
  'Only',
  'Such',
  'Other',
  'Others',
  'During',
  'According',
  'Afterward',
  'Afterwards',
  'Meanwhile',
  'Therefore',
  'Thus',
  'Moreover',
  'Furthermore',
  'Indeed',
  'Instead',
};

// ---- the rules

bool _ends(List<int> c, int i, int j, int m, Set<String> starters) {
  final n = c.length;
  var q = m;
  while (q < n && _isOpener(c[q])) {
    q++;
  }
  if (q >= n) return true;
  final first = c[q];
  // goes on in lower case: (“Why?” she asked.) (e.g. this) (... and then)
  if (isLowerRune(first)) return false;
  var r = q;
  while (r < n && (isLetterRune(c[r]) || _isDigit(c[r]))) {
    r++;
  }
  final startsSentence = starters.contains(String.fromCharCodes(c.sublist(q, r)));
  for (var x = i; x < j; x++) {
    if (c[x] == _bang || c[x] == _question) return true;
  }
  if (j - i != 1 || c[i] != _dot) return true; // "..." or "…" before a capital

  var w = i;
  while (w > 0 && _isWordRune(c[w - 1])) {
    w--;
  }
  var b = w;
  while (b < i && (c[b] == _apostrophe || c[b] == _rightQuote || c[b] == _hyphen)) {
    b++;
  }
  final bare = c.sublist(b, i);
  if (bare.isEmpty) return true;
  final lower = String.fromCharCodes([for (final x in bare) _asciiLower(x)]);

  // "1. Send ..." at the start of a line: a list number, not a sentence
  if (bare.length <= 2 && bare.every(_isDigit)) {
    var s = w - 1;
    while (s >= 0 && c[s] != _newline && isSpaceRune(c[s])) {
      s--;
    }
    return !(s < 0 || c[s] == _newline); // "... in 1999. Since then ..."
  }
  if (bare.length == 1 && isLetterRune(bare[0])) {
    if (_isDigit(first)) return false; // one letter before a number: c. 28, s. 3, p. 5
    if (isUpperRune(bare[0])) return bare[0] == 0x49; // an initial ("J. K. Rowling"); "I." is the pronoun
  }
  // dotted: e.g. i.e. a.m. U.S. Ph.D.
  if (bare.contains(_dot)) {
    if (_neverEnd.contains(lower)) return false;
    return startsSentence;
  }
  if (_titles.contains(lower)) return false; // Mr. Wang, Dr. Li, St. Paul
  if (_beforeNumbers.contains(lower)) {
    if (_isDigit(first)) return false; // No. 5, Dec. 20, p. 12
    return lower == 'no' || startsSentence; // "No. I don't think so."
  }
  if (_mayEnd.contains(lower)) return startsSentence; // Inc. Jr. al.
  return true;
}

/// Never end a sentence (they always lead into more).
const _titles = {
  'mr',
  'mrs',
  'ms',
  'messrs',
  'mmes',
  'dr',
  'prof',
  'st',
  'mt',
  'rev',
  'hon',
  'gen',
  'gov',
  'sen',
  'rep',
  'lt',
  'col',
  'capt',
  'cmdr',
  'sgt',
  'cpl',
  'pvt',
  'maj',
  'adm',
  'pres',
  'supt',
  'insp',
  'det',
  'vs',
  'v',
  'cf',
  'approx',
  'ca',
  'mme',
  'mlle',
};

/// Dotted words that never end a sentence.
const _neverEnd = {'e.g', 'i.e', 'cf', 'viz', 'vs', 'a.k.a'};

/// Before a number they don't end a sentence (No. 5, Dec. 20, 2026, p. 12, Vol. 3).
const _beforeNumbers = {
  'no',
  'nos',
  'p',
  'pp',
  'vol',
  'vols',
  'art',
  'sec',
  'ch',
  'chap',
  'fig',
  'figs',
  'ed',
  'op',
  'pt',
  'jan',
  'feb',
  'mar',
  'apr',
  'jun',
  'jul',
  'aug',
  'sep',
  'sept',
  'oct',
  'nov',
  'dec',
};

/// Abbreviations that can end a sentence too.
const _mayEnd = {
  'al',
  'inc',
  'ltd',
  'co',
  'corp',
  'bros',
  'jr',
  'sr',
  'dept',
  'est',
  'govt',
  'univ',
  'assn',
  'ave',
  'blvd',
  'rd',
  'hwy',
  'mins',
  'hrs',
  'yrs',
  'oz',
  'lb',
  'lbs',
  'ft',
  'km',
  'cm',
  'mm',
  'kg',
};

/// Where a reader would breathe in a sentence too long for the voice, best first.
const _breaths = [
  [0x3B, 0x20], // "; "
  [0x3A, 0x20], // ": "
  [0x2C, 0x20], // ", "
  [0x20, 0x2014, 0x20], // " — "
  [0x20, 0x2013, 0x20], // " – "
  [0x61B, 0x20], // "؛ "
  [0x60C, 0x20], // "، "
  [0xFF1B], // "；"
  [0xFF1A], // "："
  [0xFF0C], // "，"
  [0x3001], // "、"
  [0x20], // " "
];

// ---- characters (fixed classes, the same in the Nim copy)

const _dot = 0x2E, _bang = 0x21, _question = 0x3F, _newline = 0x0A, _apostrophe = 0x27, _hyphen = 0x2D;
const _rightQuote = 0x2019;

/// . ! ? … and the stops of Arabic (؟ ۔), Devanagari (। ॥), Armenian (։), Chinese and Japanese.
bool _isStop(int r) =>
    r == _dot ||
    r == _bang ||
    r == _question ||
    r == 0x2026 ||
    r == 0x61F ||
    r == 0x6D4 ||
    r == 0x964 ||
    r == 0x965 ||
    r == 0x589 ||
    _isFullStop(r);

/// 。 ！ ？ : no space follows them.
bool _isFullStop(int r) => r == 0x3002 || r == 0xFF01 || r == 0xFF1F;

/// と or っ after a closing quote: 「はい。」と言った (“Yes,” she said).
bool _quoteGoesOn(int r) => r == 0x3068 || r == 0x3063;

/// " ' ” ’ » ) ] 」 』 〉 》 】 ）
bool _isCloser(int r) =>
    r == 0x22 ||
    r == 0x27 ||
    r == 0x201D ||
    r == 0x2019 ||
    r == 0xBB ||
    r == 0x29 ||
    r == 0x5D ||
    r == 0x300D ||
    r == 0x300F ||
    r == 0x3009 ||
    r == 0x300B ||
    r == 0x3011 ||
    r == 0xFF09;

/// “ ‘ " ' « ( [
bool _isOpener(int r) => r == 0x201C || r == 0x2018 || r == 0x22 || r == 0x27 || r == 0xAB || r == 0x28 || r == 0x5B;

bool _isDigit(int r) => r >= 0x30 && r <= 0x39;

/// Letters, digits and the dots, apostrophes and hyphens inside a word.
bool _isWordRune(int r) =>
    isLetterRune(r) || _isDigit(r) || r == _dot || r == _apostrophe || r == _rightQuote || r == _hyphen;

int _asciiLower(int r) => r >= 0x41 && r <= 0x5A ? r + 0x20 : r;

/// Spaces: ASCII whitespace, no-break and the typographic spaces, line and paragraph separators.
bool isSpaceRune(int r) =>
    r == 0x20 ||
    (r >= 0x09 && r <= 0x0D) ||
    r == 0x85 ||
    r == 0xA0 ||
    r == 0x1680 ||
    (r >= 0x2000 && r <= 0x200A) ||
    r == 0x2028 ||
    r == 0x2029 ||
    r == 0x202F ||
    r == 0x205F ||
    r == 0x3000 ||
    r == 0xFEFF;

/// Capital letters: Latin (ASCII, Latin-1, Latin Extended-A), Greek and Cyrillic.
bool isUpperRune(int r) {
  if (r >= 0x41 && r <= 0x5A) return true;
  if (r >= 0xC0 && r <= 0xDE) return r != 0xD7;
  if (r >= 0x100 && r <= 0x17F) return _extendedA(r) == 1;
  if (r >= 0x391 && r <= 0x3A9) return r != 0x3A2;
  return r >= 0x400 && r <= 0x42F;
}

/// Small letters, of the same scripts as [isUpperRune].
bool isLowerRune(int r) {
  if (r >= 0x61 && r <= 0x7A) return true;
  if (r >= 0xDF && r <= 0xFF) return r != 0xF7;
  if (r >= 0x100 && r <= 0x17F) return _extendedA(r) == 0;
  if (r >= 0x3AC && r <= 0x3CE) return true;
  return r >= 0x430 && r <= 0x45F;
}

/// Latin Extended-A: 1 capital, 0 small (in pairs, whose order flips twice).
int _extendedA(int r) {
  if (r == 0x138 || r == 0x149 || r == 0x17F) return 0;
  if (r == 0x178) return 1;
  if ((r >= 0x139 && r <= 0x148) || (r >= 0x179 && r <= 0x17E)) return r.isOdd ? 1 : 0;
  return r.isEven ? 1 : 0;
}

/// Letters: [isUpperRune], [isLowerRune], and the letters of other scripts (Latin extensions,
/// Greek, Cyrillic, Armenian, Hebrew, Arabic, the Indian scripts, Thai, Lao, Georgian, kana, CJK,
/// Hangul) without case.
bool isLetterRune(int r) =>
    isUpperRune(r) ||
    isLowerRune(r) ||
    (r >= 0x180 && r <= 0x24F) ||
    (r >= 0x370 && r <= 0x3FF && r != 0x37E && r != 0x387) ||
    (r >= 0x400 && r <= 0x4FF) ||
    (r >= 0x5D0 && r <= 0x5EA) ||
    (r >= 0x531 && r <= 0x556) ||
    (r >= 0x561 && r <= 0x587) ||
    (r >= 0x620 && r <= 0x64A) ||
    (r >= 0x671 && r <= 0x6D3) ||
    (r >= 0x900 && r <= 0xEFF && r != 0x964 && r != 0x965) ||
    (r >= 0x10A0 && r <= 0x10FF) ||
    (r >= 0x1E00 && r <= 0x1FFF) ||
    (r >= 0x3041 && r <= 0x30FF) ||
    (r >= 0x3400 && r <= 0x4DBF) ||
    (r >= 0x4E00 && r <= 0x9FFF) ||
    (r >= 0xAC00 && r <= 0xD7A3);

/// Has a letter or a digit, of any script: something to read aloud (not "…", "* * *").
bool saysSomething(String s) => s.runes.any((r) => isLetterRune(r) || _isDigit(r));

/// What goes between two sentences of a paragraph when they are put together again: a space, but
/// nothing between Chinese or Japanese ones.
String gapBetween(String a, String b) =>
    a.isNotEmpty && b.isNotEmpty && _noSpaces(a.runes.last) && _noSpaces(b.runes.first) ? '' : ' ';

/// [sentences] of one paragraph as one text ([gapBetween]).
String joinSentences(Iterable<String> sentences) {
  final out = StringBuffer();
  String? last;
  for (final s in sentences) {
    if (last != null) out.write(gapBetween(last, s));
    out.write(s);
    last = s;
  }
  return out.toString();
}

/// Characters of scripts written without spaces: kana, CJK, and their full-width punctuation.
bool _noSpaces(int r) => (r > 0x3000 && r <= 0x30FF) || (r >= 0x3400 && r <= 0x9FFF) || (r >= 0xFF01 && r <= 0xFF65);

// ---- bytes and slices

int _bytes(List<int> runes) => utf8.encode(String.fromCharCodes(runes)).length;

List<int> _trimRightRunes(List<int> c) {
  var b = c.length;
  while (b > 0 && isSpaceRune(c[b - 1])) {
    b--;
  }
  return c.sublist(0, b);
}

/// The longest start of [c] of at most [maxBytes] UTF-8 bytes.
List<int> _prefixWithin(List<int> c, int maxBytes) {
  var bytes = 0, i = 0;
  for (; i < c.length; i++) {
    final n = c[i] < 0x80 ? 1 : (c[i] < 0x800 ? 2 : (c[i] < 0x10000 ? 3 : 4));
    if (bytes + n > maxBytes) break;
    bytes += n;
  }
  return c.sublist(0, i);
}

int _lastIndexOf(List<int> c, List<int> sep) {
  for (var i = c.length - sep.length; i >= 0; i--) {
    var ok = true;
    for (var k = 0; k < sep.length && ok; k++) {
      ok = c[i + k] == sep[k];
    }
    if (ok) return i;
  }
  return -1;
}

/// UTF-16 offset of each code point (and the end), for slicing [String]s.
List<int> _offsets(List<int> runes) {
  final out = List<int>.filled(runes.length + 1, 0);
  for (var i = 0; i < runes.length; i++) {
    out[i + 1] = out[i] + (runes[i] > 0xFFFF ? 2 : 1);
  }
  return out;
}
