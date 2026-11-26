// Fixes from the review of the strict city rule: every way people write a city
// with its state works; accents, Census renames and Puerto Rico are found; a saved
// city is placed once the table loads; place names can't pick the line of work;
// search follows the business's city; prompts only carry a location on the map.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/keyword_parser.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/places.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

final places = Places.parse(File('assets/places.json').readAsStringSync());
String? name(String typed) => places.resolve(typed)?.$1;

void main() {
  test('a city with its state, written any common way', () {
    for (final t in ['Dayton, OH', 'Dayton, Ohio', 'Dayton Ohio', 'dayton oh', 'Dayton, OH, USA', 'Dayton, OH.']) {
      expect(name(t), 'Dayton, OH', reason: t);
    }
    expect(name('Kansas City, Kansas'), 'Kansas City, KS');
    expect(name('Washington, D.C.'), 'Washington, DC');
    expect(name('Washington DC'), 'Washington, DC');
    expect(name('Indiana, PA'), 'Indiana, PA');
    expect(name('Virginia Beach VA'), 'Virginia Beach, VA');
    expect(places.unplacedNote('Kalamazoo,'), contains('"Kalamazoo" needs its state'), reason: 'a trailing comma is not a state');
  });

  test('accents, apostrophes, Census renames and Puerto Rico', () {
    expect(name('Canon City, CO'), 'Cañon City, CO');
    expect(name('Cañon City, CO'), 'Cañon City, CO');
    expect(places.suggest('Canon', prefer: 'CO'), contains('Cañon City, CO'));
    expect(name('Espanola, NM'), isNotNull);
    expect(name("O'Fallon, MO"), isNotNull);
    expect(name('OFallon, MO'), name("O'Fallon, MO"));
    expect(name('Boise, ID'), 'Boise, ID');
    expect(name('Ventura, CA'), 'Ventura, CA');
    expect(name('Paso Robles, CA'), 'Paso Robles, CA');
    expect(name('Barrow, AK'), 'Barrow, AK');
    expect(name('Bayamon, PR'), isNotNull);
    expect(name('San Juan PR'), 'San Juan, PR');
    expect(name('San Juan, Puerto Rico'), 'San Juan, PR');
  });

  test('seam: every suggestion the picker can show resolves back to itself', () {
    final raw = jsonDecode(File('assets/places.json').readAsStringSync()) as Map;
    final bad = [for (final k in raw.keys) if (name((k as String).replaceFirst('|', ', ')) != k.replaceFirst('|', ', ')) k];
    expect(bad, isEmpty);
  });

  test('place names in a search can\'t pick the line of work', () {
    const cats = ['Custodial', 'Grounds', 'HVAC repair', 'IT help desk', 'Medical supplies'];
    String? cat(String q) => const KeywordParser().parse(q, categories: cats).category;
    expect(cat('hvac near Porterville'), 'HVAC repair');
    expect(cat('help desk near Peachtree City'), 'IT help desk');
    expect(cat('IT in Snow Hill'), 'IT help desk');
    expect(cat('roofing in Medical Lake'), isNull);
    expect(cat('hvac in snow hill'), 'HVAC repair', reason: 'the first hint wins');
    expect(cat('jobs in cleaning'), 'Custodial');
    expect(cat('is it easy'), isNull, reason: '"it" in lower case is just a word');
    final f = const KeywordParser().parse('cleaning near San Antonio, no clearance', categories: cats);
    expect((f.category, f.noClearance), ('Custodial', true));
  });

  test('the prompt carries a location only when it is on the map, and the distance from code', () {
    const unplaced = Profile(city: 'Dayton', state: 'OH');
    expect(unplaced.toPromptText(), isNot(contains('Location')));
    final placed = Profile.example.toPromptText(milesToWork: 31.6);
    expect(placed, contains('Location: San Antonio, TX'));
    expect(placed, contains('about 32 miles (computed by the app)'));
  });

  test('a city saved with its state but no map position is placed when the table loads', () async {
    final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
    s.loadMemoryNow();
    s.profile = const Profile(city: 'Dayton', state: 'OH', setupDone: true);
    await s.init();
    expect(s.profile.hasPlace, isTrue);
  });

  testWidgets('search follows the business\'s city when it changes, until the user picks one', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const link = {'screen': 'search', 'q': 'cleaning', 'skin': 'pro', 'data': 'demo'};
    final s = (await tester.runAsync(() async {
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
      s.loadMemoryNow();
      const DebugLink(params: link).applyTo(s);
      await s.init();
      return s;
    }))!;
    await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: link)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'), findsOneWidget);
    await s.setProfile(s.profile.copyWith(city: 'Austin', state: 'TX', lat: 30.2672, lon: -97.7431));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('Where: Any distance from Austin, TX. Change'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
