// The demo video's phone scenes, filmed from the real app screens (docs/DEMO_VIDEO.md).
//
//   FILM_OUT=/abs/dir flutter test test/demo_film_test.dart            # every scene
//   FILM_OUT=/abs/dir FILM_SCENES=explore,brief flutter test test/demo_film_test.dart
//
// Skipped unless FILM_OUT is set. Every scene uses the real SAM.gov snapshot; the business
// (Maria's Build & Repair, Washington, DC) is made up. Only the live scene makes real calls: the notice's
// SAM.gov attachments and Muse Ember with the key in MODEL_API_KEY (read here only, never
// written or shown). Each scene writes FILM_OUT/<scene>.mp4 (780x1688, 30 fps) for
// tool/video/compose.py.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/settings_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

import 'app_fonts.dart';
import 'film/film.dart';

final _out = Platform.environment['FILM_OUT'];
final _only = {for (final s in (Platform.environment['FILM_SCENES'] ?? '').split(',')) if (s.trim().isNotEmpty) s.trim()};
bool _skip(String scene) => _out == null || (_only.isNotEmpty && !_only.contains(scene));

/// The business in the film: made up, like the app's demo persona, but a small building-trades
/// contractor in Washington, DC, where the real snapshot has the most open trades work within 50 miles
/// (25 notices she can bid on). Every notice is real.
const kMaria = Profile(
  name: 'Maria',
  business: "Maria's Build & Repair",
  lines: {'Construction and renovation', 'Plumbing and electrical', 'HVAC repair', 'Roofing and painting'},
  city: 'Washington',
  state: 'DC',
  lat: 38.9072,
  lon: -77.0369,
  radiusMi: 50,
  certs: {Cert.smallBusiness, Cert.wosb},
  largestJobUsd: 300000,
  setupDone: true,
);

/// The live scene's notice: parking lots repair at the National Agricultural Library, Beltsville, MD.
/// The notice is four sentences; the details are in its four PDFs.
const kLiveNotice = 's-d0235d94c98c';

/// People named in the live notice's PDFs (USDA staff) and any email address: public, but people, so
/// covered word by word wherever Ember's answers or the notice show them.
final kPeople = RegExp(r'\b(Erin\s+)?Riffey\b|\b(Jermaine\s+)?Winstead\b|\b(Stan\s+)?Kosec?ki\b|\b(Cal\s+)?Mather\b|'
    r'\bHolly\s+Wood\b|[\w.+-]+@[\w-]+(\.[\w-]+)+', caseSensitive: false);

/// Snow removal at a VA site in Lowell: Ember's reading of its scale couldn't be matched to the text.
const kCheckNotice = 's-2a88c3a259e5';

/// The film's "today": the day the live take was filmed, so every scene counts days the same way.
final kFilmDay = DateTime(2026, 11, 30, 10);

/// Opens the app on a debug link, the way the web build does, and waits for its data.
Future<(Film, AppState)> _open(WidgetTester tester, String scene, Map<String, String> link,
    {http.Client? client, Profile? profile}) async {
  await tester.runAsync(() async {
    await loadAppFonts();
    await loadIconFont();
  });
  final film = Film(tester, '$_out/$scene.mp4');
  await film.start();
  final l = DebugLink(params: link);
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: client, clock: () => kFilmDay);
  s.loadMemoryNow();
  l.applyTo(s);
  await tester.pumpWidget(film.stage(PublicPurseApp(state: s, link: l)));
  await tester.runAsync(() => s.init());
  l.applyAfterLoad(s);
  if (profile != null) await s.setProfile(profile);
  // Off camera: let the pushed screen build and anything it fetches land.
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  return (film, s);
}

Finder _label(String pattern) => find.bySemanticsLabel(RegExp(pattern));
Finder _text(Pattern p) => find.textContaining(p, findRichText: true);

