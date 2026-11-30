// The demo video's phone scenes, filmed from the real app screens (docs/DEMO_VIDEO.md).
//
//   FILM_OUT=/abs/dir flutter test test/demo_film_test.dart            # every scene
//   FILM_OUT=/abs/dir FILM_SCENES=explore,brief flutter test test/demo_film_test.dart
//
// Skipped unless FILM_OUT is set. Every scene uses the real SAM.gov snapshot; the business
// (Maria's Clean Co., Lowell, MA) is made up. The story scene makes real calls: the notice's
// SAM.gov attachments and Muse Ember with the key in MODEL_API_KEY (read here only, never
// written or shown); FILM_DRY=1 stops it before any call. Each scene writes
// FILM_OUT/<scene>.mp4 (780x1688, 30 fps) for tool/video/compose.py.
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

/// The business in the film: made up, like the app's demo persona, but placed in Boston, where the
/// real snapshot has open cleaning and grounds notices within 50 miles. Every notice is real.
const kMaria = Profile(
  name: 'Maria',
  business: "Maria's Clean Co.",
  lines: {'Custodial', 'Grounds'},
  city: 'Boston',
  state: 'MA',
  lat: 42.3386,
  lon: -71.0183,
  radiusMi: 50,
  certs: {Cert.smallBusiness, Cert.wosb},
  largestJobUsd: 300000,
  setupDone: true,
);

/// Snow removal at a VA site in Lowell: Ember's reading of its scale couldn't be matched to the text.
const kCheckNotice = 's-2a88c3a259e5';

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
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: client);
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

  // 0:48-2:28 in one take, all real: Maria's bulletin, Best bets, the Cape Cod Canal notice,
  // then a live brief and live questions with their real cost. Cut at 20, 45 and 60 s.
  testWidgets('film: the story on real data, with live Ember calls', timeout: long, skip: _skip('story'), (tester) async {
    final key = Platform.environment['MODEL_API_KEY'] ?? '';
    final dry = Platform.environment['FILM_DRY'] != null; // stop before any Ember call
    if (key.isEmpty && !dry) fail('MODEL_API_KEY is not set');
    HttpOverrides.global = null; // the test binding blocks the network; this scene is real
    final sem = tester.ensureSemantics();
    final client = IOClient(HttpClient());
    final (film, s) =
        await _open(tester, 'story', {'skin': 'pro', 'screen': 'explore', 'data': 'live'}, client: client, profile: kMaria);
    if (!dry) await s.saveKeys(Keys(ember: key)); // in memory only: this state never persists
    film.redact.add((find.textContaining('@', findRichText: true), 'name & email hidden')); // the contracting officer

    // 0-20 s: the bulletin, then Best bets for her line of work.
    await film.hold(4);
    await film.scrollBy(160, 1.5);
    await film.hold(1.2);
    await film.tap(_label(r'^Custodial: '));
    await film.until(19.6);
    await film.tap(_label('Cape Cod Canal')); // its dot on the chart
    // 20-45 s: the notice: what Ember marked, then past awards.
    await film.until(23.5);
    await film.scrollTo(_text(RegExp('watch out', caseSensitive: false)), 330); // the catch, in Ember's pencil
    await film.until(33);
    await film.scrollTo(_text('Similar work running nearby'), 250);
    await film.until(45);
    if (dry) {
      await film.finish();
      sem.dispose();
      return;
    }

    // 45-60 s: a live brief.
    await film.tap(_label(r'^Get bid brief'));
    await film.skipUntil(() => _text('This read cost').evaluate().isNotEmpty, showFirst: 1.2);
    await film.hold(4);
    await film.scrollBy(520, 2.5);
    await film.until(60);

    // 60-100 s: its cost, then live questions.
    await film.scrollTo(_text('This read cost'), 470, secs: 2);
    await film.hold(1.2);
    await film.tap(find.text('Ask Ember').first);
    await film.hold(1.2);
    final afterBrief = s.ledger.length;
    await film.tap(_label(r"^What's the catch\?$"));
    await film.skipUntil(() => s.ledger.length > afterBrief, showFirst: 0.8);
    await film.scrollTo(find.text("What's the catch?").last, 150, secs: 1.2); // the answer, from the top
    await film.hold(4);
    final field = find.byType(TextField);
    await film.tap(field.last);
    await film.type(field.last, 'Is there parking for my crew at night?', seconds: 1.8);
    final afterQ1 = s.ledger.length;
    await film.tap(_label(r'^Ask$').last);
    await film.skipUntil(() => s.ledger.length > afterQ1, showFirst: 0.6);
    await film.hold(3);
    final draft = _label(r'^Draft a question for the contracting officer');
    if (draft.evaluate().isNotEmpty) {
      final afterQ2 = s.ledger.length;
      await film.tap(draft);
      await film.skipUntil(() => s.ledger.length > afterQ2, showFirst: 0.5);
    }
    await film.until(100);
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
    film.redact.add((find.textContaining('Michael William Guest', findRichText: true), 'name hidden'));
    await film.hold(2.5);
    await film.scrollTo(_text("Check this: Ember's reading"), 640, secs: 3); // low on screen: the past awards stay below
    await film.until(20.5);
    await film.finish();
  });
}
