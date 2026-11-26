// Fixes from the review of the national edition: what Ember is told about an
// office's city, counts that follow the day, the week change, and editions.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/geo.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/services/brief_service.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/charts.dart';

Map<String, dynamic> _file({Map<String, dynamic>? edition}) => {
      'data_date': '2026-11-25',
      'edition': ?edition,
      'national': {'total': 3, 'place_stated': 3},
      'categories': [
        {'name': 'Custodial', 'group': 'Building services', 'open': 3, 'week_ago': 2, 'national': 3, 'states': {'TX': 2, 'OK': 1}},
      ],
      'notices': [
        {'id': 'a', 'title': 'A', 'summary': 'A', 'category': 'Custodial', 'city': 'Austin', 'state': 'TX', 'due': '2026-11-26'},
        {'id': 'b', 'title': 'B', 'summary': 'B', 'category': 'Custodial', 'city': 'Austin', 'state': 'TX', 'due': '2026-11-30'},
        {'id': 'c', 'title': 'C', 'summary': 'C', 'category': 'Custodial', 'city': 'Tulsa', 'state': 'OK', 'due': '2026-12-10'},
      ],
    };

/// Counts writes of the every-notice "seen" record.
class _CountingKv extends MemoryKeyValue {
  int seenWrites = 0;
  @override
  Future<void> setString(String key, String value) {
    if (key == LocalStore.kSeen) seenWrites++;
    return super.setString(key, value);
  }
}

