import 'dart:math' as math;

import '../models/notice.dart';
import 'glossary.dart';
import 'quote_check.dart';

/// The longest sentence shown whole around a quote.
const kExcerptMax = 320;

/// When a sentence is longer (real notices run on for hundreds of words without
/// a period), the window kept around the quote before cutting with "…".
const kExcerptWindow = 200;

/// The pipeline keeps this much of each description (`DESC_LIMIT` in
/// backend/pipeline.py; a test holds the two equal). Ember read only this part.
const kDescriptionLimit = 6000;

/// The stored description stops where the pipeline cut it; the rest is on SAM.gov.
bool descriptionWasCut(String description) => description.length >= kDescriptionLimit;

/// One verified quote, by offsets into the text it sits in.
class QuoteSpan {
  const QuoteSpan(this.start, this.end, this.field, this.quote);
  final int start;
  final int end;
  final String field;
  final String quote;
}

/// A short passage of a notice around what Ember marked: the whole sentence
/// when it's short, else a window around the quote with "…" where it was cut.
/// Offsets in [spans] are into [text], ready to draw.
class Excerpt {
  const Excerpt({required this.text, required this.spans, required this.at, this.glosses = const []});
  final String text;
  final List<QuoteSpan> spans;

  /// Where the passage starts in the notice (for ordering).
  final int at;
  final List<Gloss> glosses;

  /// The fields marked here, most important first, without repeats.
  List<String> get fields {
    final fs = spans.map((s) => s.field).toSet().toList()..sort((a, b) => fieldRank(a).compareTo(fieldRank(b)));
    return fs;
  }

  /// "Watch out", "Size · Place".
  String get label => fields.map(fieldLabel).toSet().join(' · ');

  /// Holds a hurdle, the clearance or the site visit: the things Ember circles.
  bool get hasCatch => spans.any((s) => isCatchField(s.field));
}

/// What a screen reader says after a passage: "Ember marked: “attendance is mandatory”". The passage itself
/// was just read, so a long quote is shortened to its first words, and a long list ends "and 3 more".
String spokenMarks(Iterable<String> quotes, {int max = 3, int quoteChars = 60}) {
  final qs = quotes.where((q) => q.trim().isNotEmpty).toList();
  if (qs.isEmpty) return '';
  String short(String q) {
    final t = q.trim();
    if (t.length <= quoteChars) return t;
    final cut = t.lastIndexOf(' ', quoteChars - 10);
    return '${t.substring(0, cut < quoteChars ~/ 3 ? quoteChars - 10 : cut)}…';
  }

  final shown = [for (final q in qs.take(max)) '“${short(q)}”'].join('; ');
  return 'Ember marked: $shown${qs.length > max ? ' and ${qs.length - max} more' : ''}';
}

/// Hurdles first: they decide whether to bid at all.
const _fieldOrder = ['barriers', 'needs_clearance', 'site_visit_date', 'scale', 'value', 'questions_due', 'city', 'state'];

int fieldRank(String f) {
  final i = _fieldOrder.indexOf(f);
  return i < 0 ? _fieldOrder.length : i;
}

bool isCatchField(String f) => f == 'barriers' || f == 'needs_clearance' || f == 'site_visit_date';

String fieldLabel(String f) => switch (f) {
      'barriers' => 'Watch out',
      'needs_clearance' => 'Clearance',
      'site_visit_date' => 'Site visit',
      'scale' => 'Size',
      'value' => 'Value',
      'questions_due' => 'Questions due',
      'city' || 'state' => 'Place',
      _ => 'Marked',
    };

/// The verified quotes of [evidence] in [text], in text order, without overlaps.
List<QuoteSpan> quoteSpans(String text, List<Evidence> evidence) {
  final spans = <QuoteSpan>[];
  if (text.isEmpty || evidence.isEmpty) return spans;
  final finder = SpanFinder(text);
  for (final e in evidence) {
    final s = finder.find(e.quote);
    if (s == null || s.$1 < 0 || s.$2 > text.length || s.$1 >= s.$2) continue;
    if (spans.any((m) => m.start < s.$2 && s.$1 < m.end)) continue;
    spans.add(QuoteSpan(s.$1, s.$2, e.field, e.quote));
  }
  spans.sort((a, b) => a.start.compareTo(b.start));
  return spans;
}

