// Search places a city anywhere in the US with the national table, then ranks
// by distance from it. Same result whether keywords or Ember read the words.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/filters.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/keyword_parser.dart';
import 'package:public_purse/services/places.dart';
import 'package:public_purse/services/query_service.dart';

final places = Places.parse(File('assets/places.json').readAsStringSync());
const cats = ['Custodial', 'Grounds', 'HVAC repair'];
const states = ['OH', 'TX'];

Filters kw(String q, {String prefer = 'TX'}) => const KeywordParser().parse(q, categories: cats, states: states, places: places, prefer: prefer);

void main() {
  test('a city in any state, with or without its state', () {
    expect(kw('janitorial near dayton ohio').near, 'Dayton, OH');
    expect(kw('janitorial near Dayton, OH, no clearance').near, 'Dayton, OH');
    expect(kw('mowing in fort worth').near, 'Fort Worth, TX');
    expect(kw('cleaning in dayton').near, 'Dayton, TX', reason: 'a name alone means the data\'s state');
    expect(kw('cleaning in dayton', prefer: 'OH').near, 'Dayton, OH');
    expect(kw('cleaning near Kalamazoo').near, 'Kalamazoo, MI', reason: 'only one in the US');
    expect(kw('grounds work near fort cavazos').near, 'Fort Cavazos, TX', reason: 'bases sit at their town');
    expect(places.lookup('JBSA Lackland, TX')!.$2, places.lookup('San Antonio, TX')!.$2);
    final f = kw('cleaning near San Antonio, no clearance');
    expect((f.near, f.nearPlaced, f.noClearance, f.category, f.state), ('San Antonio, TX', true, true, 'Custodial', null));
  });

  test('states are states, and a city named for one isn\'t', () {
    expect(kw('easy wins in Texas').state, 'TX');
    expect(kw('easy wins in Texas').near, isNull);
    expect(kw('HVAC in Ohio').state, 'OH');
    expect(kw('hvac near kansas city').state, isNull, reason: 'Kansas City is a place (KS or MO), not Kansas');
    expect(kw('hvac near kansas city').near, 'kansas city');
    expect(kw('hvac near kansas city, mo').near, 'Kansas City, MO');
    expect(kw('cleaning work in TX').state, 'TX');
    expect(kw('cleaning work in ohio for newcomers').state, 'OH');
    expect(const KeywordParser().parse('mowing in west virginia').state, 'WV');
  });

  test('without the table, the words are kept and matched by name', () {
    final f = const KeywordParser().parse('cleaning near San Antonio', categories: cats, states: states);
    expect((f.near, f.nearPlaced), ('san antonio', false));
  });

  test('closest first: distance bands from the placed city, office-placed notices last', () {
    Notice n(String id, double lat, double lon, {String note = ''}) =>
        Notice(id: id, title: id, summary: id, category: 'Custodial', lat: lat, lon: lon, placeNote: note, newcomerFriendly: 3);
    final list = [
      n('austin', 30.27, -97.74), // ~74 mi from San Antonio
      n('office-sa', 29.42, -98.49, note: 'office'),
      n('dallas', 32.78, -96.80), // ~250 mi
      n('boerne', 29.79, -98.73), // ~30 mi
      n('sa', 29.43, -98.50),
    ];
    final f = kw('cleaning near san antonio');
    expect(sortNotices(list, f, SortMode.bestFit).map((x) => x.id), ['sa', 'boerne', 'austin', 'dallas', 'office-sa']);
  });

  test('Ember names the city; code puts it on the map', () async {
    final client = MockClient((req) async => http.Response(
          jsonEncode({
            'choices': [
              {'finish_reason': 'stop', 'message': {'content': jsonEncode({'category': 'Custodial', 'near': 'dayton', 'state': null})}}
            ],
            'usage': {'prompt_tokens': 100, 'completion_tokens': 10},
          }),
          200,
        ));
    final r = await QueryService(ember: EmberClient(apiKey: 'k', client: client), places: places, prefer: 'OH')
        .parse('cleaning around dayton', categories: cats, states: states);
    expect((r.source, r.filters.near, r.filters.nearPlaced), ('Ember', 'Dayton, OH', true));
  });
}