void main() {
  const long = Timeout(Duration(minutes: 30));

  testWidgets('film: browse (real snapshot)', timeout: long, skip: _skip('browse'), (tester) async {
    final (film, _) = await _open(tester, 'browse', {'skin': 'pro', 'screen': 'browse', 'data': 'live'}, profile: kMaria);
    await film.hold(2.5);
    await film.scrollBy(420, 3);
    await film.until(7.5);
    await film.finish();
  });

  testWidgets('film: where (real snapshot)', timeout: long, skip: _skip('where'), (tester) async {
    final (film, _) = await _open(tester, 'where', {'skin': 'pro', 'screen': 'where', 'data': 'live'}, profile: kMaria);
    await film.hold(3);
    await film.scrollBy(260, 2);
    await film.until(7.5);
    await film.finish();
  });

  // 0:41-1:31, no Ember calls: Maria's evening from her side. Her good fits (Review the 25), then
  // construction near her, the other views, and the Beltsville job from Best bets.
  testWidgets('film: the opening on real data', timeout: long, skip: _skip('opening'), (tester) async {
    HttpOverrides.global = null; // before the client: the notice lists its files from SAM.gov, as on a phone
    final sem = tester.ensureSemantics();
    final client = IOClient(HttpClient());
    final (film, s) =
        await _open(tester, 'opening', {'skin': 'pro', 'screen': 'explore', 'data': 'live'}, client: client, profile: kMaria);
    film.redact.add((find.textContaining('@', findRichText: true), 'name & email hidden')); // the contracting officer
    // With a key the brief button shows its live price, as in the live scene that follows. Nothing here calls Ember.
    await s.saveKeys(Keys(ember: Platform.environment['MODEL_API_KEY'] ?? 'no-calls-in-this-scene'));

    await film.hold(5.5); // "25 notices worth your evening"
    await film.tap(_label(r'^Review the \d+')); // her good fits, easiest first
    await film.until(7.6);
    await film.scrollBy(240, 1.2);
    await film.until(10.0);
    await film.tap(_label(r'^Back$').first);
    await film.until(10.5);
    await film.scrollTo(_label(r'^Construction and renovation: '), 560, secs: 1.0);
    await film.until(11.6);
    await film.tap(_label(r'^Construction and renovation: '));
    await film.until(12.4);
    await film.tap(find.text('Near you').first); // the map, Frederick to Quantico
    await film.until(18.0);
    await film.tap(find.text('Due when').first);
    await film.until(20.3);
    await film.tap(find.text('Across US').first);
    await film.until(22.4);
    await film.tap(find.text('Best bets').first);
    await film.until(27.9);
    await film.tap(_label('^Parking lots repair')); // its dot in the sweet spot, 11 miles away
    // 29-51 s: the notice: at a glance, what Ember marked, past awards, then its four PDFs.
    await film.until(32.8);
    await film.scrollTo(find.text('What Ember marked').first, 250);
    await film.until(38.6);
    await film.scrollTo(find.text('Past awards like this').first, 130);
    await film.until(44.6);
    await film.scrollTo(find.text('Attachments').first, 170, secs: 1.8);
    await film.until(51.5);
    await film.finish();
    sem.dispose();
    client.close();
  });

  // 1:31-2:32, live: from the Beltsville notice where the opening ends, a live brief, then live
  // questions, with their real cost. Real calls: the notice's SAM.gov attachments and Muse Ember
  // with the key in MODEL_API_KEY (read here only, never written or shown).
  testWidgets('film: live brief and questions (real Ember)', timeout: long, skip: _skip('live'), (tester) async {
    final key = Platform.environment['MODEL_API_KEY'] ?? '';
    if (key.isEmpty) fail('MODEL_API_KEY is not set');
    HttpOverrides.global = null; // the test binding blocks the network; this scene is real
    final sem = tester.ensureSemantics();
    final client = IOClient(HttpClient());
    final (film, s) = await _open(tester, 'live', {'skin': 'pro', 'screen': 'notice', 'id': kLiveNotice, 'data': 'live'},
        client: client, profile: kMaria);
    await s.saveKeys(Keys(ember: key)); // in memory only: this state never persists
    film.redactWords.add((kPeople, 'hidden')); // the officer and staff named in the PDFs; answers stay readable
    await film.jumpTo(find.text('Attachments').first, 170); // off camera: where the opening ends

    // A long take, trimmed in tool/video/compose.py: the brief, then live questions.
    await film.tap(_label(r'^Get bid brief'));
    await film.skipUntil(() => _text('This read cost').evaluate().isNotEmpty, showFirst: 1.2);
    await film.hold(4);
    for (var i = 0; i < 4; i++) {
      await film.scrollBy(420, 2);
      await film.hold(2.5);
    }
    await film.scrollTo(_text('This read cost'), 470, secs: 1.5);
    await film.hold(2);
    await film.tap(find.text('Ask Ember').first);
    await film.hold(1.2);
    final afterBrief = s.ledger.length;
    await film.tap(_label(r"^What's the catch\?$"));
    await film.skipUntil(() => s.ledger.length > afterBrief, showFirst: 0.8);
    await film.scrollTo(find.text("What's the catch?").last, 150, secs: 1.2); // the answer, from the top
    await film.hold(4);
    for (var i = 0; i < 2; i++) {
      await film.scrollBy(380, 2);
      await film.hold(3);
    }
    final field = find.byType(TextField);
    await film.tap(field.last);
    await film.type(field.last, "What's the budget for this job?", seconds: 1.6); // not in the notice or its PDFs
    final afterQ1 = s.ledger.length;
    await film.tap(_label(r'^Ask$').last);
    await film.skipUntil(() => s.ledger.length > afterQ1, showFirst: 0.6);
    await film.hold(4);
    final draft = _label(r'^Draft a question for the contracting officer');
    if (draft.evaluate().isNotEmpty) {
      final afterQ2 = s.ledger.length;
      await film.tap(draft);
      await film.skipUntil(() => s.ledger.length > afterQ2, showFirst: 0.5);
      await film.hold(3);
      await film.scrollBy(300, 1.5);
    }
    await film.hold(5);
    await film.finish();
    // What each real call cost, for the live panel and for checking the narration (no key in it).
    File('$_out/live_ledger.json').writeAsStringSync(jsonEncode([for (final e in s.ledger) e.toJson()]));
    sem.dispose();
    client.close();
  });

  // A real notice where Ember's reading of the job's size couldn't be matched: "Check this".
  testWidgets('film: check this (real notice)', timeout: long, skip: _skip('checkthis'), (tester) async {
    final (film, _) =
        await _open(tester, 'checkthis', {'skin': 'pro', 'screen': 'notice', 'id': kCheckNotice, 'data': 'live'}, profile: kMaria);
    // A past award there names a sole proprietor: public, but a person, so not in the film.
    film.redactWords.add((RegExp('Michael William Guest', caseSensitive: false), 'name hidden'));
    await film.hold(2.5);
    // First a claim Ember could quote: the catch, underlined in the notice's own words...
    await film.scrollTo(find.text('What Ember marked').first, 150, secs: 2);
    await film.until(8.6);
    // ...then one it couldn't: the catch scrolls off, and "Check this" is what's left to read.
    await film.scrollTo(_text("Check this: Ember's reading"), 260, secs: 1.4);
    await film.until(20.5);
    await film.finish();
  });
}