/// The passages to show for a notice: hurdles first, then size, value, dates
/// and place, each in the order it appears. Quotes in one sentence share a
/// passage. Each term in the glossary is explained once, under its first passage.
List<Excerpt> noticeExcerpts(String text, List<Evidence> evidence, {int maxLen = kExcerptMax}) {
  final spans = quoteSpans(text, evidence);
  if (spans.isEmpty) return const [];
  final ends = sentenceEnds(text);
  final windows = [for (final s in spans) (_window(text, ends, s.start, s.end, maxLen), s)]
    ..sort((a, b) => a.$1.$1.compareTo(b.$1.$1));

  // Merge passages that overlap (two quotes in one sentence).
  final groups = <(_Win, List<QuoteSpan>)>[];
  for (final (w, s) in windows) {
    if (groups.isNotEmpty && w.$1 < groups.last.$1.$2) {
      final (g, ss) = groups.removeLast();
      final left = w.$1 < g.$1 ? w : g;
      final right = w.$2 > g.$2 ? w : g;
      groups.add(((left.$1, right.$2, left.$3, right.$4), [...ss, s]));
    } else {
      groups.add((w, [s]));
    }
  }

  final out = <Excerpt>[];
  for (final ((w0, w1, cutLeft, cutRight), ss) in groups) {
    final lead = cutLeft ? '…' : '';
    final shift = lead.length - w0;
    out.add(Excerpt(
      text: '$lead${text.substring(w0, w1)}${cutRight ? '…' : ''}',
      spans: [for (final s in ss) QuoteSpan(s.start + shift, s.end + shift, s.field, s.quote)]..sort((a, b) => a.start.compareTo(b.start)),
      at: w0,
    ));
  }
  int rank(Excerpt e) => e.spans.map((s) => fieldRank(s.field)).reduce(math.min);
  out.sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.at.compareTo(b.at));

  final seen = <String>{};
  return [
    for (final e in out)
      Excerpt(text: e.text, spans: e.spans, at: e.at, glosses: glossesFor(e.spans.map((s) => s.quote), e.text, seen: seen)),
  ];
}

/// (start, end, cut on the left, cut on the right), offsets into the notice.
typedef _Win = (int, int, bool, bool);

/// The sentence around [a, b) when it's at most [maxLen] chars, else a
/// window of about [kExcerptWindow] chars inside it, cut at word boundaries.
_Win _window(String text, List<int> ends, int a, int b, int maxLen) {
  final s0 = _sentenceStart(text, ends, a);
  final s1 = _sentenceEnd(text, ends, b);
  if (s1 - s0 <= maxLen) return (s0, s1, false, false);
  // Split the room evenly; a side that runs out of sentence gives the rest to the other.
  final int room = math.max(0, math.min(maxLen, kExcerptWindow) - (b - a));
  final int before = math.min(a - s0, room - math.min(s1 - b, room ~/ 2));
  final int after = math.min(s1 - b, room - before);
  var w0 = a - before;
  var w1 = b + after;
  // Whole words only, and no spaces next to the "…".
  if (w0 > s0 && !_isSpace(text[w0 - 1])) {
    while (w0 < a && !_isSpace(text[w0])) {
      w0++;
    }
  }
  while (w0 < a && _isSpace(text[w0])) {
    w0++;
  }
  if (w1 < s1 && !_isSpace(text[w1])) {
    while (w1 > b && !_isSpace(text[w1 - 1])) {
      w1--;
    }
  }
  while (w1 > b && _isSpace(text[w1 - 1])) {
    w1--;
  }
  return (w0, w1, w0 > s0, w1 < s1);
}

int _sentenceStart(String text, List<int> ends, int i) {
  var s = 0;
  for (final e in ends) {
    if (e > i) break;
    s = e;
  }
  while (s < i && _isSpace(text[s])) {
    s++;
  }
  return s;
}

int _sentenceEnd(String text, List<int> ends, int j) {
  var e = text.length;
  for (final x in ends) {
    if (x >= j) {
      e = x;
      break;
    }
  }
  while (e > j && _isSpace(text[e - 1])) {
    e--;
  }
  return e;
}

/// Whitespace as the quote check sees it (`\s`), so passages and marks agree.
final _space = RegExp(r'\s');
bool _isSpace(String c) => _space.hasMatch(c);

const _closers = '"\')]”’';

/// Short words that end in a period without ending the sentence ("approx.", "Dec.").
const _abbreviations = {
  'mr', 'mrs', 'ms', 'dr', 'st', 'ft', 'mt', 'no', 'nos', 'inc', 'co', 'corp', 'ltd', 'jr', 'sr', 'vs', 'approx', //
  'ave', 'blvd', 'rd', 'dept', 'div', 'govt', 'est', 'ea', 'qty', 'ref', 'para', 'sec', 'jan', 'feb', 'mar', 'apr', //
  'jun', 'jul', 'aug', 'sep', 'sept', 'oct', 'nov', 'dec', 'fig', 'vol', 'pg', 'pp', 'max', 'min', //
};

final _letter = RegExp('[A-Za-z]');
final _lower = RegExp('[a-z]');

/// Offsets just past each sentence's closing punctuation (and any closing
/// quote or bracket), and at each line break: a heading or list line ends there.
/// "U.S. Army", "approx. 42,000" and "e.g. this" don't end a sentence.
List<int> sentenceEnds(String text) {
  final out = <int>[];
  for (var p = 0; p < text.length; p++) {
    final c = text[p];
    if (c == '\n') {
      if (out.isEmpty || out.last < p) out.add(p);
      continue;
    }
    if (c != '.' && c != '!' && c != '?') continue;
    var q = p + 1;
    while (q < text.length && _closers.contains(text[q])) {
      q++;
    }
    if (q < text.length && !_isSpace(text[q])) continue;
    if (c == '.') {
      var w = p;
      while (w > 0 && _letter.hasMatch(text[w - 1])) {
        w--;
      }
      final word = text.substring(w, p);
      if (word.length == 1 || _abbreviations.contains(word.toLowerCase())) continue;
      var n = q;
      while (n < text.length && _isSpace(text[n])) {
        n++;
      }
      if (n < text.length && _lower.hasMatch(text[n])) continue;
    }
    out.add(q);
  }
  return out;
}
