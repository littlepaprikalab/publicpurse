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

  test('demo file loads and every evidence quote is in its description', () {
    expect(notices.length, 12);
    for (final n in notices) {
      for (final e in n.evidence) {
        expect(quoteFound(e.quote, n.description), isTrue, reason: '${n.id}: ${e.quote}');
      }
    }
  });

  test('keyword parser reads the work, never the place', () {
    const p = KeywordParser();
    final f = p.parse('cleaning near San Antonio, TX, no clearance', categories: categories);
    expect((f.category, f.noClearance, f.near, f.nearPlaced), ('Custodial', true, null, false));

    final easy = p.parse('easy wins in Texas', categories: categories);
    expect((easy.newcomerMin, easy.near), (4, null));

    final hvac = p.parse('HVAC in Oklahoma', categories: categories);
    expect((hvac.category, hvac.near), ('HVAC repair', null));
  });

  test('filters and best-fit sort put easy work first, then the soonest due', () {
    const f = Filters(category: 'Custodial', noClearance: true);
    final r = sortNotices(notices.where((n) => f.matches(n)).toList(), f, SortMode.bestFit);
    for (var i = 1; i < r.length; i++) {
      final a = r[i - 1], b = r[i];
      expect(a.newcomerFriendly >= b.newcomerFriendly, isTrue, reason: '${a.id} before ${b.id}');
      if (a.newcomerFriendly == b.newcomerFriendly && a.due != null && b.due != null) expect(!a.due!.isAfter(b.due!), isTrue);
    }
    expect(r, isNotEmpty);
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
      {'category': 'custodial', 'state': 'TX', 'near': 'austin', 'needs_clearance': false, 'newcomer_min': 9},
      categories: categories,
    );
    expect(f.category, 'Custodial');
    expect((f.near, f.nearPlaced), (null, false), reason: 'a place from Ember is ignored: where is the where control');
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