void main() {
  test('an office\'s city is never sent to Ember as the place of work', () {
    final office = Notice.fromJson({
      'id': 'o', 'title': 'Snow removal Chicago, IL', 'category': 'Grounds', 'city': 'Seattle', 'state': 'WA', 'place_note': 'office',
    });
    expect(office.toPromptJson()['place'], isNull);
    expect(office.toPromptJson()['contracting_office_city'], 'Seattle, WA');
    expect(office.placeShown, 'Seattle, WA (office)');
    final sam = Notice.fromJson({'id': 's', 'title': 'T', 'category': 'Grounds', 'city': 'Austin', 'state': 'TX'});
    expect(sam.toPromptJson()['place'], 'Austin, TX');
    expect(sam.toPromptJson().containsKey('contracting_office_city'), isFalse);
    expect(sam.placeShown, 'Austin, TX');
  });

  test('the no-key brief never pairs an office\'s city with the notice\'s place quote', () {
    final n = Notice.fromJson({
      'id': 'o', 'title': 'Pallets', 'category': 'Tools and hardware', 'city': 'Columbus', 'state': 'OH', 'place_note': 'office',
      'enriched': true, 'description': 'Deliver to DLA DISTRIBUTION SAN DIEGO by March.',
      'evidence': [{'field': 'city', 'quote': 'DLA DISTRIBUTION SAN DIEGO'}],
    });
    final b = fieldsBrief(n, DateTime(2026, 11, 25));
    final place = b.findings.where((f) => f.quote == 'DLA DISTRIBUTION SAN DIEGO').single;
    expect(place.text, 'Place named in the notice');
    expect(b.findings.any((f) => f.text.contains('Columbus')), isFalse);
  });

  test('work abroad names its country', () {
    final n = Notice.fromJson({'id': 'j', 'title': 'T', 'category': 'Custodial', 'city': 'Yokosuka', 'country': 'jpn'});
    expect(n.place, 'Yokosuka, JPN');
  });

  test('only a file that says so is an all-states edition', () {
    expect(parseSnapshot(jsonEncode(_file(edition: {'state': '', 'name': 'All states'}))).allStates, isTrue);
    expect(parseSnapshot(jsonEncode(_file(edition: {'state': 'TX', 'name': 'Texas'}))).allStates, isFalse);
    final none = parseSnapshot(jsonEncode(_file()));
    expect(none.allStates, isFalse, reason: 'an older file or a custom link has no edition');
    expect(none.editionPlace, 'this data');
  });

  test('counts follow the day, also past midnight; the week change stays at the data date', () async {
    var now = DateTime(2026, 11, 25, 9);
    final client = MockClient((_) async => http.Response(jsonEncode(_file(edition: {'state': '', 'name': 'All states'})), 200));
    final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => now, httpClient: client);
    s.loadMemoryNow();
    s.profile = Profile.example.copyWith(setupDone: true);
    s.source = DataSource.url;
    s.dataUrl = 'https://example.test/notices.json';
    await s.init();
    CategoryInfo cat() => s.snapshot.category('Custodial')!;
    expect((cat().open, s.snapshot.nationalTotal), (3, 3));
    expect(cat().states, {'TX': 2, 'OK': 1});
    expect(cat().weekChangePct, 50);

    now = DateTime(2026, 11, 27, 0, 5); // the app stayed open past midnight: no reload
    expect((cat().open, s.snapshot.nationalTotal), (2, 2));
    expect(cat().states, {'TX': 1, 'OK': 1});
    expect(cat().weekChangePct, 50, reason: 'notices closing after the data date are not a weekly drop');

    now = DateTime(2026, 12, 1, 8);
    expect((cat().open, s.snapshot.nationalPlaced), (1, 1));
    expect(cat().states, {'OK': 1});
    expect(s.notices, hasLength(3), reason: 'the lists still hold every notice; they filter by day themselves');
  });

  test('a link refreshes from the link; the seen record is written only when it changes', () async {
    var body = jsonEncode(_file(edition: {'state': '', 'name': 'All states'}));
    var fetches = 0;
    final client = MockClient((_) async {
      fetches++;
      return http.Response(body, 200);
    });
    final kv = _CountingKv();
    final s = AppState(store: LocalStore(kv), persist: true, clock: () => DateTime(2026, 11, 25, 9), httpClient: client);
    s.loadMemoryNow();
    s.source = DataSource.url;
    s.dataUrl = 'https://example.test/notices.json';
    await s.init();
    expect((fetches, kv.seenWrites), (1, 1));
    await s.refresh();
    expect((fetches, kv.seenWrites), (2, 1), reason: 'same notices: nothing new to remember');
    final changed = _file(edition: {'state': '', 'name': 'All states'});
    ((changed['notices'] as List)[0] as Map)['posted'] = '2026-11-24';
    body = jsonEncode(changed);
    await s.refresh();
    expect((fetches, kv.seenWrites), (3, 2));
  });

  testWidgets('pull to refresh on bundled data doesn\'t read and parse the file again', (tester) async {
    final s = (await tester.runAsync(() async {
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
      s.loadMemoryNow();
      s.source = DataSource.demo;
      await s.init();
      return s;
    }))!;
    final before = s.notices;
    await tester.runAsync(s.refresh);
    expect(identical(s.notices, before), isTrue);
    await tester.runAsync(s.loadData);
    expect(identical(s.notices, before), isFalse, reason: 'a real reload parses again (the check above can tell)');
  });

  testWidgets('the near map keeps towns with the same name in different states apart', (tester) async {
    final p = Profile.example.copyWith(city: 'Springfield', state: 'MO', lat: 37.21, lon: -93.29);
    final notices = [
      Notice.fromJson({'id': 'il', 'title': 'T', 'category': 'Custodial', 'city': 'Springfield', 'state': 'IL', 'lat': 39.80, 'lon': -89.65}),
      Notice.fromJson({'id': 'ga', 'title': 'T', 'category': 'Custodial', 'city': 'Springfield', 'state': 'GA', 'lat': 32.37, 'lon': -81.31}),
    ];
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Skin.pro), home: Scaffold(body: NearMap(notices: notices, profile: p, radiusMi: 50))));
    final label = tester.getSemantics(find.byType(NearMap)).label;
    final want = [for (final n in notices) milesBetween(p.lat!, p.lon!, n.lat!, n.lon!).round()];
    expect(RegExp(r'Springfield 1, (\d+) miles').allMatches(label).map((m) => int.parse(m.group(1)!)).toList(), want,
        reason: 'two towns, each at its own distance (they were one town with the last one\'s miles)');
  });
}
