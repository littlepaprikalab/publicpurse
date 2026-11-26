// Search reads the work only. A place comes only from the where control (a city
// with its state); the search's words, by keywords or by Ember, never set one.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/filters.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/keyword_parser.dart';
import 'package:public_purse/services/query_service.dart';

const cats = ['Custodial', 'Grounds', 'HVAC repair'];

void main() {
  test('places and states in the words are not read, by keywords', () {
    for (final q in ['janitorial near Dayton, OH', 'cleaning near me', 'mowing in fort worth', 'HVAC in Ohio', 'cleaning by may', 'work in TX']) {
      final f = const KeywordParser().parse(q, categories: cats);
      expect((f.near, f.nearPlaced), (null, false), reason: q);
    }
    final f = const KeywordParser().parse('easy janitorial near Dayton, OH, no clearance', categories: cats);
    expect((f.category, f.newcomerMin, f.noClearance), ('Custodial', 4, true), reason: 'the work is still read');
  });

  test('Ember is told to ignore places, and anything it names anyway is dropped', () async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response(
          jsonEncode({
            'choices': [
              {'finish_reason': 'stop', 'message': {'content': jsonEncode({'category': 'Custodial', 'near': 'dayton', 'state': 'OH'})}}
            ],
            'usage': {'prompt_tokens': 100, 'completion_tokens': 10},
          }),
          200);
    });
    final r = await QueryService(ember: EmberClient(apiKey: 'k', client: client)).parse('cleaning around Dayton, OH', categories: cats);
    expect((r.source, r.filters.category, r.filters.near, r.filters.nearPlaced), ('Ember', 'Custodial', null, false));
    final system = ((sent.single['messages'] as List).first as Map)['content'] as String;
    expect(system, contains('Ignore any place, city or state'));
    expect(system, isNot(contains('"near"')));
  });

  test('with a picked place: closest first by distance band, office-placed notices last', () {
    Notice n(String id, double lat, double lon, {String note = ''}) =>
        Notice(id: id, title: id, summary: id, category: 'Custodial', lat: lat, lon: lon, placeNote: note, newcomerFriendly: 3);
    final list = [
      n('austin', 30.27, -97.74), // ~74 mi from San Antonio
      n('office-sa', 29.42, -98.49, note: 'office'),
      n('dallas', 32.78, -96.80), // ~250 mi
      n('boerne', 29.79, -98.73), // ~30 mi
      n('sa', 29.43, -98.50),
    ];
    const picked = Filters(near: 'San Antonio, TX', nearLat: 29.4241, nearLon: -98.4936);
    expect(sortNotices(list, picked, SortMode.bestFit).map((x) => x.id), ['sa', 'boerne', 'austin', 'dallas', 'office-sa']);
  });
}
