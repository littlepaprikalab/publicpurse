import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/brief.dart';
import 'package:public_purse/models/filters.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/keyword_parser.dart';
import 'package:public_purse/services/quote_check.dart';

void main() {
  // The 12 hand-written demo notices; make_demo.py adds generated ones after them.
  final hand = {for (var i = 1; i <= 12; i++) 'demo-${i.toString().padLeft(2, '0')}'};
  final notices = parseNoticesFile(File('assets/sample_notices.json').readAsStringSync()).where((n) => hand.contains(n.id)).toList();
  final categories = notices.map((n) => n.category).toSet().toList();
  final states = notices.map((n) => n.state).toSet().toList();

  test('demo file loads and every evidence quote is in its description', () {
    expect(notices.length, 12);
    for (final n in notices) {
      for (final e in n.evidence) {
        expect(quoteFound(e.quote, n.description), isTrue, reason: '${n.id}: ${e.quote}');
      }
    }
  });

  test('keyword parser handles the example searches', () {
    const p = KeywordParser();
    final f = p.parse('cleaning near San Antonio, no clearance', categories: categories, states: states);
    expect(f.category, 'Custodial');
    expect(f.state, isNull, reason: 'a city ranks by distance; it doesn\'t filter by state');
    expect(f.near, 'san antonio');
    expect(f.noClearance, isTrue);

    final easy = p.parse('easy wins in Texas', categories: categories, states: states);
    expect(easy.newcomerMin, 4);
    expect(easy.state, 'TX');

    final hvac = p.parse('HVAC in Oklahoma', categories: categories, states: states);
    expect(hvac.category, 'HVAC repair');
    expect(hvac.state, 'OK');
  });

  test('filters and best-fit sort put nearby, easy work first', () {
    const f = Filters(category: 'Custodial', state: 'TX', noClearance: true, near: 'san antonio');
    final r = sortNotices(notices.where((n) => f.matches(n)).toList(), f, SortMode.bestFit);
    expect(r.map((n) => n.id), ['demo-04', 'demo-01', 'demo-02', 'demo-05']);
  });

  test('dueWithinDays uses the given day', () {
    const f = Filters(dueWithinDays: 14);
    final now = DateTime(2026, 11, 25);
    final ids = notices.where((n) => f.matches(n, now: now)).map((n) => n.id).toSet();
    expect(ids, containsAll(['demo-07', 'demo-12', 'demo-03']));
    expect(ids.contains('demo-05'), isFalse);
  });

  test('Filters.fromJson keeps only values the data has', () {
    final f = Filters.fromJson(
      {'category': 'custodial', 'state': 'ZZ', 'needs_clearance': false, 'newcomer_min': 9},
      categories: categories,
      states: states,
    );
    expect(f.category, 'Custodial');
    expect(f.state, isNull);
    expect(f.noClearance, isTrue);
    expect(f.newcomerMin, 5);
  });

  test('brief drops quotes that are not in the source and flags the finding', () {
    final b = Brief.fromEmber({
      'verdict': 'no go',
      'headline': 'Cleaning',
      'findings': [
        {'text': '42,000 sq ft', 'quote': 'approximately 42,000 square feet'},
        {'text': 'Bond needed', 'quote': 'a bond of one million dollars'},
      ],
      'actions': [
        {'text': 'Book the visit', 'by': '2026-12-01'},
        {'text': 'Too late', 'by': '2027-03-01'},
      ],
    }, sourceText: notices.first.description, due: DateTime(2026, 12, 12), today: DateTime(2026, 11, 25));
    expect(b.verdict, Verdict.pass);
    expect(b.findings[0].verified, isTrue);
    expect(b.findings[0].quote, 'approximately 42,000 square feet');
    expect(b.findings[1].verified, isFalse);
    expect(b.findings[1].quote, isNull);
    expect(b.unverified, 1);
    expect(b.actions[0].by, DateTime(2026, 12, 1));
    expect(b.actions[1].by, isNull, reason: 'a move after the deadline loses its date');
  });

  test('extractJson tolerates code fences and extra words', () {
    expect(extractJson('```json\n{"a": 1}\n```')['a'], 1);
    expect(extractJson('Here you go: {"a": 2} hope that helps')['a'], 2);
  });

  test('EmberClient reads content and usage', () async {
    final client = MockClient((req) async {
      expect(req.url.toString(), 'https://api.meta.ai/v1/chat/completions');
      expect(req.headers['Authorization'], 'Bearer test-key');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['model'], 'muse-ember-1.0');
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'content': '{"category": "Custodial"}'}
            }
          ],
          'usage': {'prompt_tokens': 1000, 'completion_tokens': 200},
        }),
        200,
      );
    });
    final ember = EmberClient(apiKey: 'test-key', client: client);
    final r = await ember.json(system: 's', user: 'u');
    expect(r.data['category'], 'Custodial');
    expect(r.usage.usd, closeTo(1000 * 0.10 / 1e6 + 200 * 0.50 / 1e6, 1e-12));
  });
}
