// The Notice screen's "What Ember marked": short passages around each verified
// quote, hurdles first, and plain-words notes from the fixed glossary.
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/excerpts.dart';
import 'package:public_purse/services/glossary.dart';
import 'package:public_purse/services/quote_check.dart';

Evidence ev(String field, String quote) => Evidence(field: field, quote: quote);

/// Every mark sits exactly on its quote.
void expectMarksOnQuotes(List<Excerpt> ex) {
  for (final e in ex) {
    for (final s in e.spans) {
      expect(normalizeForMatch(e.text.substring(s.start, s.end)), normalizeForMatch(s.quote));
    }
  }
}

void main() {
  const demo = 'The contractor shall provide custodial services five nights per week for a federal office building of '
      'approximately 42,000 square feet in San Antonio, Texas. A site visit will be held on December 3, 2026; '
      'attendance is mandatory. Offerors shall provide three past performance references.';

  test('a short notice: whole sentences, the hurdle first, glossed once', () {
    final ex = noticeExcerpts(demo, [ev('scale', 'approximately 42,000 square feet'), ev('barriers', 'attendance is mandatory')]);
    expect(ex, hasLength(2));
    expect(ex.first.label, 'Watch out');
    expect(ex.first.hasCatch, isTrue);
    expect(ex.first.text, 'A site visit will be held on December 3, 2026; attendance is mandatory.',
        reason: 'a semicolon keeps the date with "attendance is mandatory"');
    expect(ex.first.glosses.map((g) => g.term), ['Site visit']);
    expect(ex.last.label, 'Size');
    expect(ex.last.text, startsWith('The contractor shall provide'));
    expect(ex.last.text, endsWith('San Antonio, Texas.'));
    expectMarksOnQuotes(ex);
  });

  test('two quotes in one sentence share a passage and a label', () {
    final ex = noticeExcerpts(demo, [ev('city', 'San Antonio, Texas'), ev('scale', 'approximately 42,000 square feet')]);
    expect(ex, hasLength(1));
    expect(ex.single.label, 'Size · Place');
    expect(ex.single.spans, hasLength(2));
    expectMarksOnQuotes(ex);
  });

  test('a long run-on sentence is cut around the quote, on whole words', () {
    final filler = List.filled(80, 'THE GOVERNMENT IS UNDER NO OBLIGATION TO AWARD').join(' AND ');
    final text = '$filler AND THE SMALL BUSINESS PRIME MUST PERFORM AT LEAST 50% OF THE WORK AND $filler.';
    final ex = noticeExcerpts(text, [ev('barriers', 'the small business prime must perform at least 50% of the work')]);
    final e = ex.single;
    expect(e.text, startsWith('…'));
    expect(e.text, endsWith('…'));
    expect(e.text.length, lessThanOrEqualTo(kExcerptWindow + 2));
    expect(e.text.substring(1, 2), isNot(' '));
    expect(text.contains(e.text.substring(1, e.text.length - 1)), isTrue, reason: 'the passage is the notice\'s own words');
    expect(e.glosses.map((g) => g.term), ['Limits on subcontracting']);
    expectMarksOnQuotes(ex);
  });

  test('"U.S. Army" and "approx." don\'t end a sentence; a closing quote does', () {
    const text = 'Background text here. In support of the U.S. Army, the site is approx. 10 acres and the bond is required. '
        'The notice says "no clearance." Next one.';
    expect(sentenceEnds(text), [21, 105, 137, text.length]);
    final ex = noticeExcerpts(text, [ev('scale', '10 acres')]);
    expect(ex.single.text, 'In support of the U.S. Army, the site is approx. 10 acres and the bond is required.');
  });

  test('text from any pipeline: a line break ends a heading or list line; any whitespace counts', () {
    const text = 'SPECIAL REQUIREMENTS\nService Contract Act applies to this work.  \n\nPlace: Lewisburg WV\nDone.\u2003Site is 10 acres.';
    final ex = noticeExcerpts(text, [ev('barriers', 'Service Contract Act'), ev('city', 'Lewisburg WV'), ev('scale', '10 acres')]);
    expect(ex.map((e) => e.text), ['Service Contract Act applies to this work.', 'Site is 10 acres.', 'Place: Lewisburg WV']);
    expectMarksOnQuotes(ex);
  });

  test('the quote check maps offsets per code unit (on the web, lowercase "İ" is two)', () {
    expect(findSpan('turkey', 'İİİİ Turkey'), (5, 11));
    const text = 'İSTANBUL office. Nightly cleaning of 42,000 square feet; attendance is mandatory.';
    final finder = SpanFinder(text);
    for (final q in ['42,000 square feet', 'attendance is mandatory', 'Nightly cleaning']) {
      final s = finder.find(q)!;
      expect(text.substring(s.$1, s.$2), q);
      expect(findSpan(q, text), s, reason: 'one finder for many quotes gives the same spans');
    }
  });

  test('spoken marks: short quotes whole, long ones shortened, long lists counted', () {
    expect(spokenMarks([]), '');
    expect(spokenMarks(['attendance is mandatory']), 'Ember marked: “attendance is mandatory”');
    final long = 'the small business prime must perform at least 50% of the work themselves in terms of the cost of performance';
    final said = spokenMarks([long]);
    expect(said, startsWith('Ember marked: “the small business prime must perform'));
    expect(said, endsWith('…”'));
    expect(said.length, lessThan(80), reason: 'the passage was just read; a long quote is not read twice');
    expect(spokenMarks(['one a', 'two b', 'three c', 'four d', 'five e']), 'Ember marked: “one a”; “two b”; “three c” and 2 more');
  });

  test('a description at the pipeline\'s limit was cut there', () {
    expect(descriptionWasCut('x' * kDescriptionLimit), isTrue);
    expect(descriptionWasCut('x' * (kDescriptionLimit - 1)), isFalse);
  });

  test('quotes not in the text are skipped; overlapping ones are marked once', () {
    final ex = noticeExcerpts(demo, [
      ev('barriers', 'a quote Ember made up'),
      ev('barriers', 'attendance is mandatory'),
      ev('site_visit_date', 'is mandatory'),
    ]);
    expect(ex.single.spans.single.field, 'barriers');
    expect(noticeExcerpts(demo, [ev('scale', 'nothing like this')]), isEmpty);
    expect(noticeExcerpts('', [ev('scale', 'approximately')]), isEmpty);
  });

  test('glossary: terms in the marked words, else one from the passage; each term once per screen', () {
    final seen = <String>{};
    final a = glossesFor(['Service Contract Act'], 'Wage determination 2015-5223 applies. Service Contract Act.', seen: seen);
    expect(a.map((g) => g.term), ['Service Contract Act'], reason: 'only what Ember marked, when it holds a term');
    expect(glossesFor(['Lewisburg WV 24901'], 'Lewisburg WV 24901 THIS SOURCES SOUGHT IS FOR INFORMATION. Set-aside.').map((g) => g.term),
        ['Set-aside'], reason: 'else one note from the rest of the passage');
    final b = glossesFor(['Service Contract Act'], 'Service Contract Act', seen: seen);
    expect(b, isEmpty);
    expect(glossesFor(['APPROVED SOURCES ONLY'], '').single.term, 'Approved source');
    expect(glossesFor(['Specifications, plans, or drawings are not available'], '').single.term, 'Drawings not available');
    expect(glossesFor(['An active registration in the System for Award Management (SAM) is required'], '').single.term,
        'SAM.gov registration');
    // DLA's stock line is the wider family, not an IDIQ with its guaranteed minimum.
    expect(glossesFor(['This Solicitation may result in an Automated IDC (Indefinite Delivery Contract).'], '').single.term,
        'Indefinite delivery contract');
    expect(glossesFor(['an Indefinite-Delivery, Indefinite-Quantity (IDIQ) contract'], '').single.term, 'IDIQ contract');
  });

  test('glossary: everyday words don\'t trigger a note', () {
    for (final s in [
      'Sam Houston Park cleaning, weekly',
      'Animal cage washing at the lab',
      'Used for office cleaning',
      'The building has two plans for parking',
      'Option to purchase more paper',
    ]) {
      expect(glossesFor([s], s), isEmpty, reason: s);
    }
  });

  test('every gloss reads after "<term>, in plain words: "', () {
    for (final g in kGlossary) {
      expect(g.meaning[0], g.meaning[0].toLowerCase(), reason: g.term);
      expect(g.meaning, endsWith('.'), reason: g.term);
      expect(g.meaning.toLowerCase(), isNot(contains('you should')), reason: 'definitions, not advice: ${g.term}');
    }
    expect(kGlossary.map((g) => g.term).toSet(), hasLength(kGlossary.length));
  });
}
